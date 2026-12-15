# 2026-12-15 入站 SequenceNumber 乱序 / 重放（UA-TCP 桩）

本目录记录 `examples/live_stub_guard inbound-sequence` 在 `scripts/ua_tcp_stub.py`
（Python 标准库，临时回环端口）上对入站 SequenceNumber 严格序的验证。这是 CONFORMANCE.md
§4.3「入站 SequenceNumber 严格序校验」与 §8 第 4 项「入站序号乱序/重放」缺的真实帧证据：
三套参考实现（asyncua / node-opcua / open62541）都不会发乱序或重放帧，只有桩能造出来。

## 环境与命令

| 项 | 值 |
|---|---|
| 采集时间 | 2026-12-15T14:12:52+08:00 |
| 桩 | `scripts/ua_tcp_stub.py`（Python 3.13.5 标准库，仅回环，临时端口） |
| 客户端 | `moon run examples/live_stub_guard --target native -- inbound-sequence 127.0.0.1 <port>` |
| 编排 | `python scripts/run_ua_stub_harness.py inbound-sequence` |
| 原始日志 | [`01-inbound-sequence.log`](./01-inbound-sequence.log) |
| 退出码 | 0 |

## 桩在线上发了什么、客户端断言了什么

桩先正常完成 `HEL→ACK` 与 `OPN(None)`（OPN 响应的 SequenceNumber 是 1），之后：

| 客户端请求 | 桩回的帧（stub log 原文） | 客户端结果 |
|---|---|---|
| 第 1 个 Read（req=2） | `MSG F seq=2 request=2 bytes=70` | 按序接受，基线建立为 2 → `baseline established at sequence 2 accepted PASS` |
| 第 2 个 Read（req=3） | `MSG F seq=4 request=3`（跳号） | 拒绝：`securechannel: unexpected SequenceNumber, expected 3 but received 4` → `skipped sequence rejected (expected 3, received 4) PASS` |
| 同上 | `MSG F seq=2 request=3`（重放已接受过的 2） | 拒绝：`expected 3 but received 2` → `replayed sequence rejected (expected 3, received 2) PASS` |
| 同上 | `MSG F seq=3 request=3`（按序） | 接受，证明被拒帧没有推进基线 → `baseline not advanced, sequence 3 accepted PASS` |
| 第 3 个 Read（req=4） | `MSG F seq=4 request=4` | 接受 → `channel usable after rejections PASS` |

每一帧都是真实 UA-TCP MSG 帧：8 字节公共头 + 8 字节对称安全头（channel=1, token=1）+ 8 字节序号头
（seq, requestId）+ 一个可解码的 ReadResponse（TypeId 634，单条 DataValue Double）。桩日志里的
`bytes=70` 就是整帧长度；被接受的帧还会经 `@services.decode_read_response` 解码，断言结果数与
字节长度完全一致。

## 这份证据能推到哪、不能推到哪

- **能推**：`SecureChannel` 入站严格序（`sequence.mbt` 的 `accept_inbound`）在真实 UA-TCP 帧上
  对跳号和重放都返回明确错误、且被拒值不推进基线；拒绝之后按序帧仍被接受、通道仍可用。
- **不能推**：参考实现的行为。桩不是 OPC UA 服务器，只做到 `ChannelOpen`；本证据只覆盖负向路径，
  互操作证据仍是三套栈的 Browse/Read/Write/Close。
- **不能推**：序号回绕（0xFFFFFFFF→1）的真实帧验证——那种帧由单测与发送侧规则覆盖，桩未构造。
- **CI**：该场景已串入 CI `live-interop` 的 `Negative-path UA-TCP stub scenarios` step 并逐行 grep。

## 复现

```sh
python scripts/run_ua_stub_harness.py inbound-sequence
moon run examples/live_stub_guard --target native -- inbound-sequence 127.0.0.1 <stub 端口>
```
