"""OPC 10000-4 §6.7 re-establishing-connections harness (controlled asyncua).

Timeline:
  1. Start the controlled OPC UA server with the §6.7 recovery fixture, the
     Republish error fixture and Republish tracing on.
  2. Launch ``examples/live_recover_67``. It subscribes to Demo.Temperature,
     then loses the TCP connection twice:
       * first with the Session still alive: the new connection re-assigns
         the Session through ActivateSession, the Republish loop drains the
         held sequence number until Bad_MessageNotAvailable, and Publish
         resumes on the same Subscription;
       * then with the Session expired: ActivateSession answers the
         ServiceFault Bad_SessionIdInvalid (0x80250000), a new Session is
         created, TransferSubscriptions moves the Subscription to it (and an
         unknown id answers Bad_SubscriptionIdInvalid 0x80280000), the
         Republish loop drains the held sequence and Publish resumes on the
         new Session.
  3. Check the client-side markers and the server-side fixture log records
     each step (connection kept, session re-assigned, expiry, transfer).

Stock asyncua 1.1.8 deletes the Session on connection_lost, rejects
ActivateSession for an already-Activated Session and raises NotImplementedError
for TransferSubscriptions. The fixture adds only those standard behaviours on
top of asyncua's real Session / InternalSubscription state; it is not a
UA-TCP stub.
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
    env = dict(os.environ)
    env.update(
        {
            "OPCUA_RECOVERY_FIXTURE": "1",
            "OPCUA_RECOVERY_SESSION_TIMEOUT_MS": "2000",
            "OPCUA_REPUBLISH_ERRORS": "1",
            "OPCUA_REPUBLISH_TRACE": "1",
            "OPCUA_EVENTS": "0",
        }
    )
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


def require(condition: bool, message: str) -> None:
    if not condition:
        raise RuntimeError(message)


def main() -> int:
    log_path = pathlib.Path(tempfile.gettempdir()) / "opcua-recover67-server.log"
    log = open(log_path, "w", encoding="utf-8")
    server, namespace = start_server(log)
    try:
        completed = subprocess.run(
            [
                "moon",
                "run",
                "examples/live_recover_67",
                "--target",
                "native",
                "--",
                "127.0.0.1",
                "4840",
                str(namespace),
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            cwd=str(ROOT),
            timeout=180,
        )
        stdout = completed.stdout
        print(stdout.rstrip())
        require(
            completed.returncode == 0,
            f"client exited with code {completed.returncode}",
        )
        lines = stdout.splitlines()

        def marker_line(prefix: str) -> str:
            for line in lines:
                if line.startswith(prefix):
                    return line
            raise RuntimeError(f"missing {prefix} line")

        def fields(prefix: str) -> dict:
            line = marker_line(prefix)
            head, _, tail = line.partition(" ")
            return dict(part.split("=", 1) for part in tail.split(" ") if "=" in part)

        phase1 = fields("PHASE1_SUBSCRIBED ")
        require(phase1.get("sequence") == "1", "phase 1 did not receive sequence 1")
        require(phase1.get("value") == "78.5", "phase 1 value is not 78.5")
        subscription_id = phase1["subscription"]

        require(
            "PHASE2_REACTIVATED_SESSION status=00000000" in stdout,
            "ActivateSession did not re-assign the existing Session",
        )
        require(
            "REPUBLISH_LOOP sequence=2 value=79.5 status=00000000" in stdout,
            "phase 2 Republish loop did not recover sequence 2 (79.5)",
        )
        require(
            "REPUBLISH_LOOP_STOP after_sequence=3 status=807b0000" in stdout,
            "phase 2 Republish loop did not stop at Bad_MessageNotAvailable",
        )
        require(
            "PHASE2_PUBLISH_RESUMED sequence=3 value=80.5" in stdout,
            "Publish did not resume on the re-assigned Session",
        )
        require(
            "PHASE3_ACTIVATE_REJECTED status=80250000" in stdout,
            "expired Session did not answer Bad_SessionIdInvalid",
        )
        require(
            "PHASE3_NEW_SESSION_CREATED" in stdout,
            "new Session was not created after ActivateSession failed",
        )
        transfer = fields("TRANSFER_RESULT ")
        require(subscription_id == transfer.get("subscription"), "transfer id mismatch")
        require(transfer.get("status") == "00000000", "TransferSubscriptions was not Good")
        require(
            transfer.get("holds_pending") == "true",
            "availableSequenceNumbers did not list the held sequence",
        )
        require(
            "TRANSFER_UNKNOWN_SUBSCRIPTION status=80280000" in stdout,
            "unknown TransferSubscriptions id did not answer Bad_SubscriptionIdInvalid",
        )
        require(
            "REPUBLISH_LOOP_PHASE3 sequence=4 value=81.5 status=00000000" in stdout,
            "phase 3 Republish loop did not recover sequence 4 (81.5)",
        )
        require(
            "REPUBLISH_LOOP_PHASE3_STOP after_sequence=5 status=807b0000" in stdout,
            "phase 3 Republish loop did not stop at Bad_MessageNotAvailable",
        )
        require(
            "PHASE3_PUBLISH_RESUMED sequence=5 value=82.5" in stdout,
            "Publish did not resume on the transferred Subscription",
        )
        require("SUBSCRIPTION_DELETED" in stdout, "transferred Subscription was not deleted")
        require("recover 6.7: PASS" in stdout, "client did not finish the example")

        log.flush()
        with open(log_path, "r", encoding="utf-8", errors="replace") as fh:
            server_log = fh.read()
        require(
            "recovery fixture: ActivateSession re-assigns existing session=" in server_log,
            "server log has no Session re-assignment record",
        )
        require(
            "recovery fixture: session=" in server_log
            and "expired" in server_log
            and "Bad_SessionIdInvalid" in server_log,
            "server log has no Session expiry record",
        )
        require(
            f"recovery fixture: TransferSubscriptions subscription={subscription_id} "
            in server_log,
            "server log has no TransferSubscriptions record",
        )
        require(
            "recovery fixture: TransferSubscriptions "
            f"subscription={int(subscription_id) + 9000} " in server_log
            and "status=80280000" in server_log,
            "server log has no unknown-subscription TransferSubscriptions record",
        )
        require(
            "recovery fixture: connection lost for session=" in server_log,
            "server log has no link-loss record",
        )
        require(
            "re-publishing ack" in server_log,
            "server log has no Republish retransmission record",
        )
        print("recover 6.7 harness: PASS")
        return 0
    finally:
        log.flush()
        log.close()
        stop_server(server)


if __name__ == "__main__":
    sys.exit(main())
