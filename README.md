# moon-opcua-client

简体中文 | [English](README_EN.md)

`moon-opcua-client` 是使用 MoonBit 实现的 OPC UA 客户端核心库，为本地及受控工业网络提供可复用的 UA-TCP 传输、SecureChannel/Session 状态机、数据访问、订阅和故障恢复能力。项目终态明确限定为 `SecurityPolicy None + MessageSecurityMode None + Anonymous`，不把生产安全接入作为目标。

## 解决什么真实问题

OPC UA 广泛用于 PLC、传感器、产线设备和工业软件之间的数据访问。MoonBit 生态已有 `oilleelssq-wq/moonua` 提供 UA Binary 数据模型与编解码原语，但此前缺少负责真实网络连接、通道与会话生命周期、服务调用、订阅和故障恢复的客户端。本项目补齐这一层，使 MoonBit 程序能够在受控工业网络中浏览节点、采集数据、写入设定值，并作为边缘采集器或协议网关的基础组件。

本项目属于**工具库——通用协议库与可复用基础组件**。它不是针对某一台设备编写的脚本，也不是把现有 OPC UA SDK 包一层；真实协议职责由 MoonBit 实现，`asyncua`、`node-opcua` 和 `open62541` 只作为互操作测试对端。

## 最终符合性目标（项目终态）

本项目定位为**面向受控工业数据采集场景的、边界封闭的 OPC UA Client/Server 数据访问客户端子集**，不宣称完整 OPC UA SDK 或 CTT 认证。以下内容是最终交付边界，而非临时限制：

| 维度 | 最终目标 |
| --- | --- |
| 规范基线 | OPC UA Part 2/3 1.05.06；Part 4/6 1.05.07 |
| 传输与编码 | `opc.tcp`、UA-TCP、UA Binary |
| 安全与身份 | 仅 `SecurityPolicy None`、`MessageSecurityMode None`、Anonymous |
| 服务集合 | OpenSecureChannel；Create/Activate/CloseSession；Browse/BrowseNext/TranslateBrowsePathsToNodeIds；Read/Write；CreateSubscription/CreateMonitoredItems/DeleteMonitoredItems/Publish/Republish/DeleteSubscriptions/TransferSubscriptions |
| 数据访问类型 | OPC UA BuiltInType 0–25 全部 26 个标量族，逐族都有真实链路证据（含 23 DataValue、24 Variant、25 DiagnosticInfo 作为 Variant 的值）；同质一维数组（含显式类型空数组）；以 Variant 为元素类型的异构数组与递归嵌套 Variant（深度上限 100 层，满足 Part 6 §5.1.9）；带维度校验的多维矩阵 |
| 真实网络目标 | Native |
| 纯协议核心目标 | JavaScript、Wasm、Wasm-GC（不提供 socket I/O） |

**永久非目标**：签名或加密通道、证书链校验、用户名或 X.509 身份、端点发现、上述集合之外的服务、服务器侧、PubSub、Companion Specification 与 CTT 认证。后续开发只补齐这一最终范围内的字段、行为、互操作证据和可靠性，不扩张协议或安全范围。

完整能力矩阵、限制和证据入口统一记录在 [CONFORMANCE.md](CONFORMANCE.md)，开发顺序见 [docs/ROADMAP.md](docs/ROADMAP.md)；两份文档采用同一终点。

- **Native**：真实网络客户端，含 Native TCP FFI，可连接真实 OPC UA 端点完成握手、会话、浏览、读写与订阅闭环。
- **JavaScript / Wasm / Wasm-GC**：仅编译并验证纯协议核心（编解码、状态机、队列与策略），不提供 socket I/O，不能独立发起网络连接。

## 安装

```bash
moon add Duckweed/moon-opcua-client@0.12.0
```

模块使用 MoonBit 1.0 的 `moon.pkg` 包配置，需要 `moonc` 不低于 `1.0.0-rc1`。

`0.12.0` 已于 2026-12-31 发布到 Mooncakes，可用 `moon view Duckweed/moon-opcua-client@0.12.0` 核对。`0.12.0` 把封闭服务集合从 15 项扩为 16 项，新增 OPC 10000-4 §5.8.4 `TranslateBrowsePathsToNodeIds`（TypeId 554/557）：`services/translate_browse_paths.mbt` 新增 `RelativePathElement`/`RelativePath`/`BrowsePath`/`BrowsePathTarget`/`BrowsePathResult`/`TranslateBrowsePathsToNodeIdsRequest`/`TranslateBrowsePathsToNodeIdsResponse`、TypeId 554 请求编码/解码、TypeId 557 响应解码（逐结果 StatusCode/Targets 原样保留与诊断数组）与响应夹具编码器；请求构造器按 §5.8.4/§7.30 校验至少 1 条 browse path、relativePath elements 非空、targetName 非 null、命名空间索引在 UInt16 与 100000 上限，null `referenceTypeId` 合法（全部 References）；新增 6 项白盒测试（请求/响应往返、空数组/截断/畸形字段精确错误文本、`Bad_NodeIdUnknown` 0x80340000 / `Bad_NoMatch` 0x806F0000 / `Bad_BrowseNameInvalid` 0x80600000 逐结果保真、Browse/BrowseNext 不回归），四后端测试数 native 273、js/wasm/wasm-gc 各 269。受控 asyncua 1.1.8 真实栈（`scripts/run_test_server.py`；`PagedViewService` 补委托 stock `ViewService.translate_browsepaths_to_nodeids`，不是 UA-TCP 桩）上新增 `examples/live_translate_browse_paths` + `scripts/run_translate_harness.py`：一条请求中 `Objects --Organizes--> Demo --HasComponent--> Temperature` 解析为 `ns=2;s=Demo.Temperature`（remainingPathIndex=4294967295），`NoSuchNode` 返回逐结果 `Bad_NoMatch`（0x806f0000），未知起始节点 `Missing.Start` 返回逐结果 `Bad_NodeIdInvalid`（0x80330000，asyncua 1.1.8 实际返回码）；服务端日志记录三条解析；CI `live-interop` 新增 `TranslateBrowsePathsToNodeIds against asyncua` step 逐行 grep；证据 `docs/evidence/2026-12-31-translate-browse-paths/`。边界：仅 asyncua 1.1.8 一栈验证该服务；`Bad_NodeIdUnknown`/`Bad_BrowseNameInvalid` 与远端目标/`Uncertain_ReferenceOutOfServer` 仅白盒夹具覆盖；空数组/缺失 targetName 由客户端本地精确拒绝；未验证 node-opcua/open62541 的该服务。

`0.11.3` 已于 2026-12-31 发布到 Mooncakes，可用 `moon view` 指定 `0.11.3` 核对。`0.11.3` 仅做文档修正（不改库源码、公开 API、示例、脚本、夹具、测试、证据或任何断言）：修正 `docs/ACCEPTANCE.md` 残留的 `0.11.1` 字样与 `CHANGELOG.md` 段落间空行，并同步版本常量与文档锚点。

`0.11.2` 已于 2026-12-31 发布到 Mooncakes，可用 `moon view` 指定 `0.11.2` 核对。`0.11.2` 仅做文档口径修正（不改库源码、公开 API、示例、脚本、夹具、测试、证据或任何断言）：删除 CONFORMANCE §4.5 TransferSubscriptions 行边界列残留的 0.11.0 旧句（`sendInitialValues=true` 只记录不重发当前值、同会话自迁 `Bad_NothingToDo` 未断言），与 0.11.1 Phase 4 已构造并断言的口径统一；修正 §4.5/§4.6 两行表格多出的列与 DataChangeFilter 行未转义的 `|Δ|`；同步版本常量与 `docs/ACCEPTANCE.md` 的申报书引用说明。

`0.11.1` 已于 2026-12-31 发布到 Mooncakes，可用 `moon view` 指定 `0.11.1` 核对。`0.11.1` 在 0.11.0 的 §6.7 恢复链路上补齐 §5.14.7 / §6.7 的回退与边界分支（不改协议实现、不改既有 Phase 1–3 断言）：受控夹具 `OPCUA_RECOVERY_FIXTURE=1` 新增 `OPCUA_RECOVERY_SEND_INITIAL_VALUES=1`（成功迁移且 `sendInitialValues=true` 时，Reporting 数据监控项无排队值则下一次 Publish 重复最后已发值、有排队值则保留队列并发送下一值，按 §5.14.7 Table 94）与 `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0`（把另一会话持有、`PublishingInterval=777.0` 的真实订阅在跨会话迁移时拒绝为逐结果 `Bad_SubscriptionIdInvalid` 0x80280000），并为 `CreateSubscription`/`CreateMonitoredItems`/`PublishResult` 增加服务端观测日志；`examples/live_recover_67` 新增 Phase 4：同会话自迁 `TransferSubscriptions` 返回 `Bad_NothingToDo`（0x800F0000，Table 96），不可迁移订阅返回 `Bad_SubscriptionIdInvalid` 后按 §6.7 回退 CreateSubscription → CreateMonitoredItems → 写入 83.5 → Publish 收到 83.5（`PHASE4_FALLBACK_PUBLISH subscription=81 sequence=2 value=83.5`），`sendInitialValues=true` 无排队值重复 84.5（seq 3）、有排队值发送 85.5（seq 4）；`scripts/run_recover_67_harness.py` 与 CI step 追加 Phase 4 断言（CI 逐行 grep 27 条）；库源码、公开 API 与白盒测试数不变（native 267、其余 263）；证据 `docs/evidence/2026-12-31-recover-67-branches/`。边界：stock asyncua 1.1.8 无 TransferSubscriptions，状态码与重发由受控夹具补齐；不可迁移订阅以 `PublishingInterval=777.0` 夹具约定标记；`sendInitialValues=false` 未单独构造；仅 asyncua 一栈。

`0.11.0` 已于 2026-12-30 发布到 Mooncakes，可用 `moon view` 指定 `0.11.0` 核对。`0.11.0` 响应 12 月黑客松报名初审第五次驳回（终态排除了订阅断线恢复标准行为、封闭服务集合缺 `Republish` 与 `TransferSubscriptions`、恢复示例只是重建会话与订阅），补齐 OPC 10000-4 §6.7 Re-establishing connections 与 TransferSubscriptions（TypeId 841/844）并写入 §3 终态服务集合：`services/subscription.mbt` 新增 `TransferResult`、`TransferSubscriptionsRequest`（`new` 校验至少一个订阅 id 且全部非负）/`TransferSubscriptionsResponse` 与 TypeId 841 编码、TypeId 844 解码、响应夹具编码器；`clientcore/session.mbt` 新增 `ClientSession::begin_reactivation`（`Active` 相位保留原会话令牌转入 `ActivatePending`，供新 SecureChannel 上以旧令牌调 ActivateSession）；新增 3 项白盒测试，四后端测试数变 native 267、其余 263。受控夹具 `OPCUA_RECOVERY_FIXTURE=1`（真实 asyncua 1.1.8 栈，不是 UA-TCP 桩）补齐 stock asyncua 缺少的三项标准行为：断链不删会话与订阅、新连接 ActivateSession 重绑会话与订阅回调、TransferSubscriptions 迁移真实订阅并回报 availableSequenceNumbers（过期会话由原生路径回 `ServiceFault Bad_SessionIdInvalid` 0x80250000）。`examples/live_recover_67` + `scripts/run_recover_67_harness.py` 在真实 UA-TCP 上走完两段：断链后新连接 ActivateSession 返回 Good → Republish 循环取回 79.5 → `Bad_MessageNotAvailable`（0x807b0000）→ Publish 续传 80.5；断链过期后 ActivateSession 返回 `ServiceFault Bad_SessionIdInvalid`（0x80250000）→ 新建会话 → TransferSubscriptions 返回 `status=00000000 available=[1,3,4]`（未知 id 返回 `Bad_SubscriptionIdInvalid` 0x80280000）→ Republish 取回 81.5 → Publish 续传 82.5 → 删除订阅、关闭会话；证据 `docs/evidence/2026-12-30-recover-67/`，CI step `Re-establishing connections §6.7 (ActivateSession re-assign, TransferSubscriptions, Republish loop)`。边界：`sendInitialValues=true` 只记录不重发当前值，`Bad_NothingToDo` 分支与“TransferSubscriptions 失败后新建订阅”回退分支未在示例构造，仅验证 asyncua 一栈；`live_reconnect`/`live_liveness` 保留为重建会话的对照路径。

`0.10.13` 已于 2026-12-19 发布到 Mooncakes，可用 `moon view` 指定 `0.10.13` 核对。`0.10.13` 收口五项维护清单中的真实链路与白盒缺口：`securechannel/sequence.mbt` 新增 `SequenceState::rejected_inbound_count`（`clientcore/handshake.mbt` 暴露 `ClientHandshake::rejected_inbound_count`），被拒的重复/倒退/跳号/越界入站序号在不推进基线的同时计数（UA-TCP 桩真实帧断言计数为 2）；受控夹具 `OPCUA_REPUBLISH_ERRORS=1`（真实 asyncua 1.1.8 栈，不是 UA-TCP 桩）在真实 TypeId 835 响应上区分 `Bad_MessageNotAvailable`（0x807B0000）与 `Bad_SubscriptionIdInvalid`（0x80280000），`examples/live_republish` 断言两者互不混淆，CONFORMANCE §4.5 Republish 行升为 Supported（stock asyncua 返回 Good+空消息，错误码由夹具补齐）；`examples/live_queue_overflow` Phase 4 对比 `discardOldest=true`（保留 50.3/50.4）与 `discardOldest=false`（保留最旧 50.1、队尾替换为带 bit 7 的 50.4），再写 51.5 三个监控项恢复；新增分块重组边界白盒（仅 `C` 无 `F` 拒绝、reset 丢弃半消息）；新增 4 项白盒测试，四后端测试数变 native 264、其余 260；证据 `docs/evidence/2026-12-19-republish-errors/`、`docs/evidence/2026-12-19-discard-oldest/`。`queueSize=1` 下 Overflow 位置位仍不可构造，BrowseNext/入站序号/通知序号仍按 Partial 口径记录。

`0.10.12` 已于 2026-12-19 发布到 Mooncakes，可用 `moon view` 指定 `0.10.12` 核对。`0.10.12` 把通知队列溢出的 Overflow InfoBits（bit 7）、丢弃计数、FailBack 与恢复推进到真实链路：受控夹具 `OPCUA_QUEUE_OVERFLOW=1`（真实 asyncua 1.1.8 栈，不是 UA-TCP 桩）在 monitored-item 真实入队路径上计数丢弃并按 OPC 10000-4 §5.13.1.5 / §7.21 Table 140 / §7.38 Table 177 给新的 DataValue 置 bit 7（`queueSize > 1` 才置位、`queueSize = 1` 保持 0）；`examples/live_queue_overflow` Phase 3 在同一订阅下连写 4 次打满 `queueSize=1` 与 `queueSize=2` 两个队列，打印 `value=40.4 overflow_bit=0 dropped=3` 与 `value=40.3/40.4 overflow_bit=1 dropped=2`，150 ms 真实 socket 读超时进入 FailBack（`failed_back=1`、pending=0），消费迟到 PublishResponse 后写入 41.5 两个监控项各恢复收到 1 条 `overflow_bit=0` 的通知；新增 1 项白盒测试（PublishResponse 往返保留 DataValue Overflow InfoBits bit 7），四后端测试数变 native 260、其余 256；证据 `docs/evidence/2026-12-19-queue-overflow/`。明确未覆盖：**`queueSize=1` 下 Overflow bit 置位按 §7.38 不可构造且 stock asyncua 不置位**（只验证 bit 必须为 0），`discardOldest=false` 替换队尾未实测，`FailBack` 是 Publish 超时策略而非队列溢出的因果；CONFORMANCE §4.5 Republish 行保持 Partial（`Bad_MessageNotAvailable` 在 asyncua 1.1.8 不可构造），§4.6 FailBack 行保持 Supported。

`0.10.11` 已于 2026-12-18 发布到 Mooncakes，可用 `moon view` 指定 `0.10.11` 核对。`0.10.11` 补齐订阅的 Republish 服务（TypeId 832/835，OPC 10000-4 §5.14.6）：`services/subscription.mbt` 新增 `NotificationMessage`、`RepublishRequest`/`RepublishResponse` 与请求编码、响应解码，并把 Publish 与 Republish 共用的 NotificationMessage 解析抽成一处；`PublishResponse` 对外暴露 `publish_time`；2 项白盒测试；四后端测试数变 native 259、其余 255。真实链路 `examples/live_republish` + `scripts/run_republish_harness.py` 在受控 asyncua 1.1.8 上写 `Demo.Temperature=77.5` 触发真实 DataChange，Publish 得序号 1，Republish(1) 返回同序号、同 PublishTime、同条数且 ServiceResult Good，服务端日志 `re-publishing ack 1`；同一 seq 再取与取未发送序号 901 在该服务器上返回空 NotificationMessage 且状态仍 Good（asyncua 的 `republish` 命中即 pop、未命中直接返回空消息），故 `Bad_MessageNotAvailable` 分支在真实栈不可构造，CONFORMANCE §4.5 该行记 Partial；证据 `docs/evidence/2026-12-18-republish/`。

`0.10.10` 已于 2026-12-18 发布到 Mooncakes，可用 `moon view` 指定 `0.10.10` 核对。`0.10.10` 只修 CI 断言脚本（`grep` 固定字符串匹配），规范符合性内容与 `0.10.9` 相同。`0.10.9` 在真实 open62541 v1.3.19 服务器（oracle 新增 `Demo.Pressure`/`Demo.Humidity` 只读节点）上跑通订阅闭环 CreateSubscription → CreateMonitoredItems → 写值 `26.25` 触发 DataChange → DeleteMonitoredItems → DeleteSubscriptions，并用同一 `ReadRequest` 批量读取 3 个 NodeId（25.75/101.3/45.0）；`examples/live_crosscheck` 逐行输出 `[crosscheck-sub]` 断言，CI open62541 step 逐行 grep；`services/subscription.mbt` 新增 DeleteMonitoredItems（TypeId 781/784）编解码与 2 项白盒测试；A 中止块在固定 open62541 源码中没有出站路径、不可构造，§4.2 保持 Partial；证据 `docs/evidence/2026-12-18-open62541-subscription/`。

`0.10.8` 已于 2026-12-18 发布到 Mooncakes。`0.10.8` 在受控 asyncua 1.1.8 真实栈（`scripts/run_test_server.py` 未修改）上补齐通知队列溢出与有界重排队列溢出转 FailBack 的真实链路（`examples/live_queue_overflow` + `scripts/run_queue_overflow_harness.py`：800 ms 发布间隔、`queueSize=1`/`discardOldest=true` 的监控项连写 4 次只收到最新值 30.4、Status Good 且 Overflow 位 0、通知序号 delta=+1、tracker Accepted；`Requeue` 容量 1 下两次 150 ms socket 超时，第二次溢出转 FailBack（`failed_back=1`、返回 `clientcore: requeue queue full`）且已入队条目 handle/标签/body 不变、迟到 keep-alive 消费后通道可用；证据 `docs/evidence/2026-12-18-queue-overflow/`），CONFORMANCE §4.6 该行升为 Supported，新增 1 项白盒测试，四后端测试数变 native 255、其余 251。

`0.10.7` 已于 2026-12-17 发布到 Mooncakes。`0.10.7` 在受控 asyncua 1.1.8 真实栈上补齐 DataChangeFilter 百分比死区的真实链路（受控夹具 `OPCUA_PERCENT_DEADBAND=1` 按 OPC 10000-8 §7.2 实现 PercentDeadband 判定并读节点 EURange Property；`examples/live_deadband` 在 `ns=2;s=Analog.PercentTemperature`、EURange 0.0..100.0、deadbandValue=10.0（阈值 10.0）上断言 |Δ|≤阈值 55.0/59.0/66.0/52.0 与 |Δ|==阈值 60.0/51.0 被抑制、|Δ|>阈值 61.0/48.0/95.0 恢复投递；证据 `docs/evidence/2026-12-17-datachange-deadband/`），CONFORMANCE §4.5 该行升为 Supported，测试数不变（native 254、其余 250）。`0.10.6` 已于 2026-12-17 发布到 Mooncakes。`0.10.6` 在真实 open62541 v1.3.19 服务器上复现 BrowseNext 过期/非法 ContinuationPoint 安全失败（已释放游标与篡改游标都返回逐结果 `BadContinuationPointInvalid` `0x804A0000`，空/超上限 `continuationPoints` 数组由 `BrowseNextRequest::new` 本地精确拒绝，会话游标池占满返回逐结果 `BadNoContinuationPoints` `0x804B0000`；已收集的 21 条引用不丢且同一会话通道可继续 Browse；证据 `docs/evidence/2026-12-17-browse-next-stale-cp/`），`BrowseNextRequest::new` 新增 100000 项数组与 65535 字节单游标上限（1 项新白盒测试），四后端测试数变 native 254、其余 250；超时过期在 open62541 上不可构造（ContinuationPoint 无 TTL），仍由单测覆盖，CONFORMANCE §4.5 BrowseNext 行保留 Partial；该版本同时吸收 `0.10.5` 之后两笔未发版文档提交（DiagnosticInfo §5.2.2.12 引用与 Variant 携带 DiagnosticInfo 的容错说明）。`0.10.5` 与 `0.10.4` 均为纯文档修订，无代码变更：`0.10.4` 修正 CHANGELOG 版本日期与五处证据目录名，`0.10.5` 统一各文档之间的里程碑状态、历史数字与日期（详见 CHANGELOG）；`0.10.5` 的代码、测试与公开 API 与 `0.10.3` 相同。`0.10.3` 响应报名初审第四次驳回：Variant 递归嵌套上限从 8 层提高到 Part 6 §5.1.9 要求的「解码器至少支持 100 层」（`MAX_VARIANT_NESTING = 100`，第 101 层返回 `uabinary: Variant nesting exceeds 100 levels`），新增 100 层链解码成功、101 层链解码拒绝、101 层值校验拒绝三条构造字节白盒测试（四后端测试数 native 253、其余 249）；该上限的验证方式是本地单测，真实链路证据仍为两层嵌套。`0.10.2` 已于 2026-12-16 发布到 Mooncakes。`0.10.2` 修正 0.10.0 的 BrowseNext 实测回归（CP 复用被判成协议错误、引用数写死为 20）并保留真实服务器分页：open62541 最小 oracle 在 `ns=2;s=Paging` 下提供 21 个引用（20 个子节点 + 1 个 `HasTypeDefinition`），`examples/live_browse_next` 以 maxReferencesPerNode=5 走完 5 页，断言页数、累计引用数、非末页 ContinuationPoint 非空、末页 CP 为空、分页集合与单页全量（NodeId+ReferenceType 键控）一致；`BrowsePaginator` 保留 CP 超 65535 字节、空 CP 仍返回结果、无待续 CP 等安全失败精确错误，连续页返回同一 CP 字节按规范视为合法、由页数与引用数上限兜底；新增 9 项白盒测试（四后端测试数 native 251、其余 247）。`0.9.0` 已于 2026-12-16 发布到 Mooncakes。`0.9.0` 新增 DataChangeFilter（MonitoringFilter 编码 id 724，绝对/百分比死区）：`services/subscription.mbt` 新增 `DataChangeTrigger`、`DeadbandType`、`DataChangeFilter`（含参数校验）、`encode_data_change_filter` / `decode_data_change_filter` 与 `encode_create_monitored_items_request_with_data_change_filters`（既有 `encode_create_monitored_items_request` 与 `MonitoredItem` 签名不变）；新增 16 项白盒测试（含负值、越界百分比、非有限值、非法编码等精确错误断言），四后端测试数 native 226→242、其余三后端 222→238；新增 `examples/live_deadband` + `scripts/run_deadband_harness.py`，在受控 asyncua 1.1.8 夹具上验证死区内写入被抑制、死区外恢复投递（`docs/evidence/2026-12-16-deadband-filter/`）；百分比死区因 asyncua 1.1.8 未实现而仅由编解码/白盒覆盖，CONFORMANCE §4.5 该能力记 Partial。`0.8.0` 已于 2026-12-15 发布到 Mooncakes。`0.8.0` 补齐 §4.6 `Publish deadline 与 KeepAlive 空闲窗口` / `KeepAlive 超时联动重连规划` 的纯静默与耗尽/取消链路：新增 `examples/live_silent_publish` 与 `scripts/run_silent_publish_harness.py`，受控 asyncua 1.1.8 以 `OPCUA_SILENT_PUBLISH=1` 收到 Publish 后不应答并保持 TCP 打开，客户端在真实时钟上验证 Publish deadline、`ReconnectScheduled` 退避、`ReconnectExhausted` 与 `ReconnectCancelled` 终态（证据 `docs/evidence/2026-12-15-silent-publish-liveness/`）；新增 20 项白盒测试（含 Publish 编解码与非法输入精确错误断言），四后端测试数 native 206→226、其余三后端 202→222；并新增 `docs/ACCEPTANCE.md` 验收自查、`.mbti` 入仓说明与数字对账。`0.7.9` 已于 2026-12-15 发布到 Mooncakes。`0.7.9` 只加单元测试与文档：把 `0.7.8` 由 UA-TCP 桩与常驻接收循环验证过的行为补进 `moon test`（`securechannel/sequence_test.mbt`、`clientcore/notification_tracker_test.mbt`、`clientcore/notification_queue_test.mbt`、`uatcp/chunk_assembler_test.mbt`），四后端测试数 native 191→206、其余三后端 187→202。`0.7.8` 补齐 §8 第 4 项余下四项证据：可编程 UA-TCP 桩（`scripts/ua_tcp_stub.py`，Python 标准库）与 `examples/live_stub_guard` 在真实帧上验证入站 SequenceNumber 乱序/重放被拒且不推进基线、通知序号陈旧/跳跃的追踪判定、`C` 后接 `A` 中止块释放缓冲且通道仍可用、`Bad_SequenceNumberInvalid`（0x80880000）丢弃分支；`examples/live_subscription` 的通知队列改成 `resident_receive_loop` 常驻接收循环整批喂入，并验证单批超限整批拒绝。`0.7.7` 把 BuiltInType 的最后两族补上真实链路：`Null`（0）由 asyncua 1.1.8 受控服务器发出、客户端读回 `null`（`examples/live_read_builtin_types` 现为 25 行，CI 逐行断言），`XmlElement`（16）由 node-opcua 2.191.0 oracle 发出、客户端读回 `<Demo><v>7</v></Demo>`（新示例 `examples/live_read_xml_element`）；至此 0–25 全部 26 族都有逐族互操作证据，证据目录 `docs/evidence/2026-12-15-null-xmlelement/`，库源码与公开 API 与 `0.7.4` 相同。`0.7.6` 校准文档里的实测数字与复用边界（测试数 191/187、`uabinary` 编解码层 1699 行约占 17.5%、包结构里 NodeId 与 23–25 的本地实现说明）；`0.7.5` 修的是 `CONTRIBUTION.md` 里把递归嵌套 Variant 记成永久非目标的旧口径。`0.7.4` 在 `0.7.3` 的能力上补齐 BuiltInType 23/24/25：DataValue、Variant、DiagnosticInfo 可直接作为 Variant 的值，`element_type=24` 的数组允许元素各自不同类型（异构 `Variant[]`），元素也可以再是 Variant 数组（递归嵌套，发布时上限 8 层）；`examples/live_read_builtin_types` 在同一受控服务器上多读两个节点并逐条比对（`Demo.BuiltinVariantArray` = `array[7,"hi",true]`、`Demo.BuiltinVariantNested` = `array[array[7,8] element_type=24]`），CI 逐行断言。`0.7.3` 在 `0.7.0` 的能力上新增两项真实链路：21 个 BuiltInType 标量族的逐族读取与值比对（`examples/live_read_builtin_types`，CI 逐行断言），以及发布结果确认回执的确认区间（`examples/live_publish_results`：Good 把 `acknowledged_through` 推进到 1、`Bad_SequenceNumberUnknown 0x807A0000` 不推进）；同时修掉了 live 读取撞上分页上限 8 的问题（夹具把节点挪到独立对象 `DemoBuiltin` 下，NodeId 未改）。`0.7.0` 在 `0.6.1` 的基础上新增事件监控（EventFilter 编码与 EventNotificationList 真实链路）、四类非数值标量（NodeId / StatusCode / LocalizedText / QualifiedName）真实链路探针，以及 StatusChangeNotification 真实链路。`0.6.1` 已含 `0.5.0` 的数据范围（BuiltInType 0–22 标量、同质一维数组含显式类型空数组、带维度校验的多维矩阵）与 Read 元数据、OpenSecureChannel Renew、六个服务响应的诊断数组解码、分桶队列与 FailBack 的真实链路断言。

**`0.6.1` 及更早的包不含事件监控、四类标量探针与状态变更通知**（自 `0.7.0` 起随版发布）；**`0.7.3` 之前的包不含 BuiltInType 21 族逐族读取与确认区间实测**；**`0.7.4` 之前的包把 BuiltInType 23–25 与递归嵌套 Variant 排除在范围外**。

### 快速验收入口

- 安装与包信息：`moon add Duckweed/moon-opcua-client@0.12.0`、`moon view Duckweed/moon-opcua-client@0.12.0`
- 自动测试：Native 273 项；JavaScript、Wasm、Wasm-GC 各 269 项（2026-12-31 本机实测，失败 0）
- 真实互操作：asyncua 1.1.8、node-opcua 2.191.0、open62541 v1.3.19；BuiltInType 0–25 共 26 族逐族有真实链路证据（`Null` 走 asyncua，`XmlElement` 走 node-opcua）
- CI：main 与 tag 上连续多次五作业全绿，数字对账基线为 run `#85 @ a9de4ac`（2026-12-15 取证，五个作业含 `live OPC UA …`、`open62541 third-implementation cross-check` 与 `release metadata`），0.8.0 发布提交的 run `#86 @ a2d88a7` 同样五作业全绿（见 `docs/ACCEPTANCE.md`）；更早的运行见 [Actions](https://github.com/Duckweed-yhb/moon-opcua-client/actions)

**从 `0.3.0` 升级需注意两处破坏性变更**：`ResponseHeader` 新增 `string_table : Array[String]`，`CreateSessionResponse` 新增 `anonymous_policy_id : String?`，直接构造这两个结构的代码需补上字段。更早的 `0.2.0`（2026-12-07）不含分块重组、断线重连、订阅生命周期与响应 `RequestHandle` 关联，使用旧版时应以对应版本文档和 API 为准。

## 当前实现

### 真实服务器端到端读写（Native）

```bash
python -m pip install -r scripts/requirements-interop.txt
python scripts/run_test_server.py
# 另一个终端
moon run examples/live_read --target native
```

该命令通过真实 TCP 完成 `HEL/ACK -> OpenSecureChannel -> CreateSession ->
ActivateSession -> Browse -> BrowseNext -> Read -> Write -> Read back ->
CloseSession`：先按分页游标走完 Demo 分支浏览，发现 Temperature 后读取受控
服务器的 Double 节点 `ns=2;s=Demo.Temperature = 23.5`，回写 `25.75` 并再次读取
校验一致性，最后主动关闭会话。`examples/live_handshake` 可单独诊断传输和通道握手。

`moon run examples/live_subscription --target native` 在受控服务器上跑通
CreateSubscription → CreateMonitoredItems → Publish（DataChange 通知解码）→
DeleteSubscriptions 闭环；`moon run examples/live_reconnect --target native`
配合 `scripts/run_reconnect_harness.py` 复现受控服务器被杀掉再拉起后的自动重连与
会话重建；`moon run examples/live_liveness --target native` 配合
`scripts/run_liveness_harness.py` 复现 KeepAlive 空闲超时后按退避重连、重建订阅
与监控项，并在链路恢复后继续收到 DataChange；`moon run
examples/live_requeue --target native` 配合 `scripts/run_requeue_harness.py`
复现旧通道上超时的请求按 Requeue 策略入有序队列，断线重连、重建会话后由宿主
分配新句柄与新请求头、用原始 body 重编码、重新武装 deadline，响应按归属标签
命中并取回原本超时的那条结果。

`moon run examples/live_silent_publish --target native` 配合 `scripts/run_silent_publish_harness.py` 在受控 asyncua 1.1.8 的 `OPCUA_SILENT_PUBLISH=1` 夹具上验证纯静默 Publish：TCP 链路保持打开但服务器收到 Publish 后不应答，客户端按真实时钟触发 Publish deadline、KeepAlive 空闲窗口到期、退避重试、重试预算耗尽与取消终态（证据 `docs/evidence/2026-12-15-silent-publish-liveness/`）。

`moon run examples/live_recover_67 --target native -- 127.0.0.1 4840 <namespace>` 配合 `scripts/run_recover_67_harness.py`（夹具 `OPCUA_RECOVERY_FIXTURE=1`、`OPCUA_REPUBLISH_ERRORS=1`、`OPCUA_REPUBLISH_TRACE=1`、`OPCUA_RECOVERY_SEND_INITIAL_VALUES=1`、`OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0`）按 OPC 10000-4 §6.7 走完两段真实断链恢复：① 断链后新 SecureChannel 上以原会话令牌 ActivateSession（重绑会话与订阅，不重建）→ Republish 循环取回未读 Publish 留下的序号 → Publish 续传；② 断链至会话过期后 ActivateSession 返回 `ServiceFault Bad_SessionIdInvalid` → 新建会话 → TransferSubscriptions 迁移订阅（回报 availableSequenceNumbers，未知 id 返回 `Bad_SubscriptionIdInvalid`）→ Republish 取回 → Publish 续传（证据 `docs/evidence/2026-12-30-recover-67/`）；0.11.1 Phase 4 补回退与边界分支：同会话自迁 `Bad_NothingToDo`（0x800f0000）、不可迁移订阅 `Bad_SubscriptionIdInvalid`（0x80280000）后按 §6.7 回退 CreateSubscription → CreateMonitoredItems → 写入 83.5 → Publish 收到 83.5、`sendInitialValues=true` 无排队值重复 84.5（seq 3）/有排队值发 85.5（seq 4），服务端日志记录拒绝/回退创建/PublishResult/sendInitialValues（证据 `docs/evidence/2026-12-31-recover-67-branches/`）。

`moon run examples/live_translate_browse_paths --target native -- 127.0.0.1 4840 <namespace>` 配合 `scripts/run_translate_harness.py` 在受控 asyncua 1.1.8 真实栈（`PagedViewService` 委托 stock `ViewService.translate_browsepaths_to_nodeids`，环境变量 `OPCUA_TRANSLATE_TRACE=1` 仅记录服务端解析日志，不是 UA-TCP 桩）上发送一条 TypeId 554 请求：`Objects --Organizes--> Demo --HasComponent--> Temperature` 解析为 `ns=2;s=Demo.Temperature`（`remainingPathIndex=4294967295`），缺失目标返回逐结果 `Bad_NoMatch`（0x806f0000），未知起始节点返回逐结果 `Bad_NodeIdInvalid`（0x80330000，asyncua 1.1.8 实际返回码；`Bad_NodeIdUnknown` 0x80340000 由白盒夹具保留）（证据 `docs/evidence/2026-12-31-translate-browse-paths/`）。

`moon run examples/live_crosscheck --target native` 对第二套独立实现栈 node-opcua
2.191.0（`scripts/node-opcua/`，服务器默认 `opc.tcp://127.0.0.1:4841`）跑同一套
Browse → Read → Write → 回读 → CloseSession 闭环；`moon run
examples/live_badcode --target native` 配合 `scripts/run_read_write_badcode_harness.py`
在受控 asyncua 服务器上复现三类真实坏码：读取不存在节点返回 BadNodeIdUnknown
`0x80340000` 且会话可继续复用，写入只读变量返回 BadUserAccessDenied `0x801F0000`
且逐节点结果保序，删除未知 subscription id 返回 BadSubscriptionIdInvalid
`0x80280000` 且坏码保留在结果数组。

仓库目前实现了可连接真实 OPC UA 服务器的 Native 网络客户端，以及可跨后端测试的协议核心：

- UA-TCP 8 字节公共消息头，以及 `HEL`、`ACK`、`ERR` 消息编解码；
- 严格的小端序与 UTF-8 基础操作；
- 能处理 TCP 半包、粘包且带容量上限的增量分帧器；
- 有界的 Secure Conversation `C`/`F` 分块重组和 `A` 中止处理；
- 相互独立的 SequenceNumber 与 RequestId 状态及回绕检查；
- NodeId 本地实现，覆盖 Numeric / String / Guid / ByteString 标识符与 TwoByte / FourByte / Numeric / String 紧凑线序；Variant 覆盖 BuiltInType 0–25 标量（含 DataValue / Variant / DiagnosticInfo 作为 Variant 值；规范 §5.1.9 说明 Variant 不应携带 DiagnosticInfo，解码器对编码字节 25 按容错解码并保留）、同质一维数组（含显式类型空数组）、以 Variant 为元素类型的异构数组与递归嵌套 Variant（深度上限 100 层，满足 Part 6 §5.1.9「解码器至少支持 100 层」，第 101 层显式拒绝；该上限由本地构造字节的白盒测试验证，真实链路只覆盖两层嵌套），以及带维度校验的多维矩阵；DataValue 对外暴露值、StatusCode、源/服务时间戳与皮秒，DiagnosticInfo 七个字段全量解码（DiagnosticInfo 自身嵌套上限 8 层，是独立限额；Part 6 v105 §5.2.2.12 要求解码器至少支持 4 层递归、预期不超过 10 层）；
- 通用服务 RequestHeader 编码；
- OpenSecureChannel Issue 请求/响应与通道令牌封装；Renew 由 `renew_none` 与 `renew_channel` / `accept_renew_response` 实现，沿用通道 id 发 OPN(Renew)、校验入站序号与 RequestId、替换令牌，并在受控服务器上跑出真实链路 `channel=6 token 13 -> 14`，续期后继续浏览、读写与订阅（`docs/evidence/2026-12-12-renew-local/`）；
- `OPN`、`CLO` 单终块 Secure Conversation 封装；`MSG` 大报文支持拆 `C` 中间块 + `F` 终块，入站跨块聚合校验序号连续与 RequestId 一致（请求/响应方向均已本机真实链路验证；`A` 中止块由 UA-TCP 桩在真实帧上验证：先 `C` 后 `A`，部分缓冲释放且通道仍可用，两个主流实现均不主动发送（`docs/evidence/2026-12-15-abort-chunk/`））；
- `SecurityPolicy None` 下的匿名 CreateSession 请求编码及响应解码；
- 匿名 ActivateSession 请求，以及服务器 Nonce 和证书校验结果响应解码；
- 可选删除订阅的 CloseSession 请求与响应解码；
- 默认视图 Browse 请求与 BrowseResponse/ReferenceDescription 解码（含 ExpandedNodeId、QualifiedName、LocalizedText），以及带类型的 Read 请求和保序的 Read 响应/DataValue 解码；
- BrowseNextResponse（TypeId 536）解码，带结果数、引用数和 continuation point 字节上限；`BrowseNextRequest::new` 拒绝空数组、超过 100000 项的数组与超过 65535 字节的游标；分页编排器保留原结果索引关联游标，支持正常续传与显式释放，限制最大页数与累计引用数，遇到无效或过期游标安全失败且不丢弃已收集引用（真实 open62541 上已复现已释放/篡改游标返回 `BadContinuationPointInvalid`，`docs/evidence/2026-12-17-browse-next-stale-cp/`）；
- TranslateBrowsePathsToNodeIds（TypeId 554/557）：`services/translate_browse_paths.mbt` 编解码 `TranslateBrowsePathsToNodeIdsRequest`/`Response`（BrowsePath/RelativePath/RelativePathElement/BrowsePathResult/BrowsePathTarget），`new` 校验至少 1 条 browse path、relativePath elements 非空、targetName 非 null、命名空间 UInt16 与 100000 上限，null `referenceTypeId` 合法；解码保留逐结果 StatusCode/Targets 与 DiagnosticInfo；真实链路 `examples/live_translate_browse_paths`（`docs/evidence/2026-12-31-translate-browse-paths/`）；
- WriteRequest（TypeId 673）/WriteResponse（TypeId 676）编解码，`WriteRequest::pair_response` 校验结果数量后把逐节点 StatusCode 与原始写入项配对；
- Read 响应元数据：每个结果携带源/服务时间戳与两组皮秒，响应携带诊断信息数组（单响应上限 4096 条）；真实链路先写带源时间戳的值再回读，源时间戳逐 tick 相等；
- `ReadRequest::pair_response` 在校验结果数量后，把每个 DataValue 与原始 NodeId/AttributeId 安全配对，避免异常服务器响应造成节点和值错位；
- 连接阶段非阻塞 connect 加 deadline，超时映射为明确错误而非永久阻塞；传输无关的退避重连策略（最大次数、指数退避、可取消），重连后重建 SecureChannel 与 Session；
- CreateSubscription（TypeId 787/790）、CreateMonitoredItems（751/754）、DeleteMonitoredItems（781/784）、Publish（826/829）三类 NotificationData（DataChange 811 / EventNotificationList 916 / StatusChangeNotification 820）解码、Republish（832/835）、TransferSubscriptions（841/844）、DeleteSubscriptions（847/850）编解码；`PublishResponse::matches_subscription` 按订阅 id 校验归属，监控项结果数与请求配对，坏状态码原样保留；未知 NotificationData 类型显式拒绝；EventNotificationList 与 StatusChangeNotification 的真实链路均已跑通，并自 `0.7.0` 随版发布：受控服务器每 300 ms 发一次事件，客户端在 Server 对象的 EventNotifier 上按 EventFilter 解出 Severity/SourceName/Message 并断言（`docs/evidence/2026-12-12-event-local/`）；状态变更由受控服务器在订阅建立后每 0.8 s 入队 `BadTimeout`，客户端解出 `status=0x800B0000`（`docs/evidence/2026-12-14-statuschange-local/`，见 CONFORMANCE.md 第 4.5 节）；open62541 第三实现已验证：`examples/live_crosscheck` 在真实 open62541 v1.3.19 上跑通 CreateSubscription → CreateMonitoredItems → 写值触发 DataChange → DeleteMonitoredItems → DeleteSubscriptions 闭环，并同一 ReadRequest 批量读 3 个 NodeId（`docs/evidence/2026-12-18-open62541-subscription/`）；§6.7 恢复链路见 `examples/live_recover_67`（Republish 重取错误码 `docs/evidence/2026-12-19-republish-errors/`、恢复流程 `docs/evidence/2026-12-30-recover-67/`、0.11.1 Phase 4 回退与 `sendInitialValues` 分支 `docs/evidence/2026-12-31-recover-67-branches/`）；
- 通知序列号追踪：重复序号去重、低于已投递序号判为陈旧、序号跳跃上报缺失区间；Publish deadline 与 KeepAlive 空闲窗口判定；UA-TCP 桩在真实 PublishResponse 帧上验证 5→接受、5→重复、4→`Stale(5)`（水位不动）、8→`SkippedAhead(2)`、9→接受（`docs/evidence/2026-12-15-notification-sequence/`）；
- 通知确认台账：`AcknowledgementLedger` 记录尚未确认的序号并在下一次 Publish 中携带，断线重连后重发，服务器已确认的序号不再投递给调用方；服务器不回逐条确认结果时保留待确认状态，不假装已确认；
- DataChangeFilter（MonitoringFilter id 724）：`DataChangeFilter::new` 校验 trigger、deadband 类型与死区值（有限、非负、Percent 0..100、NoDeadband 须为 0），`encode_data_change_filter` / `decode_data_change_filter` 往返；`encode_create_monitored_items_request_with_data_change_filters` 按监控项位置携带过滤器（数量不匹配或与 EventFilter 同时出现显式拒绝），旧 `encode_create_monitored_items_request` 与 `MonitoredItem` 签名保持不变；真实链路见 `examples/live_deadband` + `scripts/run_deadband_harness.py`：绝对死区 2.0（`docs/evidence/2026-12-16-deadband-filter/`）与百分比死区 10.0（受控 asyncua 1.1.8 夹具 `OPCUA_PERCENT_DEADBAND=1` 按 OPC 10000-8 §7.2 实现判定，`docs/evidence/2026-12-17-datachange-deadband/`）；
- KeepAlive 超时联动重连：空闲超时记一次失败并按退避重连，重连期间再次超时继续计入重试预算，耗尽与取消为终态，链路恢复后重置预算并允许发请求；
- 有界通知队列按监控项分桶：桶满只丢弃本桶最旧（对应 `discardOldest=true` 语义），不挤占其他桶；单次 Publish 通知数超上限时整批拒绝，不静默丢弃跨项事件；
- Publish 超时处置策略：`Requeue` 把待重发请求连同原始 body、归属标签按顺序移入有界重排队列，重连后由宿主按序回放；`FailBack` 丢弃并向调用方返回明确失败。注册表拒绝负、重复与未知请求句柄；重排队列超上限时该超额周期移出 outstanding、计为一次 `FailBack` 并返回容量错误，已入队条目归属与顺序不变。核心只保序、保 body、保归属标签，新句柄分配、请求头重建、重编码与 deadline 重新 arm 归宿主处理；`live_requeue` 示例把这段宿主侧重放闭环接到真实重连路径上：从队列取出条目后分配新 RequestHandle、重建请求头、用旧 body 重编码、重新武装 deadline，响应经 `entry_tag` 按新句柄归属命中；
- Session 生命周期记录 CreateSession、ActivateSession 与 CloseSession 的预期 `RequestHandle`，收到错配或迟到响应时进入 Failed 并返回明确错误；旧版 `begin_create()` 保持兼容，需严格关联时使用 `begin_create_with_handle(handle)`；
- socket 边界用例：本地桩服务端复现握手期关闭与半帧截断，非路由地址复现连接 deadline 超时；另有不依赖桩的 socket 级单测，在真实 loopback 上覆盖接收超时、对端关闭与半帧截断；
- Native 套接字设置 10 秒收发超时，超时与对端关闭单独映射为错误；分帧器区分对端中途关闭与正常关闭，并拒绝低于最小帧长和未知消息类型的头部；
- 不依赖 socket 的 `HEL -> ACK -> OPN -> ChannelOpen` 状态机；
- 不依赖传输层的 `Create -> Activate -> Active -> Close` Session 生命周期状态机；
- 非法报文拒绝；
- Native 273 项、JavaScript/Wasm/Wasm-GC 各 269 项测试（2026-12-31 本机实测）；
- Ubuntu、Windows CI，覆盖格式、零警告检查、构建和测试；`live-interop` job 串行跑读写、重连、重放、订阅生命周期、坏码、KeepAlive 存活、出站多块拆分、入站多块重组、通知队列溢出/重排队列溢出 FailBack、队列溢出 InfoBits 与 FailBack 恢复（step `Queue overflow InfoBits and FailBack recovery`）、分桶队列/FailBack、纯静默 Publish、DataChangeFilter 绝对与百分比死区、§6.7 重连恢复（step `Re-establishing connections §6.7 (ActivateSession re-assign, TransferSubscriptions, Republish loop)`，0.11.0/0.11.1 Phase 4 共 27 条逐行 grep）、TranslateBrowsePathsToNodeIds（step `TranslateBrowsePathsToNodeIds against asyncua`）等链路，并对 `live_read_builtin_types` 的 25 行 BuiltInType 逐行断言；`XmlElement`（16）一族的真实链路由 `examples/live_read_xml_element` 在 node-opcua oracle 上补齐；另有「Negative-path UA-TCP stub scenarios」step 跑可编程桩的四个负向场景并逐行 grep（入站序号乱序/重放、通知序号陈旧/跳跃、`A` 中止块、`Bad_SequenceNumberInvalid` 丢弃分支）；open62541 作业的 cross-check step 另逐行 grep 7 条 `[crosscheck-sub]` 订阅/批量 Read 断言（`docs/evidence/2026-12-18-open62541-subscription/`）。

### 已知边界（调用方违约的前置条件）

编码器对越界 UInt32 字段、非法 ByteString/字符串长度这类调用方入参直接 `abort`，
这属于调用方违反前置条件时的已知行为，不是本库已处理并返回错误的运行时错误路径；
库不会对越界数值做静默截断。合法范围内的报文截断、错误 TypeId、非法数组长度与
资源上限由解码器显式拒绝。

当前版本定位是 OPC UA 客户端协议基础，并不宣称已经完整支持 OPC UA。

### 通道 outstanding 标志观察（`one service request is already outstanding`）

本客户端同一时刻只允许一个在途 service 请求。`send_service` 发出 MSG 请求时会把
通道上的 `outstanding_request_id` 置为本次请求的 RequestId；只有在响应按
RequestId 配对成功、经 `accept_service_response` 消费后，该标志才会被清回
`None`。

- **触发条件**：一次请求在写帧或读帧阶段失败（TCP 断开、对端关闭、接收超时），
  响应没有回来，卡住的 `Some(RequestId)` 不会被自动清掉；此时若在**同一个
  `ClientHandshake` 实例**上再次调用 `send_service`，会直接返回
  `clientcore: one service request is already outstanding`，而不是再等一次
  网络超时。`open_channel`（OPN）置的是同一类在途标志，OPN 失败后未重置也会受
  同样约束。
- **当前是否算缺陷 / 覆盖范围**：在重连并重建通道的路径上，这个标志已被覆盖——
  `live_reconnect`、`live_liveness`、`live_requeue` 在重新 connect 之后、重建
  SecureChannel 之前都会调用 `channel.reset()`，`reset()` 把 phase、sequence、
  outstanding、acknowledge、token、error 一并重置，卡住的在途标志随之清掉。
  仍未覆盖的是**非重连路径**：失败后不重置、直接复用同一通道实例继续发请求，
  标志依然卡住，本库不会自动清；调用方需要在失败后先 `channel.reset()` 重建通道，
  或者关闭后新建一个通道实例。
- **中间态的一次报错**：重连分支里，若在 `reset()` 之前又用旧通道发过一次探测，
  那次探测可能先撞上一次 outstanding 错误；该错误由重连规划器记录为一次失败并
  继续退避重试，`reset()` 在随后真正重建通道的那次尝试里清标志，不阻断最终恢复。
- **用户可见影响**：失败后的下一个请求立即以
  `clientcore: one service request is already outstanding` 失败；现象上是
  “刚失败又立刻报在途请求冲突”，根因是旧通道实例的在途标志没有清理，而不是服务端
  拒绝了新请求。

## 边界与后续

项目的**最终协议范围**固化在 [CONFORMANCE.md](CONFORMANCE.md) 第 3 节：服务集合是封闭列表，
安全配置终态即 `SecurityPolicy None` + `MessageSecurityMode None` + 匿名。后续版本只在该范围内
加深，不新增服务或安全策略。范围内的后续里程碑（第 8 节：入站乱序/重放、通知序号陈旧/跳跃、
分桶队列常驻接收循环与 `A` 中止块已由 2026-12-15 的 UA-TCP 桩与常驻接收循环补齐）见第 8 节；Read 元数据与 Publish 序列号
发送已于 0.5.0 落地，Renew、六个服务的诊断数组、分桶队列与 FailBack 已于 0.6.0 落地并有真实链路证据；
事件监控与状态变更通知（EventFilter 编码、Event/StatusChange 真实链路）已于 0.7.0 发布；
BuiltInType 标量全族逐族比对已于 0.7.3 发布，BuiltInType 23/24/25、异构 `Variant[]` 与递归嵌套 Variant
（0.7.4 发布时上限 8 层，0.10.3 起按 Part 6 §5.1.9 提高到 100 层）已于 0.7.4 发布并在真实服务器上逐条比对。
通知队列溢出与有界重排队列溢出转 FailBack 已于 2026-12-18 在受控 asyncua 1.1.8 真实栈上补齐真实链路（`docs/evidence/2026-12-18-queue-overflow/`），0.10.12 又补齐队列溢出 InfoBits（queueSize=2 置 bit 7、queueSize=1 按 §7.38 保持 0）、丢弃计数与 FailBack 后恢复（`docs/evidence/2026-12-19-queue-overflow/`；`queueSize=1` 下 Overflow 位置位不可构造、未写成已覆盖）；0.10.13 又补齐 `discardOldest=false` 真实链路（`docs/evidence/2026-12-19-discard-oldest/`）与 Republish 的 `Bad_MessageNotAvailable` / `Bad_SubscriptionIdInvalid` 区分（`docs/evidence/2026-12-19-republish-errors/`，§4.5 Republish 行升为 Supported）；0.11.0 把 `Republish` 与 `TransferSubscriptions` 写入 §3 终态服务集合，并新增 §6.7 重连恢复（ActivateSession 会话重绑、TransferSubscriptions 迁移、Republish 循环、Publish 续传）真实链路证据（`docs/evidence/2026-12-30-recover-67/`，§4.4/§4.5/§4.6 对应行升为 Supported）；0.11.1 又补齐 §6.7/§5.14.7 回退与边界分支（同会话自迁 `Bad_NothingToDo` 0x800f0000、不可迁移订阅 `Bad_SubscriptionIdInvalid` 0x80280000 后 CreateSubscription → CreateMonitoredItems → Publish 新值、`sendInitialValues=true` 重复末值/保留排队值两分支，证据 `docs/evidence/2026-12-31-recover-67-branches/`）；CONFORMANCE §8 当前未结一项为 `A` 中止块真实对端触发。open62541 订阅链路与多节点批量 Read 已于 2026-12-18 在真实 open62541 v1.3.19 上补齐（`docs/evidence/2026-12-18-open62541-subscription/`）；0.12.0 把封闭服务集合从 15 项扩为 16 项，新增 TranslateBrowsePathsToNodeIds（TypeId 554/557）真实链路证据（`docs/evidence/2026-12-31-translate-browse-paths/`，仅 asyncua 一栈，`Bad_NodeIdUnknown`/`Bad_BrowseNameInvalid` 与远端目标仅白盒）。
open62541 第三套实现交叉验证**已完成**：
在公开 CI 从源码构建 `v1.3.19` 并跑通同一组断言，2026-12-17 起本机也用 VS 2022 BuildTools 的 `cl.exe` + 便携 CMake 3.31.6 从同 tag 源码构建并运行（`docs/evidence/2026-12-17-browse-next-stale-cp/`）；2026-12-18 起同一 oracle 扩展 `Demo.Pressure`/`Demo.Humidity` 并在该真实服务器上验证订阅闭环与多节点批量 Read（`docs/evidence/2026-12-18-open62541-subscription/`），详见 `scripts/open62541/README.md`；
`docker/` 那条路径用自带示例服务器、节点集与断言不匹配，仍属未执行的备用材料。
永久非目标（完整 SDK、PubSub、Companion Spec、CTT 认证、**签名/加密通道与证书链校验、用户名口令与
X.509 令牌**、端点发现 GetEndpoints/FindServers 等）见第 9 节——这些
不是「以后会做」，本项目永久不做，申报材料同口径；本项目未参加
OPC Foundation 官方认证测试，不声称通过 CTT。后续条目细化（现状、验收标准、证据来源、状态）见
[docs/ROADMAP.md](docs/ROADMAP.md)。
当前版本只跑 `SecurityPolicy None` + 匿名身份，该配置仅限本地与受控开发测试网络，不是生产安全方案。

## 包结构

- `uatcp/`：传输头、握手消息、增量分帧和消息分块；
- `securechannel/`：通道内序列号与请求关联状态；
- `uabinary/`：NodeId、Variant、DataValue、DiagnosticInfo 编解码层——NodeId 四种编码形式、BuiltInType 23/24/25 与递归嵌套 Variant 全部本地实现，BuiltInType 0–22 标量与同质数组的编解码委托 MoonUA；
- `services/`：通道、会话、Browse/BrowseNext、TranslateBrowsePathsToNodeIds、Read/Write 与订阅服务模型；
- `clientcore/`：不依赖 socket 的确定性通道握手与 Session 生命周期编排；
- `examples/handshake/`：脚本化的端到端握手时间线。
- `transport/`：Windows/Linux Native TCP 与 UA-TCP 完整帧收发；
- `examples/live_handshake/`：真实服务器 HEL/ACK/OPN 诊断；
- `examples/live_read/`：真实服务器会话激活、节点读取与主动关闭验收；
- `examples/live_reconnect/`：受控服务器掉线后带退避重连与会话重建；
- `examples/live_subscription/`：订阅、监控项、DataChange 通知与删除订阅闭环；
- `examples/live_subscription_lifecycle/`：订阅创建、监控项、DataChange 与删除生命周期编排；
- `examples/live_liveness/`：KeepAlive 空闲超时触发退避重连、重建订阅与监控项并确认恢复；
- `examples/live_recover_67/`：OPC 10000-4 §6.7 断线恢复（新 SecureChannel 上 ActivateSession 重绑原会话 → Republish 循环 → Publish 续传；会话过期后新建会话 → TransferSubscriptions 迁移订阅 → Republish 循环 → Publish 续传），0.11.1 Phase 4 补同会话自迁 `Bad_NothingToDo`、不可迁移订阅回退新建订阅与 Publish 新值、`sendInitialValues=true` 无排队值重复/有排队值保留队列两分支，配合 `scripts/run_recover_67_harness.py` 与夹具 `OPCUA_RECOVERY_FIXTURE=1`（开关 `OPCUA_RECOVERY_SEND_INITIAL_VALUES=1`、`OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0`）；
- `examples/live_republish/`：Publish 后按序号 Republish 重取、`Bad_MessageNotAvailable` 与 `Bad_SubscriptionIdInvalid` 错误码区分（夹具 `OPCUA_REPUBLISH_ERRORS=1`）；
- `examples/live_silent_publish/`：纯静默 Publish 的 Publish deadline、KeepAlive 空闲窗口、重试耗尽与取消终态（受控 asyncua 夹具 `OPCUA_SILENT_PUBLISH=1`）；
- `examples/live_deadband/`：DataChangeFilter 绝对死区 2.0 与百分比死区 10.0（`Analog.PercentTemperature`，EURange 0.0..100.0）的抑制与恢复时序（受控 asyncua 夹具 `OPCUA_DEADBAND_TRACE=1`、`OPCUA_PERCENT_DEADBAND=1`）；
- `examples/live_queue_overflow/`：通知队列溢出（queueSize=1 保留最新值、Overflow 位 0、序号 delta=+1）、有界重排队列溢出转 FailBack（Requeue 容量 1、已入队条目归属/顺序不变），0.10.12 Phase 3（queueSize=2 的 InfoBits bit 7 置位、丢弃计数 3/2、真实超时进入 FailBack、服务端消费一次后再写 41.5 恢复），以及 0.10.13 Phase 4（同一次 4 写连发对比 `discardOldest=true` 保留 50.3/50.4 与 `discardOldest=false` 保留 50.1 并替换队尾为带 bit 7 的 50.4，再写 51.5 三个监控项恢复）；
- `examples/live_browse_next/`：open62541 最小 oracle 21 引用 `Paging` 对象的 BrowseNext 多页续接（maxReferencesPerNode=5，5 页）与分页/全量集合比对；在同一真实服务器上跑过期/非法游标 4 个安全失败场景（已释放游标、篡改游标、空/超上限数组、会话游标池耗尽）；
- `examples/live_translate_browse_paths/`：受控 asyncua 1.1.8 真实栈上的 OPC 10000-4 §5.8.4 TranslateBrowsePathsToNodeIds（TypeId 554/557）：一条请求三条 BrowsePath 验证相对路径解析、`Bad_NoMatch` 与 `Bad_NodeIdInvalid`，配合 `scripts/run_translate_harness.py`（`PagedViewService` 委托 stock `ViewService`）；
- `examples/live_requeue/`：超时请求入重排队列，断线重连后分配新句柄、重编码、重新武装 deadline 并按标签归属回放；
- `examples/live_socket_edge/`：连接 deadline、握手期关闭、半帧截断的 socket 边界探针；
- `examples/live_crosscheck/`：对 node-opcua 与 open62541 两套独立实现服务器的 Browse/Read/Write/回读/关闭闭环；0.10.9 起增加同一 `ReadRequest` 批量读 3 个节点与订阅闭环（CreateSubscription → CreateMonitoredItems → 写值触发 DataChange → DeleteMonitoredItems → DeleteSubscriptions）；
- `examples/live_read_builtin_types/`：一次 Read 读回 25 个 BuiltInType 节点（含 `Null`）并逐行比对发布值；
- `examples/live_read_xml_element/`：在 node-opcua oracle 上读 `XmlElement`（16）族，比对 XML 文本；
- `examples/live_badcode/`：真实链路三类坏 StatusCode（未知节点、只读节点、未知订阅 id）拒绝路径；
- `scripts/node-opcua/`：node-opcua 本地 oracle 服务器脚本与复现 `package.json`（`node_modules/` 不入库）。
- `scripts/open62541/`：open62541 第三实现交叉验证。`demo_server.c` 是自写最小 oracle（节点集与 node-opcua oracle 对齐，含 `Demo.Temperature/Pressure/Humidity` 与 `Paging`）；`build_and_run.sh` 从源码 amalgamation 构建 `v1.3.19`（端点 4842），CI 与本机同一条路径，已在公开 CI 实跑通过；0.10.9 起同一 CI cross-check step 逐行 grep `[crosscheck-sub]` 订阅/批量 Read 断言。`docker/` 是走自带示例服务器的备用路径，节点集不匹配，未执行。详见 `scripts/open62541/README.md`。

## 永久非目标

完整清单见 [CONFORMANCE.md](CONFORMANCE.md) 第 9 节，要点：

- 不实现全部 OPC UA 服务，只覆盖第 3 节列出的服务集合；
- 不替代完整的 OPC UA 服务器 SDK；
- 不把 `SecurityPolicy None` 描述为可用于生产环境的安全部署；
- 不在没有互操作理由的情况下重复实现现有二进制编解码能力。

## 生态复用与来源说明

本项目依赖 `oilleelssq-wq/moonua@0.3.0`（Apache-2.0）复用 OPC UA Binary Encoding 基础能力。本地 `uabinary` 包把 MoonUA 的完整数据模型适配为当前客户端所需的较小接口，并对已经记录的 TwoByte NodeId 兼容差异进行标准化处理；BuiltInType 23/24/25、异构 `Variant[]`、递归嵌套 Variant 与 DataValue 容器不在 MoonUA 能力内，由本项目本地编解码。UA-TCP、SecureChannel、服务消息和客户端编排仍为本项目的原创实现。

### 自研与复用的边界（评审口径）

按本机源码行数计（`_build` 与 `.mooncakes` 不计）：UA-TCP 分帧 878 行、SecureChannel 438 行、服务消息 3961 行、客户端编排 2477 行、native 传输 248 行，合计 8002 行；`uabinary` 编解码层 1701 行（`variant.mbt` 1092、`diagnostic_info.mbt` 316、`node_id.mbt` 293），约占 17.5%。

复用的只有一件事：BuiltInType 0–22 标量与同质数组、StatusCode 的二进制编解码（`uabinary/variant.mbt` 调 `@moonua.UaWriter` / `UaReader`，本地只做本项目的值类型 ↔ MoonUA 值类型的转换与边界检查）。BuiltInType 23/24/25 作为 Variant 值、`element_type=24` 的异构数组、递归嵌套 Variant（深度上限 100 层）与 DataValue 容器由本地编解码——`moonua@0.3.0` 的 `VariantValue` 没有 Variant 分支、`VariantArray::from_values` 拒绝嵌套数组，这几类无法委托。其余全部在本地：NodeId 的四种编码形式（`uabinary/node_id.mbt`，为对齐 Part 6 字节长度要求自行实现，不复用上游）、UA-TCP 帧头与分块重组、SecureChannel 序号与消息安全头、全部服务请求/响应结构，以及 Browse/Read/Write/Subscription 的会话与连接状态机。

这样切分的理由是可核验的：编解码是可替换的纯函数层，复用不会带走协议行为；分帧、序号、服务编排才是客户端协议职责的本体。评审可直接按上表的行数比例、源码位置和 `uabinary/node_id.mbt` 的本地实现判断本项目不是 MoonUA 的简单包装。

依赖边界、协议规范、行为参考及许可证说明详见 [PROVENANCE.md](PROVENANCE.md)。

## 开发与测试

```bash
moon check --target native --deny-warn
moon check --target js --deny-warn
moon check --target wasm --deny-warn
moon check --target wasm-gc --deny-warn
moon test --target native
moon test --target js
moon test --target wasm
moon test --target wasm-gc
```

Native 当前为 264/264；JavaScript、Wasm、Wasm-GC 各为 260/260（本机 2026-12-19 实测，失败 0）。GitHub
Actions 在 Ubuntu 与 Windows 执行格式、零警告检查、构建和测试；`live-interop`
job 在 Ubuntu 串行启动受控 OPC UA 服务器，验证浏览、读取、回写、关闭、重连、
重放、订阅生命周期、坏码拒绝、KeepAlive 存活、纯静默 Publish 耗尽/取消、通知队列溢出与重排队列溢出转 FailBack、队列溢出 InfoBits 与 FailBack 恢复，以及请求/响应双向多块分块等链路。
**该 job 已在 GitHub runner 实跑通过**：2026-12-15 取证 run `#85 @ a9de4ac` 五个作业全 success，0.8.0 发布提交的 run `#86 @ a2d88a7` 同样五作业全 success（含 `live OPC UA …` 与 `release metadata`，详见 `docs/ACCEPTANCE.md`）；
更早的本机等价复跑记录保留在 `docs/evidence/2026-12-08-live-interop-local/` 作对照。

socket 边界用例由本地桩服务端编排：

```bash
python scripts/run_socket_edge_harness.py
```

该 harness 复现握手期对端关闭、半帧截断与非路由地址连接超时；桩只演示
传输层关闭/截断路径，真实服务器的 TLS/安全策略失败模式不在其中。

掉线重建、KeepAlive 监督与超时重放回归由自管服务器的 Python harness 编排：

```bash
python scripts/run_reconnect_harness.py
python scripts/run_liveness_harness.py
python scripts/run_silent_publish_harness.py
python scripts/run_deadband_harness.py
python scripts/run_queue_overflow_harness.py
python scripts/run_requeue_harness.py
python scripts/run_read_write_badcode_harness.py
```

`run_liveness_harness.py` 先建立基线 DataChange，终止受控服务器使空闲窗口
到期触发重连，再恢复实例，断言客户端重建订阅与监控项并收到恢复后的通知。
`run_requeue_harness.py` 先完成基线读取，终止受控服务器使在途探测在断开的链路上
失败并入重排队列，再恢复实例，断言客户端重连重建后取出条目、分配新句柄、重新
武装 deadline、按归属标签命中并取回原本超时的读取结果。
`run_read_write_badcode_harness.py` 先读不存在节点断言 BadNodeIdUnknown 且会话可
复用，再写只读变量断言 BadUserAccessDenied 且结果保序，最后删除未知订阅 id 断言
BadSubscriptionIdInvalid 且坏码保留在结果数组；harness 只校验坏码严重位
`0x80000000` 置位，不硬编码精确码值。

`run_liveness_harness.py` 终止受控服务器时 TCP 链路断开；
“连接保持打开但服务器静默不响应 Publish”的纯静默场景由
`examples/live_silent_publish` + `scripts/run_silent_publish_harness.py` 在受控 asyncua 夹具 `OPCUA_SILENT_PUBLISH=1` 上覆盖：Publish deadline 到期、KeepAlive 空闲窗口、退避重试、重试预算耗尽与取消终态全部在真实时钟与真实 socket 上断言（`docs/evidence/2026-12-15-silent-publish-liveness/`）；`SubscriptionLiveness` / `PendingPublishRegistry` / `NotificationTracker` 的受控时钟单测继续覆盖边界与非法输入。

`run_deadband_harness.py` 以 `OPCUA_DEADBAND_TRACE=1` 与 `OPCUA_PERCENT_DEADBAND=1` 启动受控 asyncua 1.1.8（真实栈；绝对死区加判定日志，百分比死区由夹具按 OPC 10000-8 §7.2 实现判定并读节点 EURange Property；它不是 UA-TCP 桩），运行 `examples/live_deadband` 验证 DataChangeFilter：绝对死区 2.0 下死区内写入 25.0/25.8/26.5 被抑制、死区外写入 28.0/24.0 恢复投递（`docs/evidence/2026-12-16-deadband-filter/`）；百分比死区 10.0 下 `Analog.PercentTemperature`（EURange 0.0..100.0，阈值 10.0）的 55.0/59.0/66.0/52.0 与边界 60.0/51.0 被抑制、61.0/48.0/95.0 恢复投递，服务端日志与客户端 Publish 流逐条一致（`docs/evidence/2026-12-17-datachange-deadband/`）。

`run_queue_overflow_harness.py` 启动受控 asyncua 1.1.8 真实栈（不是 UA-TCP 桩；Phase 1/2 不启用夹具、仍为未修改行为，Phase 3 启用 `OPCUA_QUEUE_OVERFLOW=1` 受控夹具），运行 `examples/live_queue_overflow`：受控边界见证据 README（asyncua 只 `pop(0)`、不置 Overflow 位，队列大小 1 时按 §5.13.1.5 只保留最新值）；Phase 1 验证 queueSize=1 在 800 ms 发布间隔内连写 4 次只收到 30.4、Status Good 且 Overflow 位 0、序号 delta=+1、tracker Accepted；Phase 2 在 Requeue 容量 1 下以两次 150 ms 真实 socket 超时验证第二次溢出转 FailBack（`clientcore: requeue queue full`）、已入队条目归属/顺序保留且迟到 keep-alive 消费后通道可用（`docs/evidence/2026-12-18-queue-overflow/`）；0.10.12 Phase 3 以 `OPCUA_QUEUE_OVERFLOW=1` 启动同一受控 asyncua 1.1.8 栈（夹具只在真实 enqueue 路径计数丢弃并按 §5.13.1.5 / §7.21 Table 140 / §7.38 给 queueSize>1 的新 DataValue 置 InfoBits bit 7，queueSize=1 保持 0；不是 UA-TCP 桩），对 `queueSize=1`（handle=1）与 `queueSize=2`、`discardOldest=true`（handle=2）连写 4 次，断言 `value=40.4 overflow_bit=0 dropped=3` 与 `value=40.3/40.4 overflow_bit=1 dropped=2`、150 ms 真实读超时进入 `FailBack`、消费迟到 PublishResponse 后写 41.5 恢复（`overflow_bit=0`），并核对服务端日志确有 `queue-overflow fixture:` 与 `overflow_bit=1`（`docs/evidence/2026-12-19-queue-overflow/`；`queueSize=1` 下 Overflow 位置位不可构造、未写成已覆盖）；0.10.13 Phase 4 在同一夹具上对比 `discardOldest=true`（保留 50.3/50.4）与 `discardOldest=false`（保留最旧 50.1、队尾替换为带 bit 7 的 50.4），服务端日志 `discard_oldest=False dropped=1/2 overflow_bit=1 value=50.3/50.4`，再写 51.5 三个监控项恢复（`docs/evidence/2026-12-19-discard-oldest/`）。

运行不依赖 socket 的握手示例：

```bash
moon run examples/handshake --target native
```

该示例以脚本模拟服务端，适合协议回归；真实网络互操作请运行前文的
`examples/live_read`，它会建立匿名 Session、读取固定 Double 节点并主动关闭会话。

验收与材料自查见 [docs/ACCEPTANCE.md](docs/ACCEPTANCE.md)，发布与验收复现清单见 [DELIVERY.md](DELIVERY.md)，版本变更见 [CHANGELOG.md](CHANGELOG.md)。

## 为什么这些 `.mbti` 文件进仓

仓库保留 6 个 `pkg.generated.mbti` 生成接口文件：`clientcore/pkg.generated.mbti`、`securechannel/pkg.generated.mbti`、`services/pkg.generated.mbti`、`uabinary/pkg.generated.mbti`、`uatcp/pkg.generated.mbti`、`examples/handshake/pkg.generated.mbti`。它们由 `moon check` / `moon info` 生成（文件头 `// Generated using moon info, DON'T EDIT IT` 本身不带 moonc 版本串；本轮生成工具链为 `moon 0.1.20261126 (ccd306a 2026-11-26)`），作为跨包 API 契约固定下来，评审与调用方可直接看出改动是否改变公开签名；如果删掉不入库，每次 `moon check` 都会重新生成，评审 diff 会被生成文件噪音淹没，也容易漏看意外的公开 API 变更。修改公开 API 时请改源文件后让 `moon check` 重新生成，不要手工编辑这些文件。

## 许可证

MIT
