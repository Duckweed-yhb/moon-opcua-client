# Pure-silent Publish deadline and KeepAlive exhaustion/cancel

Date: 2026-12-15

Scenario: the controlled asyncua 1.1.8 server runs with
`OPCUA_SILENT_PUBLISH=1` (`scripts/run_test_server.py`). It answers
HEL/OPN/CreateSession/ActivateSession/CreateSubscription/CreateMonitoredItems
normally, then **consumes every PublishRequest without sending a
PublishResponse while keeping the TCP connection open**. The MoonBit client
(`examples/live_silent_publish`, driven by `scripts/run_silent_publish_harness.py`)
therefore exercises the real-clock Publish deadline, KeepAlive idle window,
exhaustion and cancellation paths over a live socket rather than a killed TCP
link.

## What this is and is not

- It is a **controlled asyncua 1.1.8 fault-injection fixture**, not a UA-TCP
  stub. The server is a real OPC UA implementation and completes the full
  handshake/session/subscription setup over real UA-TCP frames.
- The silent Publish behavior is a deliberate harness switch, not normal
  asyncua behavior. This evidence proves client-side deadline/KeepAlive
  supervision and terminal-state handling; it does not claim a server-side
  Publish interoperability behavior beyond the setup requests that answer
  normally.

## Files

- `01-server.log`: controlled server output showing it consumed the
  PublishRequest and stayed open.
- `02-client.log`: client stdout (exit code 0).
- `03-harness.log`: harness summary line.

## Reproduction

```bash
python scripts/run_silent_publish_harness.py
```

The harness starts its own controlled server with `OPCUA_SILENT_PUBLISH=1` on
`127.0.0.1:4840`, runs `moon run examples/live_silent_publish --target native`,
and asserts: socket receive timeout on the unanswered Publish, armed Publish
deadline firing, `ReconnectScheduled(100)` then `ReconnectScheduled(200)`,
`ReconnectExhausted(clientcore: keepalive idle timeout)` as a terminal state,
and `ReconnectCancelled(clientcore: keepalive idle timeout)` after application
cancellation, with requests no longer admitted in both terminal states.
