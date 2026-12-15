# 2026-12-15 `Bad_SequenceNumberInvalid`（0x80880000）丢弃分支（UA-TCP 桩）

本目录记录 `examples/live_stub_guard ack-invalid` 的验证：桩在 PublishResponse 的 `results`
里回 `Bad_SequenceNumberInvalid`（`0x80880000`），客户端的 `AcknowledgementLedger` 必须丢弃该待
确认条目、不推进确认水位、且该序号仍被视为「需要投递」。这是 `CONFORMANCE.md` §4.5 Publish 行
与 §8 第 3 项里此前「`Bad_SequenceNumberInvalid` 丢弃分支仍只有单测」的补证（`Good` 与
`BadSequenceNumberUnknown` 已在 `docs/evidence/2026-12-14-publish-results/` 里验过）。

## 环境与命令

| 项 | 值 |
|---|---|
| 采集时间 | 2026-12-15T14:12:52+08:00 |
| 桩 | `scripts/ua_tcp_stub.py`（Python 3.13.5 标准库） |
| 客户端 | `moon run examples/live_stub_guard --target native -- ack-invalid 127.0.0.1 <port>` |
| 编排 | `python scripts/run_ua_stub_harness.py ack-invalid` |
| 原始日志 | [`01-ack-invalid.log`](./01-ack-invalid.log) |
| 退出码 | 0 |

## 客户端断言了什么

1. `AcknowledgementLedger::new(78, 16)` 记下收到序号 5（`record_received` 返回 `Recorded`）；
2. 用 `take_acknowledgements()` 构造 PublishRequest（携带 1 条确认：subscription 78, sequence 5）；
3. 桩回 PublishResponse（TypeId 829），`results` 数组长度为 1、值为 `0x80880000`；
4. `apply_results([0x80880000])` 之后：
   - `pending_count() == 0`（条目被丢弃）→ `Acknowledgement ledger: Bad_SequenceNumberInvalid (0x80880000) dropped the entry PASS`
   - `acknowledged_through() == None`（确认水位不动）
   - `needs_delivery(5) == true` → `Acknowledgement ledger: acknowledged_through unset, sequence 5 still needs delivery PASS`

桩日志（`01-ack-invalid.log`）：
`stub: received MSG chunk=F channel=1 token=1 seq=2 request=2 body=45` /
`stub: sent MSG F seq=2 request=2 bytes=120`；响应被 `@services.decode_publish_response` 解码并
断言无尾随字节，所以 `results[0]` 是从线上读出来的，不是构造值。

为什么需要桩：asyncua 1.1.8 的 `results` 始终为空（发送侧证据在
`docs/evidence/2026-12-11-read-metadata-ack/`），node-opcua 2.191.0 对未知序号回的是
`BadSequenceNumberUnknown`（`0x807A0000`），两者都走不到 `0x80880000` 这个分支。

## 这份证据能推到哪、不能推到哪

- **能推**：`apply_results` 对 `Bad_SequenceNumberInvalid` 的三条副作用（丢弃条目、水位不动、
  仍需投递）在真实 PublishResponse 帧上成立。
- **不能推**：参考实现会回 `0x80880000`——它们不会；这是客户端分支的负向帧验证，不是互操作证据。
- **不能推**：断线后按丢弃后状态重发的端到端链路；`needs_delivery(5)` 断言的是台账状态。
- **CI**：已串入 CI `live-interop` 的 `Negative-path UA-TCP stub scenarios` step 并逐行 grep。

## 复现

```sh
python scripts/run_ua_stub_harness.py ack-invalid
```
