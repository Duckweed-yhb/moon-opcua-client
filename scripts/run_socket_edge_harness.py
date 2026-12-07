"""Socket early-close and connect-deadline edge harness.

Three cases are driven through the ``live_socket_edge`` Native probe against a
local Python stub:

  handshake-close : the stub accepts then closes without replying. The client
                    read must map to a peer-close error instead of hanging.
  half-frame      : the stub writes a truncated UA-TCP header and closes. The
                    read must map to a mid-frame/truncation error.
  connect-timeout : no stub; the probe dials a non-routable address with a
                    short deadline. The connect must surface a distinct error
                    (timeout preferred) rather than blocking forever.

Stub-vs-real-server difference: a real OPC UA server negotiates a security
policy and replies on the OPN channel; here the stub only demonstrates the
transport-level close/half-frame paths. TLS/policy failure modes are out of
scope for this harness.
"""

import pathlib
import socket
import subprocess
import sys
import threading
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
PROBE = "examples/live_socket_edge"
HOST = "127.0.0.1"
# Non-routable RFC 5737/benchmark range; used only to exercise the connect
# deadline. On stacks that return an ICMP unreachable quickly the probe reports
# a generic connect failure instead of a timeout; both are distinct non-hang
# errors, and the harness records which one occurred.
BLACKHOLE_HOST = "10.255.255.1"
BLACKHOLE_PORT = 4840


def _stub_close_only(ready: threading.Event, holder: dict) -> None:
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind((HOST, 0))
    server.listen(1)
    holder["port"] = server.getsockname()[1]
    ready.set()
    conn, _ = server.accept()
    # Accept and close without writing any byte.
    conn.close()
    server.close()


def _stub_half_frame(ready: threading.Event, holder: dict) -> None:
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind((HOST, 0))
    server.listen(1)
    holder["port"] = server.getsockname()[1]
    ready.set()
    conn, _ = server.accept()
    # Three UA-TCP type bytes plus one stray byte: an incomplete 8-byte header.
    conn.sendall(b"HEL\x00")
    conn.shutdown(socket.SHUT_WR)
    conn.close()
    server.close()


def _run_probe(mode: str, host: str, port: int) -> subprocess.CompletedProcess:
    return subprocess.run(
        [
            "moon",
            "run",
            PROBE,
            "--target",
            "native",
            "--",
            mode,
            host,
            str(port),
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        cwd=str(ROOT),
        timeout=30,
    )


def _start_stub(builder) -> tuple[threading.Thread, dict]:
    ready = threading.Event()
    holder: dict = {}
    thread = threading.Thread(target=builder, args=(ready, holder), daemon=True)
    thread.start()
    ready.wait(timeout=5)
    return thread, holder


def main() -> int:
    failures = []

    # Case 1: handshake-close.
    thread, holder = _start_stub(_stub_close_only)
    result = _run_probe("handshake-close", HOST, holder["port"])
    thread.join(timeout=5)
    print(result.stdout.rstrip())
    if result.returncode != 0:
        failures.append("handshake-close probe exited non-zero")
    elif "peer closed" not in result.stdout:
        failures.append("handshake-close did not map to a peer-close error")

    # Case 2: half-frame.
    thread, holder = _start_stub(_stub_half_frame)
    result = _run_probe("half-frame", HOST, holder["port"])
    thread.join(timeout=5)
    print(result.stdout.rstrip())
    if result.returncode != 0:
        failures.append("half-frame probe exited non-zero")
    elif not any(
        marker in result.stdout for marker in ("mid-frame", "truncated", "header")
    ):
        failures.append("half-frame did not map to a truncation/mid-frame error")

    # Case 3: connect deadline against a non-routable peer.
    result = _run_probe("connect-timeout", BLACKHOLE_HOST, BLACKHOLE_PORT)
    print(result.stdout.rstrip())
    if result.returncode != 0:
        failures.append("connect-timeout probe exited non-zero")
    elif "EDGE connect-timeout" not in result.stdout:
        failures.append("connect-timeout did not report a distinct connect error")

    if failures:
        for item in failures:
            print("FAIL: " + item)
        return 1
    print("socket edge harness: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
