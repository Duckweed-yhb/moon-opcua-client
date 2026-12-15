# 2026-12-15 `A` 中止块（UA-TCP 桩）

本目录记录 `examples/live_stub_guard abort-chunk` 对 `C` 中间块后接 `A` 中止块的验证，覆盖
`CONFORMANCE.md` §4.2「Secure Conversation `C`/`F` 分块重组与 `A` 中止」与 §8 第 4 项
「`A` 中止块真实触发源」。asyncua 1.1.8 与 node-opcua 2.191.0 都不主动发 `A` 块（此前的探测见
`docs/evidence/2026-12-08-chunking-local/03-nodeopcua-abort-probe.log`），所以由桩在真实 UA-TCP 帧上发。

## 环境与命令

| 项 | 值 |
|---|---|
| 采集时间 | 2026-12-15T14:12:52+08:00 |
| 桩 | `scripts/ua_tcp_stub.py`（Python 3.13.5 标准库） |
| 客户端 | `moon run examples/live_stub_guard --target native -- abort-chunk 127.0.0.1 <port>` |
| 编排 | `python scripts/run_ua_stub_harness.py abort-chunk` |
| 原始日志 | [`01-abort-chunk.log`](./01-abort-chunk.log) |
| 退出码 | 0 |

## 桩在线上发了什么、客户端断言了什么

| 步骤 | 线上帧（stub log 原文） | 客户端断言 |
|---|---|---|
| 第 1 个 Read（探测方自己按 `encode_symmetric_chunk` 封装，未占用通道的在途槽位） | `stub: sent MSG C seq=1 request=1 bytes=48`（chunk type `0x43`，body 24 字节） | `ChunkAssembler::push` 返回 `Pending`，`buffered_bytes()==40`（16 字节对称+序号头 + 24 字节 body）→ `Abort chunk: C chunk buffered 40 bytes, assembler Pending PASS` |
| 同上 | `stub: sent MSG A seq=2 request=1 abort=0x80050000 (stub abort: partial message discarded) bytes=85`（chunk type `0x41`，body 带 StatusCode + 原因） | `push` 返回 `Aborted`，`buffered_bytes()==0` → `Abort chunk: A chunk (0x41) surfaced as Aborted, buffer released PASS` |
| 第 2 个 Read（走 `ClientHandshake::send_service`） | `stub: sent MSG F seq=2 request=2 bytes=70` | `accept_service_response` 接受并解出 ReadResponse → `Abort chunk: next request accepted on the same channel PASS` |

连接全程保持打开：桩发完 `A` 块没有断开，客户端的下一个请求在同一连接、同一通道令牌上得到
正常响应，说明中止块只清掉了部分重组缓冲，没有破坏连接或通道状态。

## 这份证据能推到哪、不能推到哪

- **能推**：接收侧对 `A` 中止块的识别、部分缓冲释放（`ChunkAssembler` 在真实帧上的
  `Pending→Aborted`、`buffered_bytes 40→0`），以及中止后通道仍可用。
- **不能推**：把 `A` 块走完 `ClientHandshake` 重组路径的能力——按现有设计，`A` 块由传输层
  `ChunkAssembler` 处理，`reassemble_symmetric` 明确拒绝中止块（该边界在 §4.2 里已写），本探针
  也只把 `C`/`A` 交给 `ChunkAssembler`。第 1 个请求由探针自行封装帧，是因为通道对象同一时刻
  只允许一个在途请求，而中止的请求不会得到响应；这一点在探针源码注释里写明。
- **不能推**：参考实现会主动发 `A`；它们仍然不会（这也是本场景只有桩证据的原因）。
- **CI**：已串入 CI `live-interop` 的 `Negative-path UA-TCP stub scenarios` step 并逐行 grep。

## 复现

```sh
python scripts/run_ua_stub_harness.py abort-chunk
```
