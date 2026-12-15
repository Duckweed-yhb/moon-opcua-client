"""Pure-silent Publish deadline and KeepAlive exhaustion/cancel harness.

The controlled asyncua 1.1.8 server is started with ``OPCUA_SILENT_PUBLISH=1``:
it completes HEL/OPN, Session setup, CreateSubscription and
CreateMonitoredItems normally, then consumes every PublishRequest without a
PublishResponse while keeping the TCP connection open. The client therefore
sees a live socket that is silent on Publish, which is different from the
server-killed case in ``run_liveness_harness.py``.

The harness asserts the client's real-clock path: the socket receive timeout
fires the armed Publish deadline, the KeepAlive idle window expires, retries
back off until the budget is exhausted, and an application cancel lands on the
terminal cancelled state. The fixture is a fault-injection switch on a real
asyncua stack, not a UA-TCP stub; the silence is not normal asyncua behavior
and is not interoperability evidence for server-side Publish semantics.
"""

import os
import pathlib
import socket
import subprocess
import sys
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
SERVER_SCRIPT = ROOT / "scripts/run_test_server.py"
READY_MARKER = "OPC UA test server ready"
FIXTURE_MARKER = "silent-publish fixture: consumed PublishRequest"
HOST = "127.0.0.1"
PORT = 4840

EXPECTED_LINES = [
    "Subscription created: id=",
    "Silent Publish: socket receive timed out: transport: receive timed out PASS",
    "Silent Publish: publish deadline fired PASS",
    "Liveness poll: ReconnectScheduled(100) PASS",
    "Liveness poll: ReconnectScheduled(200) PASS",
    "Liveness poll: ReconnectExhausted(clientcore: keepalive idle timeout) PASS",
    "Liveness exhausted terminal: requests admitted=false PASS",
    "Liveness cancel: application shutting down",
    "Liveness cancel poll: ReconnectCancelled(clientcore: keepalive idle timeout) PASS",
    "Liveness cancelled terminal: requests admitted=false PASS",
    "Silent publish liveness PASS",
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
    env["OPCUA_SILENT_PUBLISH"] = "1"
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
    log_path = pathlib.Path(tempfile.gettempdir()) / "opcua-silent-publish-server.log"
    log = open(log_path, "w", encoding="utf-8")
    server = start_server(log)
    client = subprocess.Popen(
        ["moon", "run", "examples/live_silent_publish", "--target", "native"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        cwd=str(ROOT),
    )
    try:
        try:
            stdout, _ = client.communicate(timeout=30)
        except subprocess.TimeoutExpired:
            client.kill()
            stdout, _ = client.communicate()
            raise RuntimeError("client timed out in the pure-silent scenario")
        print(stdout.rstrip())
        if client.returncode != 0:
            raise RuntimeError(f"client exited with code {client.returncode}")
        for marker in EXPECTED_LINES:
            if marker not in stdout:
                raise RuntimeError(f"missing client marker: {marker}")
        log.flush()
        server_text = log_path.read_text(encoding="utf-8", errors="replace")
        fixture_lines = [
            line for line in server_text.splitlines() if FIXTURE_MARKER in line
        ]
        if not fixture_lines:
            raise RuntimeError("server fixture never consumed a PublishRequest")
        for line in fixture_lines:
            print(line)
        print("silent publish harness: PASS")
        return 0
    finally:
        if client.poll() is None:
            client.terminate()
        stop_server(server)
        log.close()


if __name__ == "__main__":
    sys.exit(main())
