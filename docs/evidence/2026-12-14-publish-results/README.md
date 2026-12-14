# 2026-12-14 确认回执的确认区间（真实链路）

本目录记录 `examples/live_publish_results` 在 **node-opcua 2.191.0** 对端上验证 Publish 确认回执
的原始输出：服务器对每条 SubscriptionAcknowledgement 回一个 StatusCode，客户端据此推进确认区间。

## 为什么换对端

`CONFORMANCE.md` 第 4.5 节此前写着「asyncua 1.1.8 的确认回执 `results` 为空，确认区间推进仍只有
单测」。这句话只对 asyncua 成立：它收到确认后会把通知从待确认表里删掉，但 Publish 响应的
`results` 数组始终是空的，客户端根本没有可用来推进区间的输入。

第二套实现 node-opcua 在 `acknowledgeNotification` 里逐条给出结果
（`scripts/node-opcua/node_modules/node-opcua-server/dist/server_subscription.js:1060-1087`）：
序号还在待确认表里就回 `Good`，否则回 `BadSequenceNumberUnknown`（`0x807A0000`）。本仓已有的
node-opcua oracle（`scripts/node-opcua/run_node_opcua_server.mjs`）因此加了一个固定 NodeId
`ns=1;s=Demo.AckProbe` 的只读变量，供该探针订阅。

## 环境与命令

| 项 | 值 |
|---|---|
| 采集时间 | 2026-12-14T07:26:02Z（服务器日志时间戳，UTC） |
| 对端 | node-opcua **2.191.0**，`SecurityPolicy None` / `MessageSecurityMode None` / 匿名 |
| 端点 | `opc.tcp://127.0.0.1:4841`，订阅节点 `ns=1;s=Demo.AckProbe` |
| 客户端 | `moon run examples/live_publish_results --target native`（默认 `127.0.0.1 4841 1`） |
| MoonBit 工具链 | `moon 0.1.20261126 (ccd306a 2026-11-26)` |
| 原始日志 | [`01-live_publish_results.log`](./01-live_publish_results.log)（服务器 stdout + 客户端完整 stdout + stderr + 退出码） |
| 客户端退出码 | 0 |

## 客户端侧做了哪三步

1. **Publish 1（不带确认）**：收到序列号 1 的 DataChange，`results=0`；
2. **Publish 2（确认序号 1）**：服务器回 `0x00000000`（Good）。断言
   `acknowledged_through == 1` 且 `pending == 0`——确认区间推进了，条目出队；
3. **Publish 3（确认序号 900）**：序号 900 在客户端侧被登记为「已收到但通知在途中丢失」，
   服务器从未发过它，回 `0x807A0000`（`BadSequenceNumberUnknown`）。断言
   `acknowledged_through` 仍为 1、`pending == 1`——确认区间没有推进，条目留在待确认里等下一次
   Publish 重发。

第 3 步里**只有客户端的记账是构造的**（模拟一条丢失的通知），服务器对那次确认的回答是真实
报文；这不是 mock，客户端也没有绕过 `AcknowledgementLedger`——三次 Publish 都走同一个
`examples/live_publish_results` 的报文路径与 `clientcore/acknowledgement.mbt`。

## 这份证据能推到哪、不能推到哪

- **能推**：接上会回逐条结果的真实对端后，`AcknowledgementLedger::apply_results` 在真实链路上
  的两种走向都对——Good 推进 `acknowledged_through` 并清空待确认条目，非 Good 不推进且保留条目。
  `PublishResponse.results` 的解码（TypeId 829、结果数组）也第一次被真实报文覆盖。
- **能推**：`BadSequenceNumberUnknown`（`0x807A0000`）会被当作「未知代码」保留待确认，这正是
  `acknowledgement.mbt` 文档写的第三种分支。
- **不能推**：`Bad_SequenceNumberInvalid`（`0x80880000`，丢弃条目）分支。node-opcua 对未知序号
  回的是 `0x807A0000`，本探针走不到 `0x80880000`；该分支仍只有单测。
- **不能推**：断线重连后按确认区间续传、不重投已确认通知的跨连接行为。本探针只跑一条连接，
  重连重发路径仍由 `docs/evidence/2026-12-11-read-metadata-ack/` 的发送侧证据与单测覆盖。
- **不能推**：asyncua 的行为。asyncua 1.1.8 依然回空 `results`，用它对端只能证明发送侧。
- **已执行/未执行**：该探针**没有串入 CI**——它需要 `cd scripts/node-opcua && npm install`，
  而 `node_modules/` 不入库（与既有的 node-opcua 交叉验证同样只在本机跑）。本目录的证据来自
  本机一次运行。

## 复现

```sh
cd scripts/node-opcua
npm install node-opcua@2.191.0 --no-audit --no-fund
node run_node_opcua_server.mjs              # 终端一，默认 127.0.0.1:4841

moon run examples/live_publish_results --target native   # 终端二（默认 127.0.0.1 4841 1）
```
