"""Multi-chunk SecureConversation harness against the controlled asyncua server.

Timeline:
  1. Start the controlled OPC UA server and wait until it accepts TCP.
  2. Launch the ``live_chunk`` Native client. It establishes a
     SecureChannel/Session, writes a 400-byte ASCII String to the writable
     ``Demo.Greeting`` node, and forces the Write request across several
     continuation (`C`) chunks plus one final (`F`) chunk. The server
     reassembles the chunks; the client then reads the value back and asserts
     the bytes match the written payload.
  3. Check that the client emitted a multi-frame write marker with more than
     one outbound chunk, and that the read-back length equals the written
     payload length.

This harness does not claim OPC Foundation certification: it only exercises
the local controlled-server link.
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
PAYLOAD_BYTES = 400

FRAMES_RE = re.compile(r"frames=(\d+)")
PAYLOAD_RE = re.compile(r"payload_bytes=(\d+)")
READBACK_RE = re.compile(r"Read back: (\d+) bytes")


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


def _require(line: str, pattern: re.Pattern, label: str) -> int:
    match = pattern.search(line)
    if not match:
        raise RuntimeError(f"marker line missing {label}: {line}")
    return int(match.group(1))


def main() -> int:
    log = open(
        pathlib.Path(tempfile.gettempdir()) / "opcua-chunk-server.log",
        "w",
        encoding="utf-8",
    )
    server = start_server(log)

    client = subprocess.Popen(
        ["moon", "run", "examples/live_chunk", "--target", "native"],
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
            raise RuntimeError("chunking client timed out")

        print(stdout.rstrip())
        if client.returncode != 0:
            raise RuntimeError(f"client exited with code {client.returncode}")

        write_line = next(
            (line for line in stdout.splitlines() if "Chunked write:" in line),
            None,
        )
        if write_line is None:
            raise RuntimeError("client did not emit the chunked write marker")
        frames = _require(write_line, FRAMES_RE, "frame count")
        payload = _require(write_line, PAYLOAD_RE, "payload bytes")
        if frames <= 1:
            raise RuntimeError(f"Write was not split: frames={frames}")
        if payload != PAYLOAD_BYTES:
            raise RuntimeError(
                f"payload mismatch: expected {PAYLOAD_BYTES}, got {payload}"
            )

        read_line = next(
            (line for line in stdout.splitlines() if "Read back:" in line),
            None,
        )
        if read_line is None:
            raise RuntimeError("client did not emit the read-back marker")
        readback = _require(read_line, READBACK_RE, "read-back bytes")
        if readback != PAYLOAD_BYTES:
            raise RuntimeError(
                f"read-back mismatch: expected {PAYLOAD_BYTES}, got {readback}"
            )

        print(
            "chunking harness: PASS "
            f"(frames={frames}, payload={payload} bytes, read-back={readback} bytes)"
        )
        return 0
    finally:
        if client.poll() is None:
            client.terminate()
        stop_server(server)


if __name__ == "__main__":
    sys.exit(main())
