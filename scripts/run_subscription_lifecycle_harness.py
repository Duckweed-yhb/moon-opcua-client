"""Subscription lifecycle harness against the controlled asyncua server.

Timeline:
  1. Start the controlled OPC UA server and wait until it accepts TCP.
  2. Launch the ``live_subscription_lifecycle`` Native client. It establishes a
     SecureChannel/Session, creates a Subscription, creates one monitored item
     on Temperature, receives an initial DataChange, deletes the Subscription,
     and observes a short post-delete silence window.
  3. Wait for the client to exit and check that each lifecycle step left its
     own log marker: subscription id, monitored item id, at least one
     DataChange value, a Good delete result, and zero notifications in the
     post-delete observation window.

The post-delete check is a bounded silence observation: two short Publish
rounds inside a 2000 ms window with no surviving DataChange item. It does not
prove the server purged every queued notification, only that no further
notification arrived during this window.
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
        pathlib.Path(tempfile.gettempdir()) / "opcua-lifecycle-server.log",
        "w",
        encoding="utf-8",
    )
    server = start_server(log)

    client = subprocess.Popen(
        ["moon", "run", "examples/live_subscription_lifecycle", "--target", "native"],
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
            raise RuntimeError("lifecycle client timed out")

        print(stdout.rstrip())
        if client.returncode != 0:
            raise RuntimeError(f"client exited with code {client.returncode}")
        if "Subscription created: id=" not in stdout:
            raise RuntimeError("client did not create a subscription")
        if "Monitored item created: id=" not in stdout:
            raise RuntimeError("client did not create a monitored item")
        if "DataChange: client_handle=" not in stdout or "value=23.5" not in stdout:
            raise RuntimeError("client did not receive a DataChange with the baseline value")
        if "Subscription deleted: status=Good" not in stdout:
            raise RuntimeError("client did not confirm a Good delete result")
        if "Post-delete silence:" not in stdout or "0 notifications" not in stdout:
            raise RuntimeError("post-delete silence observation did not report zero notifications")
        print("subscription lifecycle harness: PASS")
        return 0
    finally:
        if client.poll() is None:
            client.terminate()
        stop_server(server)


if __name__ == "__main__":
    sys.exit(main())
