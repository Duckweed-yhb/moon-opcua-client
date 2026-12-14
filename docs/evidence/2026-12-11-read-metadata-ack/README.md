# 2026-12-11 Read 元数据与 Publish 确认（本机真实链路）

受控服务器：asyncua 1.1.8，`scripts/run_test_server.py`，端点 `opc.tcp://127.0.0.1:4840`，
`SecurityPolicy None` + 匿名，命名空间 2，节点 `ns=2;s=Demo.Temperature`（Double，可写）。
客户端：Native 后端，`examples/live_read`、`examples/live_subscription`。
服务器以 `OPCUA_ACK_TRACE=1` 启动，使 asyncua 把每个携带确认的 Publish 请求打到日志里。

## 结论与对应证据

| 能力 | 证据 | 断言要点 |
|---|---|---|
| Read 响应源时间戳对外暴露 | `01-live_read.log` | 客户端先写入携带显式源时间戳的 DataValue，再以 `TimestampsToReturn::Both` 读回；回读源时间戳 `134414614646710000` ticks 与写入值逐 tick 相等 |
| Read 响应服务时间戳对外暴露 | `01-live_read.log` | 服务器在写入时自行填服务时间戳，回读得到 `134414614646722680` ticks，落在本次运行的墙钟窗口内 |
| Read 响应诊断数组对外暴露 | `01-live_read.log` | `ReadResponse.diagnostics` 解码成功且长度为 0，不再以「DiagnosticInfo 未实现」拒绝 |
| Publish 携带序列号确认 | `02-live_subscription.log` + `03-server-ack.log` | 客户端在收到序号 1 的 DataChange 后的下一次 Publish 携带 1 条确认；服务器日志独立记录 `publish request with acks [SubscriptionAcknowledgement(SubscriptionId=78, SequenceNumber=1)]` |

## 未覆盖的部分（不得写成已完成）

- **确认回执的确认区间**：asyncua 1.1.8 会在收到确认后把该序号从重传集合移除，但 Publish 响应的
  `results` 数组为空，不回逐条确认状态。因此 `AcknowledgementLedger` 的 **Good 确认 → 推进确认区间**
  这段只有单测（`clientcore/acknowledgement_wbtest.mbt`），本机真实链路只能证明「确认已到达服务器」。
  示例在 `results` 为空时打印「the acknowledgement stays pending」并保留该条目，不假装已确认。
- **Event / StatusChange 通知真实链路**（当日状态，后已补齐）：本仓受控服务器当时未构造事件发生器，
  两个通知体的解码只有单测（`services/subscription_wbtest.mbt`）。Event 于 2026-12-12、StatusChange 于
  2026-12-14 分别补齐真实链路，见 `docs/evidence/2026-12-12-event-local/` 与
  `docs/evidence/2026-12-14-statuschange-local/`；当前状态以 `CONFORMANCE.md` §4.5 与 `docs/ROADMAP.md` 为准。

## 复现

```sh
# 终端 1（本机 2026-12-11 以 OPCUA_ACK_TRACE=1 启动，用于抓取服务器侧确认日志）
OPCUA_ACK_TRACE=1 python scripts/run_test_server.py
# 终端 2
moon run examples/live_read --target native
moon run examples/live_subscription --target native
```

`01-live_read.log`、`02-live_subscription.log`、`03-server-ack.log` 是 2026-12-11 本机同一次运行的
原始输出（服务器日志只摘出确认相关行）。
