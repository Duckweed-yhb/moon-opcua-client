# DataChangeFilter percent deadband suppression and recovery (2026-12-17)

Date: 2026-12-17
Base version: moon-opcua-client 0.10.7 (base commit `1603618` before this round's commit)
Peer: controlled asyncua 1.1.8 server `scripts/run_test_server.py` on `127.0.0.1:4840`
Client: `examples/live_deadband` (`moon run examples/live_deadband --target native`)

## Spec basis (original wording checked before writing)

- OPC 10000-4 (Part 4) v1.05 §7.22.2 DataChangeFilter, Table 142: `deadbandType`
  value 2 is `Percent` — "PercentDeadband (This type is specified in OPC 10000-8).";
  `deadbandValue` Double is applied only if the trigger includes value changes and
  the deadbandType is set appropriately; "Deadband is ignored if the status of
  the data item changes."
- OPC 10000-8 (Part 8) v1.05.07 §7.2 PercentDeadband:
  "For this type of deadband the deadbandValue is defined as the percentage of the
  EURange. ... This range shall be multiplied with the deadbandValue and then
  compared to the actual value change to determine the need for a data change
  notification. The following pseudo code shows how the deadband is calculated:
  DataChange if (absolute value of (last cached value - current value) >
  (deadbandValue/100.0) * ((high-low) of EURange)))
  The range of the deadbandValue is from 0,0 to 100,0 per cent. Specifying a
  deadbandValue outside of this range will be rejected and reported with the
  StatusCode Bad_DeadbandFilterInvalid (see Table 61)."
- Part 4 §7.22.2 also defines "The last cached value is defined as the last value
  pushed to the queue." (the PercentDeadband pseudo code reuses that term).
- Part 8 §7.3 Table 61 `Bad_DeadbandFilterInvalid`: "The specified PercentDeadband
  is not between 0.0 and 100.0 or a PercentDeadband is not supported, since an
  EURange is not configured."

Threshold used in this run: EURange 0.0..100.0, `deadbandValue=10.0` =>
(10.0 / 100.0) * (100.0 - 0.0) = 10.0.

## Fixture boundary

- The server is the real asyncua 1.1.8 stack (`scripts/run_test_server.py`) over
  real UA-TCP; the client uses the real DataChangeFilter wire encoding
  (MonitoringFilter id 724). This is not a UA-TCP stub and not a simulator.
- Stock asyncua 1.1.8 does not implement PercentDeadband: `_is_deadband_exceeded`
  logs `DeadbandType Percent is not implemented !` and returns True for every
  sample. Therefore `scripts/run_test_server.py` adds a controlled fixture,
  `OPCUA_PERCENT_DEADBAND=1`, which implements the Part 8 §7.2 formula on the real
  monitored-item path, reading the monitored Variable's EURange Property from the
  address space when the monitored item is created. `OPCUA_DEADBAND_TRACE=1`
  keeps the absolute-deadband decision trace used by the earlier evidence
  directory `docs/evidence/2026-12-16-deadband-filter/`.
- No existing Demo node was changed: the fixture adds an `Analog` object with
  `Analog.PercentTemperature` (ns=2;s=Analog.PercentTemperature, Double baseline
  50.0, writable) and an `EURange` Property (Range Low=0.0, High=100.0).

## Write sequence and assertions (percent monitored item)

| Write | abs(last cached - current) | Threshold | Expected | Server fixture decision | Client line |
|---|---|---|---|---|---|
| initial 50.0 | — | 10.0 | initial DataChange | `last=None new=50.0 passed=True` | `[deadband] percent initial DataChange: value=50.0 PASS` |
| 55.0 | 5.0 | 10.0 | suppressed | `last=50.0 new=55.0 passed=False` | `[deadband] percent suppression: value=55.0 delta=5.0 threshold=10.0 PASS` |
| 59.0 | 9.0 | 10.0 | suppressed | `last=50.0 new=59.0 passed=False` | `[deadband] percent suppression: value=59.0 delta=9.0 threshold=10.0 PASS` |
| 60.0 | 10.0 | 10.0 | suppressed (strict `>` in the pseudo code: equal is not greater) | `last=50.0 new=60.0 passed=False` | `[deadband] percent boundary delta==threshold: value=60.0 delta=10.0 threshold=10.0 suppressed PASS` |
| 61.0 | 11.0 | 10.0 | delivered | `last=50.0 new=61.0 passed=True` | `[deadband] percent recovery: value=61.0 delta=11.0 threshold=10.0 PASS` |
| 66.0 | 5.0 | 10.0 | suppressed | `last=61.0 new=66.0 passed=False` | `[deadband] percent suppression: value=66.0 delta=5.0 threshold=10.0 PASS` |
| 52.0 | 9.0 | 10.0 | suppressed (cached baseline is the last pushed value 61.0, not the last sample 66.0) | `last=61.0 new=52.0 passed=False` | `[deadband] percent cached-baseline suppression: value=52.0 delta=9.0 threshold=10.0 PASS` |
| 51.0 | 10.0 | 10.0 | suppressed (boundary) | `last=61.0 new=51.0 passed=False` | `[deadband] percent boundary delta==threshold: value=51.0 delta=10.0 threshold=10.0 suppressed PASS` |
| 48.0 | 13.0 | 10.0 | delivered | `last=61.0 new=48.0 passed=True` | `[deadband] percent recovery: value=48.0 delta=13.0 threshold=10.0 PASS` |
| 95.0 | 47.0 | 10.0 | delivered | `last=48.0 new=95.0 passed=True` | `[deadband] percent recovery: value=95.0 delta=47.0 threshold=10.0 PASS` |

Every suppressed write is checked by three Publish rounds with no DataChange
notification; every delivered write waits for a PublishResponse carrying exactly
the written value. The existing absolute deadband 2.0 phase (evidence in
`docs/evidence/2026-12-16-deadband-filter/`) still runs first in the same client
session and subscription, unchanged; its lines appear in `02-client.log` before
the `[deadband]` percent lines.

## Reproduction

```powershell
# controlled server with both deadband fixtures (One terminal)
$env:OPCUA_DEADBAND_TRACE = "1"
$env:OPCUA_PERCENT_DEADBAND = "1"
python scripts/run_test_server.py
# another terminal (repo root)
moon run examples/live_deadband --target native
# or the full harness (starts/stops the server and asserts all markers)
python scripts/run_deadband_harness.py
```

## Result

- Client exit code 0; all `[deadband]` lines present (the CI step
  `DataChangeFilter absolute and percent deadband suppression and recovery`
  greps them verbatim).
- Harness prints `deadband harness: PASS`.
- Server fixture decisions match the client Publish stream line by line
  (10 percent-phase decisions: 1 initial + 6 suppressed + 3 delivered).

## Files

- `01-server.log`: controlled asyncua server startup + absolute
  `deadband fixture:` and percent `percent deadband fixture:` decisions.
- `02-client.log`: `moon run examples/live_deadband --target native` output,
  exit code 0.
- `03-harness.log`: harness summary from `python scripts/run_deadband_harness.py`.
