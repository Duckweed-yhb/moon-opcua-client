"""Republish harness against the controlled asyncua 1.1.8 server.

Timeline:
  1. Start the controlled OPC UA server with Republish tracing on and wait
     until it accepts TCP.
  2. Launch the ``live_republish`` Native client. It subscribes to
     Demo.Temperature, writes a value so the subscription really produces a
     DataChange, Publish es once (leaving the notification unacknowledged in
     the server's retransmission queue) and then Republish es that sequence.
  3. Check that the retransmitted NotificationMessage carries the same
     sequence number, the same PublishTime and the same item count as the
     Publish that delivered it, and that the server-side log records the
     retransmission.
  4. Check that the two extra rounds (same sequence again, and a sequence the
     server never sent) were recorded.

The second and third rounds are evidence, not conformance claims: asyncua
1.1.8 ``InternalSubscription.republish`` pops the stored PublishResult, so a
second Republish of the same sequence cannot be answered, and an unknown
sequence comes back as an empty NotificationMessage instead of
Bad_MessageNotAvailable (0x807B0000). The harness only requires that the
client recorded both answers with their real ServiceResult.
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


def start_server(log) -> tuple[subprocess.Popen, int]:
    env = {"OPCUA_REPUBLISH_TRACE": "1", "OPCUA_EVENTS": "0"}
    import os
    import re

    full_env = dict(os.environ)
    full_env.update(env)
    proc = subprocess.Popen(
        [sys.executable, str(SERVER_SCRIPT)],
        stdout=log,
        stderr=subprocess.STDOUT,
        cwd=str(ROOT),
        env=full_env,
    )
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            raise RuntimeError("controlled server exited before becoming ready")
        log.flush()
        with open(log.name, "r", encoding="utf-8", errors="replace") as fh:
            text = fh.read()
        if READY_MARKER in text and _listener_up(5):
            match = re.search(r"node=ns=(\d+);", text)
            if match is None:
                raise RuntimeError("server ready line has no namespace index")
            return proc, int(match.group(1))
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
    log_path = pathlib.Path(tempfile.gettempdir()) / "opcua-republish-server.log"
    log = open(log_path, "w", encoding="utf-8")
    server, namespace = start_server(log)

    try:
        completed = subprocess.run(
            ["moon", "run", "examples/live_republish", "--target", "native", "--", "127.0.0.1", "4840", str(namespace)],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            cwd=str(ROOT),
            timeout=120,
        )
        stdout = completed.stdout
        print(stdout.rstrip())
        if completed.returncode != 0:
            raise RuntimeError(f"client exited with code {completed.returncode}")
        if "Republish match:" not in stdout:
            raise RuntimeError("Republish did not echo the published message")
        if "REPUBLISH_REPEAT" not in stdout:
            raise RuntimeError("repeat Republish round was not recorded")
        if "REPUBLISH_MISSING" not in stdout:
            raise RuntimeError("unknown-sequence Republish round was not recorded")
        if "republish probe: PASS" not in stdout:
            raise RuntimeError("client did not finish the probe")

        # The match line must prove field-by-field equality, not just success.
        match_line = next(
            line for line in stdout.splitlines() if line.startswith("Republish match:")
        )
        publish_line = next(
            line for line in stdout.splitlines() if line.startswith("Publish 1:")
        )
        publish_fields = dict(
            part.split("=", 1)
            for part in publish_line.split(": ", 1)[1].split(" ")
            if "=" in part
        )
        match_fields = dict(
            part.split("=", 1)
            for part in match_line.split(": ", 1)[1].split(" ")
            if "=" in part
        )
        for key in ("sequence", "publish_time", "items"):
            if publish_fields[key] != match_fields[key]:
                raise RuntimeError(
                    f"Republish changed {key}: "
                    f"Publish={publish_fields[key]} Republish={match_fields[key]}"
                )

        with open(log_path, "r", encoding="utf-8", errors="replace") as fh:
            server_log = fh.read()
        if "re-publishing ack" not in server_log:
            raise RuntimeError("server log has no retransmission record")
        print("republish harness: PASS")
        return 0
    finally:
        log.flush()
        log.close()
        stop_server(server)


if __name__ == "__main__":
    sys.exit(main())
