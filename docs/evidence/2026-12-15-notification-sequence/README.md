# 2026-12-15 通知序号陈旧 / 跳跃（UA-TCP 桩）

本目录记录 `examples/live_stub_guard notification-sequence` 的验证：桩逐个 Publish 回应里放不同的
NotificationMessage.SequenceNumber，客户端用 `NotificationTracker::record` 判定，覆盖
`CONFORMANCE.md` §4.6「通知序列号追踪：去重、陈旧、跳跃区间」与 §8 第 4 项「通知序号陈旧/跳跃」。
asyncua 1.1.8 无法制造陈旧/跳跃的通知序号，只能由桩提供。

## 环境与命令

| 项 | 值 |
|---|---|
| 采集时间 | 2026-12-15T14:12:52+08:00 |
| 桩 | `scripts/ua_tcp_stub.py`（Python 3.13.5 标准库） |
| 客户端 | `moon run examples/live_stub_guard --target native -- notification-sequence 127.0.0.1 <port>` |
| 编排 | `python scripts/run_ua_stub_harness.py notification-sequence` |
| 原始日志 | [`01-notification-sequence.log`](./01-notification-sequence.log) |
| 退出码 | 0 |

## 五轮 Publish 与判定

桩对每个 PublishRequest 回 PublishResponse（TypeId 829），其中 NotificationMessage.SequenceNumber
依次为 5、5、4、8、9，且每条都带一个 DataChangeNotification（TypeId 811，一条监控项通知）。

| 轮次 | 线上序号 | 客户端判定 | 日志行 |
|---|---|---|---|
| 1 | 5 | `Accepted` | `Notification tracker: accepted sequence 5 -> Accepted PASS` |
| 2 | 5 | `Duplicate` | `Notification tracker: duplicate sequence 5 -> Duplicate PASS` |
| 3 | 4 | `Stale(5)`，且 `last_sequence` 仍为 5 | `Notification tracker: stale sequence 4 -> Stale(5) PASS` |
| 4 | 8 | `SkippedAhead(2)`（缺 6、7），`last_sequence` 推进到 8 | `Notification tracker: skipped sequence 8 -> SkippedAhead(2) PASS` |
| 5 | 9 | `Accepted`（顺序恢复） | `Notification tracker: next sequence 9 -> Accepted PASS` |

桩日志（`01-notification-sequence.log`）显示每个响应帧的 seq 与 requestId 一一对应：
`stub: sent MSG F seq=2 request=2 bytes=116` … `seq=6 request=6 bytes=116`。每帧再用
`@services.decode_publish_response` 解码，断言响应无尾随字节、`notification.sequence_number`
与桩放的序号相等后才交给 tracker，所以判定不是对构造值的断言，而是对真实报文解码结果的断言。

## 这份证据能推到哪、不能推到哪

- **能推**：`NotificationTracker` 的去重、陈旧（且不推进水位）、跳跃（报告缺失条数并推进）、
  恢复接受四条规则都在真实 PublishResponse 帧上成立。
- **不能推**：服务器重传（`available_sequence_numbers`）后的去重链路——那是「确认区间」的证据，
  见 `docs/evidence/2026-12-14-publish-results/`。
- **不能推**：参考实现的互操作；桩只做到 ChannelOpen，订阅/监控项并未在桩上建立（PublishRequest
  是直接构造的），所以这是负向帧证据，不是订阅互操作证据。
- **CI**：已串入 CI `live-interop` 的 `Negative-path UA-TCP stub scenarios` step 并逐行 grep。

## 复现

```sh
python scripts/run_ua_stub_harness.py notification-sequence
```
