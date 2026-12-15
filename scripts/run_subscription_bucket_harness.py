"""Bucketed notification queue and FailBack harness against the controlled server.

Timeline:
  1. Start the controlled OPC UA server and wait until it accepts TCP.
  2. Run ``examples/live_subscription``: it creates one subscription with two
     monitored items (Temperature and Pressure), acknowledges a DataChange, then
     keeps enqueuing notifications into a two-entry-per-bucket queue without
     draining until the Temperature bucket overflows, and finally lets one
     Publish read time out so the FailBack policy fires.
  3. Assert the two new markers: the overflow only dropped from the Temperature
     bucket while the Pressure bucket kept its item, and FailBack reported one
     failed-back cycle after a real socket timeout.

What this does and does not prove: the assertions run against real DataChange
traffic and a real socket deadline. The queue is now fed from a resident
Publish receive loop (`resident_receive_loop` in `examples/live_subscription`),
not from a one-shot host write-then-feed; the loop stays in the receive path
for the whole observation window and feeds every whole batch through
`accept_batch`, which applies the per-bucket overflow rule and the whole-batch
rejection for a batch above the per-Publish cap. The loop is still driven by
the example process (a real deployment would run it on its own task), so this
is host-loop evidence, not a production scheduler.
"""

import os
import pathlib
import socket
import subprocess
import sys
import tempfile
import time

# The client output is ASCII, but Python's own messages are not guaranteed to be,
# so force UTF-8 stdout instead of relying on the console code page.
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
else:  # pragma: no cover - very old interpreters
    pass

ROOT = pathlib.Path(__file__).resolve().parent.parent
SERVER_SCRIPT = ROOT / "scripts/run_test_server.py"
READY_MARKER = "OPC UA test server ready"
HOST = "127.0.0.1"
PORT = 4840
CLIENT_TIMEOUT = 180


def listener_up(timeout: float) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            with socket.create_connection((HOST, PORT), timeout=1):
                return True
        except OSError:
            time.sleep(0.3)
    return False


def main() -> int:
    log = tempfile.NamedTemporaryFile(delete=False, suffix=".log", mode="w")
    environment = dict(os.environ)
    # Ask the controlled server for the status-change fixture: every new
    # subscription gets a Bad_Timeout status change two seconds after creation.
    environment["OPCUA_STATUSCHANGE"] = "1"
    server = subprocess.Popen(
        [sys.executable, str(SERVER_SCRIPT)],
        cwd=str(ROOT),
        stdout=log,
        stderr=subprocess.STDOUT,
        env=environment,
    )
    try:
        if not listener_up(30.0):
            print("controlled server never accepted TCP on 4840")
            return 1
        completed = subprocess.run(
            ["moon", "run", "examples/live_subscription", "--target", "native"],
            cwd=str(ROOT),
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=CLIENT_TIMEOUT,
        )
        output = completed.stdout + completed.stderr
        print(output.rstrip())
        failures = []
        if completed.returncode != 0:
            failures.append(f"client exited {completed.returncode}")
        for marker in [
            "Pressure monitored item created: id=",
            "Event monitored item created: id=",
            "Event: fields=5 severity=",
            "StatusChange: status=",
            "Resident receive loop: publishes=",
            "Bucket overflow: dropped_oldest=",
            "Pressure bucket intact PASS",
            "Pair monitored item created: id=",
            "Batch above per-Publish cap rejected whole:",
            "Single-batch cap: batch rejected whole, pending unchanged PASS",
            "FailBack after a real socket timeout: failed_back=1 PASS",
            "Subscription deleted",
        ]:
            if marker not in output:
                failures.append(f"missing marker: {marker}")
        if failures:
            for failure in failures:
                print("FAIL: " + failure)
            log.flush()
            try:
                with open(log.name, "r", encoding="utf-8", errors="replace") as handle:
                    tail = handle.read().splitlines()
                print(f"===== controlled server log ({len(tail)} lines)")
                for line in tail:
                    print(line)
            except OSError as error:  # pragma: no cover - diagnostics only
                print(f"could not read the server log: {error}")
            return 1
        print("subscription bucket and failback harness: PASS")
        return 0
    finally:
        server.terminate()
        try:
            server.wait(timeout=15)
        except subprocess.TimeoutExpired:
            server.kill()
        log.close()


if __name__ == "__main__":
    raise SystemExit(main())
