"""Requeue -> reconnect -> ordered replay harness against asyncua.

Timeline:
  1. Start the controlled OPC UA server and wait until it accepts TCP.
  2. Launch the ``live_requeue`` Native client. It establishes a
     SecureChannel/Session and probes the Temperature variable on a loop,
     recording each probe in a `PendingPublishRegistry` under the Requeue
     policy with an attribution tag.
  3. Kill the first server, then bring a fresh server instance back up. The
     in-flight probe fails on the dropped link, is moved into the ordered
     replay queue, and after the client reconnects and rebuilds the channel
     and session it is re-issued under a fresh request handle with a freshly
     armed deadline.
  4. Wait for the client to exit and check that the replayed response is
     attributed back through the original tag and that the resumed value
     matches the baseline.

Difference from a live-but-silent server: stopping the server drops the TCP
link, so the probe fails on a transport/peer-close error rather than on an
open-but-unanswered socket. The open-but-silent idle-timeout scheduling and
exhaustion paths are covered by the controlled-clock tests in
``clientcore/notification_queue.mbt`` and ``clientcore/liveness.mbt``.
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
        pathlib.Path(tempfile.gettempdir()) / "opcua-requeue-server.log",
        "w",
        encoding="utf-8",
    )
    server = start_server(log)

    client = subprocess.Popen(
        ["moon", "run", "examples/live_requeue", "--target", "native"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        cwd=str(ROOT),
    )

    try:
        # Let the client establish and complete its baseline healthy read.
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
        if "Baseline read:" not in stdout:
            raise RuntimeError("client did not complete a baseline read")
        if "Requeued handle=" not in stdout:
            raise RuntimeError("client did not requeue the failed probe")
        if "Replaying handle" not in stdout:
            raise RuntimeError("client did not drain and replay the queue")
        if "Attributed response by tag=" not in stdout:
            raise RuntimeError("replayed response was not attributed by tag")
        if "Replay deadline re-armed" not in stdout:
            raise RuntimeError("replay deadline was not re-armed")
        if "Replayed handle" not in stdout or "23.5" not in stdout:
            raise RuntimeError("replayed read did not return the resumed value")
        print("requeue harness: PASS")
        return 0
    finally:
        if client.poll() is None:
            client.terminate()
        stop_server(server)


if __name__ == "__main__":
    sys.exit(main())
