"""Inbound multi-chunk SecureConversation harness against asyncua server.

Timeline:
  1. Start the controlled OPC UA server and wait until it accepts TCP.
  2. Launch the ``live_inbound_chunk`` Native client. It declares a small
     ReceiveBufferSize in its HELLO, establishes a SecureChannel/Session, and
     reads the long read-only ``Demo.LargeText`` node. The peer splits the
     ReadResponse into continuation (`C`) chunks plus one final (`F`) chunk.
     The client accumulates the chunks in arrival order, validates consecutive
     SequenceNumbers and the shared RequestId through the reassembler, and
     asserts the decoded String matches the stored 620-byte payload.
  3. Check that the response carried more than one chunk with at least one
     `C` chunk and exactly one `F` chunk, that SequenceNumbers are
     consecutive, and that the reassembled value length matches the payload.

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
EXPECTED_TEXT_BYTES = 620

CHUNKS_RE = re.compile(r"total=(\d+) c=(\d+) f=(\d+)")
BYTES_RE = re.compile(r"bytes=([0-9,]+)")
SEQ_RE = re.compile(r"sequences=([0-9,]+)")
READBACK_RE = re.compile(r"LargeText: (\d+) bytes")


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


def _ints(match: re.Match) -> list[int]:
    return [int(part) for part in match.group(1).split(",") if part]


def main() -> int:
    log = open(
        pathlib.Path(tempfile.gettempdir()) / "opcua-inbound-server.log",
        "w",
        encoding="utf-8",
    )
    server = start_server(log)

    client = subprocess.Popen(
        ["moon", "run", "examples/live_inbound_chunk", "--target", "native"],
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
            raise RuntimeError("inbound chunking client timed out")

        print(stdout.rstrip())
        if client.returncode != 0:
            raise RuntimeError(f"client exited with code {client.returncode}")

        chunks_line = next(
            (line for line in stdout.splitlines() if "Inbound chunks:" in line),
            None,
        )
        if chunks_line is None:
            raise RuntimeError("client did not emit the inbound chunk marker")

        chunks = CHUNKS_RE.search(chunks_line)
        if not chunks:
            raise RuntimeError("chunk counts missing from marker: " + chunks_line)
        total, c_count, f_count = int(chunks.group(1)), int(chunks.group(2)), int(chunks.group(3))
        if total <= 1 or c_count < 1:
            raise RuntimeError(f"response was not split: total={total} c={c_count}")
        if f_count != 1:
            raise RuntimeError(f"expected one final chunk, got f={f_count}")

        bytes_match = BYTES_RE.search(chunks_line)
        if not bytes_match:
            raise RuntimeError("per-chunk bytes missing: " + chunks_line)
        chunk_bytes = _ints(bytes_match)
        if len(chunk_bytes) != total:
            raise RuntimeError(
                f"chunk byte count {len(chunk_bytes)} does not match total {total}"
            )

        seq_match = SEQ_RE.search(chunks_line)
        if not seq_match:
            raise RuntimeError("sequence numbers missing: " + chunks_line)
        sequences = _ints(seq_match)
        if len(sequences) != total:
            raise RuntimeError(
                f"sequence count {len(sequences)} does not match total {total}"
            )
        for prev, nxt in zip(sequences, sequences[1:]):
            if nxt != prev + 1:
                raise RuntimeError(
                    f"SequenceNumbers not consecutive: {sequences}"
                )

        read_line = next(
            (line for line in stdout.splitlines() if "LargeText:" in line),
            None,
        )
        if read_line is None:
            raise RuntimeError("client did not emit the read-back marker")
        readback = READBACK_RE.search(read_line)
        if not readback:
            raise RuntimeError("read-back bytes missing: " + read_line)
        readback_bytes = int(readback.group(1))
        if readback_bytes != EXPECTED_TEXT_BYTES:
            raise RuntimeError(
                f"read-back mismatch: expected {EXPECTED_TEXT_BYTES}, "
                f"got {readback_bytes}"
            )

        print(
            "inbound chunking harness: PASS "
            f"(chunks={total}, c={c_count}, f={f_count}, "
            f"bytes={chunk_bytes}, sequences={sequences}, "
            f"read-back={readback_bytes} bytes)"
        )
        return 0
    finally:
        if client.poll() is None:
            client.terminate()
        stop_server(server)


if __name__ == "__main__":
    sys.exit(main())
