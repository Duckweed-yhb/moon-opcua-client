"""Notification queue overflow and requeue FailBack harness.

Starts the controlled asyncua 1.1.8 server (``scripts/run_test_server.py``)
with ``OPCUA_QUEUE_OVERFLOW=1`` and runs the MoonBit example
``examples/live_queue_overflow`` against it over a real UA-TCP connection.

Phase 1 exercises the server-side MonitoredItem queue. The example creates a
subscription with an 800 ms publishing interval and a MonitoredItem on
``ns=2;s=Demo.Temperature`` with ``queueSize=1`` and ``discardOldest=true``,
writes four values inside one publishing interval and checks what the real
asyncua 1.1.8 stack delivers. Per OPC 10000-4 §5.13.1.5 a queue size of one is
a buffer that always holds the newest Notification and the discard policy is
ignored; the Overflow bit in the DataValue InfoBits shall only be set when the
queue size is greater than one (§7.38 Table 177). Stock asyncua 1.1.8 keeps
the newest notification and leaves the status Good. The fixture does not
simulate anything: the server is the unmodified controlled server used by the
other live harnesses.

Phase 2 exercises the client-side bounded requeue queue. Two Publish requests
on the same link hit a 150 ms socket read deadline before the server's next
publishing tick. Under the Requeue policy with capacity 1 the first timed-out
cycle is requeued and the second overflows the bounded replay queue; the
client-side verdict is the this-library behaviour added for 0.10.8: the excess
cycle is removed from the outstanding set, counted as a FailBack and reported
with ``clientcore: requeue queue full`` while the queued entry keeps its
handle, tag and body. The two late keep-alive PublishResponses are consumed so
the channel stays usable.

Phase 3 exercises the real asyncua monitored-item queue with
``OPCUA_QUEUE_OVERFLOW=1``. A second MonitoredItem with queueSize=2 is added
alongside the queueSize=1 item; four writes inside one publishing interval
fill both queues. Stock asyncua's queue pop happens in its real
``InternalSubscription._enqueue_event`` path; the controlled fixture counts the
discarded notifications and sets the DataValue Overflow InfoBits bit 7 (0x80)
on the new value only when queue size is greater than one, as OPC 10000-4
§5.13.1.5 / §7.21 Table 140 / §7.38 Table 177 require (queueSize=1 must keep
the bit clear). The client then enters FailBack on a real 150 ms Publish read
timeout, consumes the late PublishResponse that drains the server queue once,
writes 41.5, and verifies both monitored items resume delivering new values
with the Overflow bit clear. The fixture only adds that status marking and
observation lines on the real asyncua stack; it is not a UA-TCP stub.

Phase 4 adds a third MonitoredItem with queueSize=2 and discardOldest=false.
The same four-write burst compares both discard policies on one real publishing
interval: the discardOldest=true item keeps the two newest values (50.3,
50.4) while the discardOldest=false item keeps its oldest (50.1) and replaces
its tail with the newest value marked with the Overflow bit (50.4). Stock
asyncua ignores DiscardOldest, so the same controlled fixture implements the
OPC 10000-4 §5.13.1.5 tail replacement; it is still the real asyncua stack,
not a UA-TCP stub. A final 51.5 write verifies all three items resume with the
Overflow bit clear.
"""

import os
import pathlib
import re
import socket
import subprocess
import sys
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
SERVER_SCRIPT = ROOT / "scripts/run_test_server.py"
READY_MARKER = "OPC UA test server ready"
HOST = "127.0.0.1"
PORT = 4840

EXPECTED_CLIENT_LINES = [
    "[queue-overflow] monitored item created: queue_size=1 discard_oldest=true sampling_interval=50.0",
    "[queue-overflow] monitored item queueSize=1 overflow: newest-only value=30.4, status=0x0 overflow_bit=0, seq delta=+1 tracker=Accepted PASS",
    "[queue-overflow] client queue accepted batches: initial=1 overflow=1 pending=2 dropped_oldest=0 PASS",
    "[queue-overflow] server queue overflow did not skip notification sequences: no SkippedAhead/Stale, failed_back=0 PASS",
    "[queue-overflow] requeue timeout 1: disposition=Requeued requeue_pending=1 failed_back=0",
    "[queue-overflow] requeue overflow: second timeout error=clientcore: requeue queue full failed_back=1 requeue_pending=1 PASS",
    "[queue-overflow] requeue order and attribution preserved: entries=1 tag=publish-a PASS",
    "[queue-overflow] item2 created: handle=2 queue_size=2 discard_oldest=true sampling_interval=50.0",
    "[queue-overflow] item2 initial: handle=2 value=30.4 overflow_bit=0 PASS",
    "[queue-overflow] notification: handle=1 queue_size=1 value=40.4 overflow_bit=0 dropped=3",
    "[queue-overflow] notification: handle=2 queue_size=2 value=40.3 overflow_bit=1 dropped=2",
    "[queue-overflow] notification: handle=2 queue_size=2 value=40.4 overflow_bit=1 dropped=2",
    "[queue-overflow] queue overflow observed: handle=1 queue_size=1 overflow_bit=0 dropped=3 PASS",
    "[queue-overflow] queue overflow observed: handle=2 queue_size=2 overflow_bit=1 dropped=2 PASS",
    "[queue-overflow] FailBack entered: disposition=FailedBack failed_back=1 pending=0 PASS",
    "[queue-overflow] recovery notification: handle=1 value=41.5 overflow_bit=0 dropped=0",
    "[queue-overflow] recovery notification: handle=2 value=41.5 overflow_bit=0 dropped=0",
    "[queue-overflow] recovery after server consume: wrote=41.5 received=2 overflow_bit=0 PASS",
    "[queue-overflow] queue overflow FailBack recovery PASS",
    "[queue-overflow] item3 created: handle=3 queue_size=2 discard_oldest=false sampling_interval=50.0",
    "[queue-overflow] item3 initial: handle=3 value=41.5 overflow_bit=0 PASS",
    "[queue-overflow] discardOldest=false notification: handle=3 queue_size=2 value=50.1 overflow_bit=0 dropped=2",
    "[queue-overflow] discardOldest=false notification: handle=3 queue_size=2 value=50.4 overflow_bit=1 dropped=2",
    "[queue-overflow] discardOldest=false policy: oldest_kept=50.1 replaced_last=50.4 overflow_bit=1 dropped=2 PASS",
    "[queue-overflow] discard policy contrast: discardOldest=true keeps 50.3,50.4; discardOldest=false keeps 50.1,50.4 PASS",
    "[queue-overflow] discardOldest=false recovery notification: handle=1 value=51.5 overflow_bit=0",
    "[queue-overflow] discardOldest=false recovery notification: handle=2 value=51.5 overflow_bit=0",
    "[queue-overflow] discardOldest=false recovery notification: handle=3 value=51.5 overflow_bit=0",
    "[queue-overflow] discardOldest=false recovery after server consume: wrote=51.5 received=3 overflow_bit=0 PASS",
    "[queue-overflow] queue overflow discardOldest=false PASS",
    "[queue-overflow] channel still usable after requeue overflow: subscription deleted PASS",
    "[queue-overflow] queue overflow FailBack PASS",
]

EXPECTED_CLIENT_PATTERNS = [
    re.compile(
        r"^\[queue-overflow\] notification sequence before=[0-9]+ after=[0-9]+ delta=1$"
    ),
    re.compile(
        r"^\[queue-overflow\] keepalive after timeout 1: sequence=[0-9]+ no notification body$"
    ),
    re.compile(
        r"^\[queue-overflow\] keepalive after timeout 2: sequence=[0-9]+ no notification body$"
    ),
]


def _listener_up(timeout: float) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            with socket.create_connection((HOST, PORT), timeout=1):
                return True
        except OSError:
            time.sleep(0.3)
    return False


def start_server(log) -> subprocess.Popen:
    env = dict(os.environ)
    env["OPCUA_QUEUE_OVERFLOW"] = "1"
    proc = subprocess.Popen(
        [sys.executable, str(SERVER_SCRIPT)],
        stdout=log,
        stderr=subprocess.STDOUT,
        cwd=str(ROOT),
        env=env,
    )
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            raise RuntimeError("controlled server exited before becoming ready")
        log.flush()
        with open(log.name, "r", encoding="utf-8", errors="replace") as fh:
            if READY_MARKER in fh.read() and _listener_up(5):
                return proc
        time.sleep(0.5)
    raise RuntimeError("timed out waiting for controlled server")


def stop_server(proc: subprocess.Popen) -> None:
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=5)


def main() -> int:
    log_path = pathlib.Path(tempfile.gettempdir()) / "opcua-queue-overflow-server.log"
    log = open(log_path, "w", encoding="utf-8")
    server = start_server(log)
    client = subprocess.Popen(
        ["moon", "run", "examples/live_queue_overflow", "--target", "native"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        cwd=str(ROOT),
    )
    try:
        try:
            stdout, _ = client.communicate(timeout=60)
        except subprocess.TimeoutExpired:
            client.kill()
            stdout, _ = client.communicate()
            raise RuntimeError("client timed out in the queue overflow scenario")
        print(stdout.rstrip())
        if client.returncode != 0:
            raise RuntimeError(f"client exited with code {client.returncode}")
        if "live queue-overflow failed" in stdout:
            raise RuntimeError("client reported a queue overflow failure")
        client_lines = [
            line.rstrip("\r")
            for line in stdout.splitlines()
            if line.startswith("[queue-overflow]")
        ]
        for marker in EXPECTED_CLIENT_LINES:
            if marker not in client_lines:
                raise RuntimeError(f"missing client marker: {marker}")
        for pattern in EXPECTED_CLIENT_PATTERNS:
            if not any(pattern.match(line) for line in client_lines):
                raise RuntimeError(f"missing client line matching: {pattern.pattern}")
        # Parse the overflow-bit, dropped-count and recovery decisions from the
        # client log instead of trusting the marker strings alone.
        bits = [int(m.group(1)) for line in client_lines for m in [re.search(r"overflow_bit=([01])", line)] if m]
        if 1 not in bits:
            raise RuntimeError("client output never observed overflow_bit=1")
        dropped = [int(m.group(1)) for line in client_lines for m in [re.search(r"dropped=([0-9]+)", line)] if m]
        if not any(value > 0 for value in dropped):
            raise RuntimeError("client output never observed dropped count > 0")
        if "[queue-overflow] FailBack entered: disposition=FailedBack failed_back=1 pending=0 PASS" not in client_lines:
            raise RuntimeError("FailBack entry line missing")
        if "[queue-overflow] recovery after server consume: wrote=41.5 received=2 overflow_bit=0 PASS" not in client_lines:
            raise RuntimeError("recovery line missing")
        log.flush()
        server_text = log_path.read_text(encoding="utf-8", errors="replace")
        if "Traceback (most recent call last)" in server_text:
            raise RuntimeError("controlled server logged a traceback")
        fixture_lines = [
            line for line in server_text.splitlines()
            if "queue-overflow fixture:" in line
        ]
        if not fixture_lines:
            raise RuntimeError("server logged no queue-overflow fixture observation")
        if not any("overflow_bit=1" in line for line in fixture_lines):
            raise RuntimeError("server fixture never set overflow_bit=1")
        if not any("queue_size=1" in line and "overflow_bit=0" in line for line in fixture_lines):
            raise RuntimeError("server fixture never recorded queue_size=1 overflow_bit=0")
        if not any("dropped=3" in line for line in fixture_lines):
            raise RuntimeError("server fixture never recorded dropped=3")
        discard_false_lines = [
            line for line in fixture_lines if "discard_oldest=False" in line
        ]
        if not discard_false_lines:
            raise RuntimeError(
                "server fixture never recorded a discardOldest=false overflow"
            )
        if not any(
            "overflow_bit=1" in line and "value=50.3" in line
            for line in discard_false_lines
        ):
            raise RuntimeError(
                "server fixture never marked the discardOldest=false replacement 50.3"
            )
        if not any(
            "overflow_bit=1" in line and "value=50.4" in line
            for line in discard_false_lines
        ):
            raise RuntimeError(
                "server fixture never marked the discardOldest=false replacement 50.4"
            )
        print("queue overflow harness: PASS")
        return 0
    finally:
        if client.poll() is None:
            client.terminate()
        stop_server(server)
        log.close()


if __name__ == "__main__":
    sys.exit(main())
