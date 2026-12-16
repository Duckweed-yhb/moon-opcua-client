"""DataChangeFilter absolute deadband suppression/recovery harness.

Starts the controlled asyncua 1.1.8 server with ``OPCUA_DEADBAND_TRACE=1`` so
the server logs the old/new value pair and its deadband decision for every
monitored item update. The MoonBit example ``examples/live_deadband`` creates a
subscription and a monitored item carrying DataChangeFilter(StatusValue,
Absolute, 2.0), writes inside-deadband values (must be suppressed) and
outside-deadband values (delivery must recover), and checks the client-side
Publish stream only contains the recovered values.

The controlled server is a real asyncua 1.1.8 stack with only trace logging
added; it is not a UA-TCP stub. asyncua 1.1.8 implements the Absolute deadband
but not the Percent deadband (it only logs a warning), so the live example uses
Absolute; Percent is covered by codec/unit tests only.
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
FIXTURE_MARKER = "deadband fixture:"
HOST = "127.0.0.1"
PORT = 4840

EXPECTED_CLIENT_LINES = [
    "Subscription created: id=",
    "DataChangeFilter item created: id=",
    "deadband=2.0 absolute PASS",
    "Initial DataChange: value=23.5 PASS",
    "Deadband suppression: value 25.0 suppressed PASS",
    "Deadband suppression: value 25.8 suppressed PASS",
    "Deadband recovery: value 28.0 PASS",
    "Deadband suppression: value 26.5 suppressed PASS",
    "Deadband recovery: value 24.0 PASS",
    "Deadband liveness PASS",
]

EXPECTED_SERVER_FRAGMENTS = [
    "old=23.5 new=25.0 passed=False",
    "old=25.0 new=25.8 passed=False",
    "old=25.8 new=28.0 passed=True",
    "old=28.0 new=26.5 passed=False",
    "old=26.5 new=24.0 passed=True",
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
    env["OPCUA_DEADBAND_TRACE"] = "1"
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
    log_path = pathlib.Path(tempfile.gettempdir()) / "opcua-deadband-server.log"
    log = open(log_path, "w", encoding="utf-8")
    server = start_server(log)
    client = subprocess.Popen(
        ["moon", "run", "examples/live_deadband", "--target", "native"],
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
            raise RuntimeError("client timed out in the deadband scenario")
        print(stdout.rstrip())
        if client.returncode != 0:
            raise RuntimeError(f"client exited with code {client.returncode}")
        for marker in EXPECTED_CLIENT_LINES:
            if marker not in stdout:
                raise RuntimeError(f"missing client marker: {marker}")
        log.flush()
        server_text = log_path.read_text(encoding="utf-8", errors="replace")
        fixture_lines = [
            line for line in server_text.splitlines() if FIXTURE_MARKER in line
        ]
        joined = "\n".join(fixture_lines)
        for fragment in EXPECTED_SERVER_FRAGMENTS:
            if fragment not in joined:
                raise RuntimeError(f"missing server deadband fixture line: {fragment}")
        for line in fixture_lines:
            print(line)
        print("deadband harness: PASS")
        return 0
    finally:
        if client.poll() is None:
            client.terminate()
        stop_server(server)
        log.close()


if __name__ == "__main__":
    sys.exit(main())
