"""KeepAlive timeout -> reconnect -> subscription rebuild harness.

Timeline:
  1. Start the controlled OPC UA server and wait until it accepts TCP.
  2. Launch the ``live_liveness`` Native client, which establishes a
     SecureChannel/Session, creates a Subscription and monitored item, and
     Publishes on a loop under a `SubscriptionLiveness` supervisor.
  3. Kill the first server so the Publish cycle goes unanswered; the idle
     KeepAlive window expires and the supervisor schedules a reconnect.
  4. Bring a fresh server instance back up. The client rebuilds the channel,
     session, subscription and monitored item, then confirms a resumed
     DataChange.

The harness fails (non-zero exit) if the client exhausts retries, cancels,
rebuilds without a resumed DataChange, or never exits.

Difference from a live-but-silent server: stopping the server drops the TCP
link, so the Publish read fails rather than the connection hanging open with
the server ignoring Publish. The pure idle-timeout scheduling and exhaustion
paths are covered by the controlled-clock liveness unit tests in
``clientcore/liveness.mbt``.
"""

import pathlib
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
    proc = subprocess.Popen(
        [sys.executable, str(SERVER_SCRIPT)],
        stdout=log,
        stderr=subprocess.STDOUT,
        cwd=str(ROOT),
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
    log = open(
        pathlib.Path(tempfile.gettempdir()) / "opcua-liveness-server.log",
        "w",
        encoding="utf-8",
    )
    server = start_server(log)

    client = subprocess.Popen(
        ["moon", "run", "examples/live_liveness", "--target", "native"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        cwd=str(ROOT),
    )

    try:
        # Let the client establish its baseline subscription and DataChange.
        time.sleep(4.0)

        # Drop the first server, then restore a fresh instance.
        stop_server(server)
        time.sleep(0.5)
        server = start_server(log)

        try:
            stdout, _ = client.communicate(timeout=30)
        except subprocess.TimeoutExpired:
            client.kill()
            stdout, _ = client.communicate()
            raise RuntimeError("client timed out after server restart")

        print(stdout.rstrip())
        if client.returncode != 0:
            raise RuntimeError(f"client exited with code {client.returncode}")
        if "Reconnected and subscription rebuilt" not in stdout:
            raise RuntimeError("client did not report a subscription rebuild")
        if "Resumed after reconnect:" not in stdout:
            raise RuntimeError("client did not confirm a resumed DataChange")
        print("liveness harness: PASS")
        return 0
    finally:
        if client.poll() is None:
            client.terminate()
        stop_server(server)


if __name__ == "__main__":
    sys.exit(main())
