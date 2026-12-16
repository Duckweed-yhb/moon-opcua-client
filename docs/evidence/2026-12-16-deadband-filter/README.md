# DataChangeFilter absolute deadband suppression and recovery

Date: 2026-12-16

Scenario: `examples/live_deadband` connects to the controlled asyncua 1.1.8
server (`scripts/run_test_server.py`) on `127.0.0.1:4840`, creates a
subscription and one monitored item on `ns=2;s=Demo.Temperature` carrying
`DataChangeFilter(Trigger=StatusValue, DeadbandType=Absolute, DeadbandValue=2.0)`.
It then writes values inside and outside the 2.0 deadband and verifies both the
client Publish stream and the server's filter decisions:

| Write | Delta from previous sample | Expected | Observed client | Server fixture decision |
|---|---|---|---|---|
| initial 23.5 | — | initial DataChange | `23.5` | `old=None new=23.5 passed=True` |
| 25.0 | 1.5 | suppressed | none | `old=23.5 new=25.0 passed=False` |
| 25.8 | 0.8 | suppressed | none | `old=25.0 new=25.8 passed=False` |
| 28.0 | 2.2 | delivered | `28.0` | `old=25.8 new=28.0 passed=True` |
| 26.5 | -1.5 | suppressed | none | `old=28.0 new=26.5 passed=False` |
| 24.0 | -2.5 | delivered | `24.0` | `old=26.5 new=24.0 passed=True` |

## Controlled fixture and boundaries

- The server is a real asyncua 1.1.8 stack. The only fixture change is
  `OPCUA_DEADBAND_TRACE=1`, which logs every `_is_deadband_exceeded` decision
  (old/new value and `passed` boolean). No silent or abnormal server behavior
  is injected; asyncua natively applies the Absolute deadband.
- **This controlled fixture is not a UA-TCP stub** (`scripts/ua_tcp_stub.py` is
  not used here), and it is not a new interoperability stack.
- asyncua 1.1.8 implements only `DeadbandType=Absolute`; it logs
  `DeadbandType Percent is not implemented !` for Percent. Percent and
  NoDeadband encoders/decoders are covered by white-box tests only, and the
  CONFORMANCE row therefore remains **Partial**.

## Files

- `01-server.log`: controlled asyncua server startup + `deadband fixture`
  decision lines.
- `02-client.log`: client stdout (exit code 0).
- `03-harness.log`: harness summary line.

## Reproduction

```bash
python scripts/run_deadband_harness.py
```

The harness starts the controlled server with `OPCUA_DEADBAND_TRACE=1`, runs
`moon run examples/live_deadband --target native`, asserts every client marker,
and cross-checks the server fixture lines for suppression and recovery.
