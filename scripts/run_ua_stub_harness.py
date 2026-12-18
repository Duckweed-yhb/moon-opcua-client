"""Programmable UA-TCP stub scenarios driven through ``examples/live_stub_guard``.

Four scenarios, each asserting a rule the three reference servers never let the
client reach, all on real UA-TCP frames produced by ``scripts/ua_tcp_stub.py``:

  inbound-sequence      HEL/ACK -> OPN(None) -> one in-order MSG establishes the
                        baseline at sequence 5; the next response carries
                        SequenceNumbers 7 (skipped), 5 (replayed) and 6 (in
                        order). 7 and 5 must be rejected without advancing the
                        baseline, 6 must be accepted, and a following request
                        must still succeed on the same channel.
  notification-sequence five PublishResponses carry NotificationMessage
                        sequence numbers 5, 5, 4, 8 and 9. The tracker must
                        report Accepted, Duplicate, Stale(5), SkippedAhead(2)
                        and Accepted, with the last sequence never moving on
                        the stale frame.
  abort-chunk           the stub answers the first request with a `C`
                        continuation chunk, then an `A` abort chunk, and keeps
                        the connection open. The chunk assembler must report
                        Pending with 40 buffered bytes, then Aborted with the
                        buffer released, and the next request must be accepted
                        on the same channel.
  ack-invalid           the PublishResponse carries a single
                        Bad_SequenceNumberInvalid (0x80880000) result for the
                        acknowledgement sent. The ledger must drop the pending
                        entry, leave acknowledged_through unset, and keep the
                        sequence in "needs delivery".

What this proves and what it does not: these are real UA-TCP frames on a real
loopback socket exercising the client's own frame decoding, SequenceNumber
validation, notification tracker, chunk assembler and acknowledgement ledger.
The peer is a stub, not an OPC UA server, so it is negative-path evidence only;
the interoperability evidence for the three stacks is unchanged.
"""

import pathlib
import subprocess
import sys
import time

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from ua_tcp_stub import (  # noqa: E402
    BAD_SEQUENCE_NUMBER_INVALID,
    UaTcpStub,
    publish_response_body,
    read_response_body,
)

ROOT = pathlib.Path(__file__).resolve().parent.parent
PROBE = "examples/live_stub_guard"
CLIENT_TIMEOUT = 60


def _read_response(handle=1):
    return read_response_body(23.5, handle)


def _inbound_sequence_handler():
    state = {"requests": 0}

    def handler(conn, request):
        state["requests"] += 1
        rid = request["request_id"]
        if state["requests"] == 1:
            # The OPN response already consumed inbound SequenceNumber 1, so the
            # first service response is the in-order 2 and it sets the baseline.
            conn.send_symmetric("F", 2, rid, _read_response())
        elif state["requests"] == 2:
            conn.send_symmetric("F", 4, rid, _read_response())  # skipped: expected 3
            conn.send_symmetric("F", 2, rid, _read_response())  # replayed: expected 3
            conn.send_symmetric("F", 3, rid, _read_response())  # in order
        elif state["requests"] == 3:
            conn.send_symmetric("F", 4, rid, _read_response())
        else:
            conn.send_symmetric("F", 5, rid, _read_response())
        return False

    return handler


NOTIFICATION_SEQUENCES = [5, 5, 4, 8, 9]


def _notification_sequence_handler():
    state = {"requests": 0}

    def handler(conn, request):
        index = state["requests"]
        state["requests"] += 1
        sequence = NOTIFICATION_SEQUENCES[min(index, len(NOTIFICATION_SEQUENCES) - 1)]
        conn.send_symmetric(
            "F",
            2 + index,
            request["request_id"],
            publish_response_body(78, sequence, results=()),
        )
        return False

    return handler


def _abort_chunk_handler():
    state = {"requests": 0}

    def handler(conn, request):
        state["requests"] += 1
        rid = request["request_id"]
        if state["requests"] == 1:
            # 24 body bytes plus the 16-byte symmetric and sequence headers is
            # the 40 bytes the probe expects to see buffered.
            conn.send_symmetric("C", 1, rid, bytes(range(24)))
            conn.send_abort(2, rid, 0x80050000, "stub abort: partial message discarded")
        else:
            conn.send_symmetric("F", 2, rid, _read_response())
        return False

    return handler


def _ack_invalid_handler():
    state = {"requests": 0}

    def handler(conn, request):
        index = state["requests"]
        state["requests"] += 1
        conn.send_symmetric(
            "F",
            2 + index,
            request["request_id"],
            publish_response_body(78, 10, results=(BAD_SEQUENCE_NUMBER_INVALID,)),
        )
        return False

    return handler


SCENARIOS = {
    "inbound-sequence": (
        _inbound_sequence_handler,
        [
            "Sequence guard: baseline established at sequence 2 accepted PASS",
            "Sequence guard: skipped sequence rejected (expected 3, received 4) PASS",
            "Sequence guard: replayed sequence rejected (expected 3, received 2) PASS",
            "Sequence guard: rejected inbound count=2 PASS",
            "Sequence guard: baseline not advanced, sequence 3 accepted PASS",
            "Sequence guard: channel usable after rejections PASS",
        ],
    ),
    "notification-sequence": (
        _notification_sequence_handler,
        [
            "Notification tracker: accepted sequence 5 -> Accepted PASS",
            "Notification tracker: duplicate sequence 5 -> Duplicate PASS",
            "Notification tracker: stale sequence 4 -> Stale(5) PASS",
            "Notification tracker: skipped sequence 8 -> SkippedAhead(2) PASS",
            "Notification tracker: next sequence 9 -> Accepted PASS",
        ],
    ),
    "abort-chunk": (
        _abort_chunk_handler,
        [
            "Abort chunk: C chunk buffered 40 bytes, assembler Pending PASS",
            "Abort chunk: A chunk (0x41) surfaced as Aborted, buffer released PASS",
            "Abort chunk: next request accepted on the same channel PASS",
        ],
    ),
    "ack-invalid": (
        _ack_invalid_handler,
        [
            "Acknowledgement ledger: Bad_SequenceNumberInvalid (0x80880000) dropped the entry PASS",
            "Acknowledgement ledger: acknowledged_through unset, sequence 5 still needs delivery PASS",
        ],
    ),
}


def run_scenario(scenario: str) -> list:
    handler_factory, markers = SCENARIOS[scenario]
    stub = UaTcpStub(handler_factory())
    stub.start()
    failures = []
    try:
        completed = subprocess.run(
            [
                "moon",
                "run",
                PROBE,
                "--target",
                "native",
                "--",
                scenario,
                "127.0.0.1",
                str(stub.port),
            ],
            cwd=str(ROOT),
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=CLIENT_TIMEOUT,
        )
    except subprocess.TimeoutExpired:
        stub.join(timeout=1.0)
        print("stub log:")
        for line in stub.logs:
            print("  " + line)
        print("FAIL: %s timed out after %ds" % (scenario, CLIENT_TIMEOUT))
        return ["%s timed out" % scenario]
    stub.join(timeout=5.0)
    output = completed.stdout + completed.stderr

    print("$ moon run %s --target native -- %s 127.0.0.1 <port>" % (PROBE, scenario))
    print("---- stub log ----")
    for line in stub.logs:
        print("  " + line)
    print("---- client output ----")
    print(output.rstrip())
    print("---- end %s ----" % scenario)

    if stub.error():
        failures.append("%s: stub error %s" % (scenario, stub.error()))
    if completed.returncode != 0:
        failures.append("%s probe exited %d" % (scenario, completed.returncode))
    for marker in markers:
        if marker not in output:
            failures.append("%s missing marker: %s" % (scenario, marker))
    return failures


def main() -> int:
    requested = sys.argv[1:]
    scenarios = requested if requested else list(SCENARIOS)
    unknown = [name for name in scenarios if name not in SCENARIOS]
    if unknown:
        print("unknown scenario(s): " + ", ".join(unknown))
        return 2
    failures = []
    for scenario in scenarios:
        failures.extend(run_scenario(scenario))
    if failures:
        for item in failures:
            print("FAIL: " + item)
        return 1
    print("UA-TCP stub harness: PASS (%s)" % ", ".join(scenarios))
    return 0


if __name__ == "__main__":
    sys.exit(main())
