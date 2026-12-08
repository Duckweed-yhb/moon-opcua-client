"""Bad StatusCode harness against the controlled asyncua server.

Timeline:
  1. Start the controlled OPC UA server and wait until it accepts TCP.
  2. Launch the ``live_badcode`` Native client. It establishes a
     SecureChannel/Session, then exercises three rejected paths over the real
     UA-TCP transport:
       - Read a non-existent NodeId (expects a BadNodeIdUnknown-class code),
         then reuses the session for a Good Read to prove the client survived.
       - Write a read-only variable (expects BadNotWritable or
         BadUserAccessDenied-class code), paired in request order.
       - DeleteSubscriptions for an unknown subscription id (expects a
         BadSubscriptionIdInvalid-class code) retained in the result array.
  3. Wait for the client to exit and check that each rejected path left its
     own log marker with a bad StatusCode (severity bit 0x80000000 set).

This harness does not assert the exact numeric code: different server stacks
may return a sibling bad code in the same class. It records the raw hex code
returned by the server for each path.
"""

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

STATUS_RE = re.compile(r"status=0x([0-9A-Fa-f]{8})")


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


def _require_bad(stdout: str, marker: str) -> str:
    for line in stdout.splitlines():
        if marker in line:
            match = STATUS_RE.search(line)
            if not match:
                raise RuntimeError(f"marker line missing hex StatusCode: {line}")
            code = int(match.group(1), 16)
            if (code & 0x8000_0000) == 0:
                raise RuntimeError(f"StatusCode 0x{code:08X} is not bad: {line}")
            return match.group(1).upper()
    raise RuntimeError(f"client did not emit marker: {marker}")


def main() -> int:
    log = open(
        pathlib.Path(tempfile.gettempdir()) / "opcua-badcode-server.log",
        "w",
        encoding="utf-8",
    )
    server = start_server(log)

    client = subprocess.Popen(
        ["moon", "run", "examples/live_badcode", "--target", "native"],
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
            raise RuntimeError("badcode client timed out")

        print(stdout.rstrip())
        if client.returncode != 0:
            raise RuntimeError(f"client exited with code {client.returncode}")

        read_code = _require_bad(stdout, "BadCode read unknown node:")
        if "Session reuse after bad read: Good" not in stdout:
            raise RuntimeError("session was not reused after the bad Read")
        write_code = _require_bad(stdout, "BadCode write readonly node:")
        delete_code = _require_bad(stdout, "BadCode delete unknown subscription:")

        print(
            "badcode harness: PASS "
            f"(read=0x{read_code}, write=0x{write_code}, delete=0x{delete_code})"
        )
        return 0
    finally:
        if client.poll() is None:
            client.terminate()
        stop_server(server)


if __name__ == "__main__":
    sys.exit(main())
