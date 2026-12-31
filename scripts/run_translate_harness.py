"""TranslateBrowsePathsToNodeIds harness against the controlled asyncua stack.

Timeline:
  1. Start the controlled asyncua 1.1.8 server with translation tracing on
     and wait until it accepts TCP. The fixture's PagedViewService wrapper
     delegates translate_browsepaths_to_nodeids to the stock asyncua
     ViewService (only Browse/BrowseNext are paged); it is not a UA-TCP stub.
  2. Launch examples/live_translate_browse_paths. One TypeId 554 request
     carries three BrowsePaths:
       - Objects -> Organizes -> Demo (ns=<ns>) -> HasComponent -> Temperature
         (ns=0) resolves to ns=<ns>;s=Demo.Temperature with
         remainingPathIndex=0xFFFFFFFF.
       - Objects -> Organizes -> NoSuchNode answers Bad_NoMatch (0x806F0000).
       - Missing.Start -> Organizes -> Demo answers Bad_NodeIdInvalid
         (0x80330000), the code asyncua 1.1.8 returns for an unknown starting
         node in this service.
  3. Assert the client markers and the server-side trace lines.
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
    full_env = dict(os.environ)
    full_env.update(
        {
            "OPCUA_TRANSLATE_TRACE": "1",
            "OPCUA_EVENTS": "0",
        }
    )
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
    log_path = pathlib.Path(tempfile.gettempdir()) / "opcua-translate-server.log"
    log = open(log_path, "w", encoding="utf-8")
    server, namespace = start_server(log)
    try:
        completed = subprocess.run(
            [
                "moon",
                "run",
                "examples/live_translate_browse_paths",
                "--target",
                "native",
                "--",
                HOST,
                str(PORT),
                str(namespace),
            ],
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
        expected_markers = [
            "TRANSLATE_SERVICE_RESULT status=00000000 PASS",
            (
                "TRANSLATE_PATH_SUCCESS index=0 status=00000000 targets=1 "
                f"target=ns={namespace};s=Demo.Temperature remaining=4294967295 PASS"
            ),
            "TRANSLATE_PATH_NO_MATCH index=1 status=806f0000 targets=0 PASS",
            "TRANSLATE_PATH_UNKNOWN_START index=2 status=80330000 targets=0 PASS",
            "Session closed",
            "translate browse paths: PASS",
        ]
        for marker in expected_markers:
            if marker not in stdout:
                raise RuntimeError(f"missing client marker: {marker}")

        with open(log_path, "r", encoding="utf-8", errors="replace") as fh:
            server_log = fh.read()
        trace_lines = [
            line
            for line in server_log.splitlines()
            if line.startswith("translate fixture:")
        ]
        if len(trace_lines) != 3:
            raise RuntimeError(
                f"expected 3 translate fixture trace lines, got {len(trace_lines)}"
            )
        if not any(
            "elements=2 status=0x00000000" in line and "Demo.Temperature" in line
            for line in trace_lines
        ):
            raise RuntimeError("server trace missing the successful two-element path")
        if not any(
            "starting=NodeId(Identifier=85" in line
            and "elements=1 status=0x806F0000 targets=[]" in line
            for line in trace_lines
        ):
            raise RuntimeError("server trace missing Bad_NoMatch for the missing target")
        if not any(
            "Missing.Start" in line
            and "elements=1 status=0x80330000 targets=[]" in line
            for line in trace_lines
        ):
            raise RuntimeError(
                "server trace missing Bad_NodeIdInvalid for the unknown starting node"
            )
        print("translate harness: PASS")
        return 0
    finally:
        log.flush()
        log.close()
        stop_server(server)


if __name__ == "__main__":
    sys.exit(main())
