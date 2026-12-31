# CONFORMANCE.md — 标准基线与符合性终点

本文件固化 `moon-opcua-client` 当前版本（`0.12.0`）的目标规范、符合性终点、能力矩阵与永久非目标：
该版本已包含 OPC UA BuiltInType 0–25 全部 26 个标量族（逐族具备真实链路证据）、同质一维数组（含显式类型空数组）、以 Variant 为元素类型的异构数组与递归嵌套
Variant、多维矩阵，Read 响应元数据，
三类 NotificationData（DataChange / Event / StatusChange）的解码与真实链路证据，以及 Publish 序列号确认
（含确认区间的实测）。
`0.12.0` 把封闭服务集合从 15 项扩为 16 项，新增 OPC 10000-4 §5.8.4 `TranslateBrowsePathsToNodeIds`（TypeId 554/557）：`services/translate_browse_paths.mbt` 新增 `RelativePathElement`、`RelativePath`、`BrowsePath`、`BrowsePathTarget`、`BrowsePathResult`、`TranslateBrowsePathsToNodeIdsRequest`（`new` 按 §5.8.4/§7.30 校验至少 1 条 browse path、relativePath 元素非空、每个 targetName 非 null 且命名空间索引在 UInt16、100000 上限；null `referenceTypeId` 合法表示包含全部 References）与 `TranslateBrowsePathsToNodeIdsResponse`，`encode/decode_translate_browse_paths_to_node_ids_request`（TypeId 554）、`decode_translate_browse_paths_to_node_ids_response`（TypeId 557，逐结果 StatusCode/Targets 原样保留、诊断数组解码）与响应夹具编码器，错误文本沿用既有精确风格；`services/translate_browse_paths_wbtest.mbt` 新增 6 项白盒（请求 TypeId 554 编码/往返、空 BrowsePaths/空 elements/null targetName/越界命名空间拒绝、截断/空数组/畸形 Boolean 精确错误文本、响应往返与 `Bad_NodeIdUnknown` 0x80340000/`Bad_NoMatch` 0x806F0000/`Bad_BrowseNameInvalid` 0x80600000 保真及远端 ExpandedNodeId/DiagnosticInfo 往返、响应截断/超限错误文本、Browse/BrowseNext TypeId 不回归），四后端测试数 native 273、js/wasm/wasm-gc 各 269。受控 asyncua 1.1.8 真实栈（`scripts/run_test_server.py`，不是 UA-TCP 桩；`PagedViewService` 补委托 stock `ViewService.translate_browsepaths_to_nodeids`，`OPCUA_TRANSLATE_TRACE=1` 仅记录服务端解析日志）上新增 `examples/live_translate_browse_paths` + `scripts/run_translate_harness.py`：一条 TypeId 554 请求三条 BrowsePath——`Objects --Organizes--> Demo --HasComponent--> Temperature` 解析为 `ns=2;s=Demo.Temperature`（remainingPathIndex=0xFFFFFFFF）、`NoSuchNode` 返回逐结果 `Bad_NoMatch`（0x806F0000）、未知起始节点 `Missing.Start` 返回逐结果 `Bad_NodeIdInvalid`（0x80330000，asyncua 1.1.8 实际返回码）。CI `live-interop` 新增 `TranslateBrowsePathsToNodeIds against asyncua` step 逐行 grep；证据 `docs/evidence/2026-12-31-translate-browse-paths/`。边界：仅 asyncua 1.1.8 一栈验证该服务；`Bad_NodeIdUnknown`/`Bad_BrowseNameInvalid` 逐结果保真、远端目标与 `Uncertain_ReferenceOutOfServer` 仅白盒夹具覆盖，未在真实对端构造；空 browsePaths/空 elements/缺失 targetName 由客户端本地精确拒绝；未验证 node-opcua/open62541 的该服务。

`0.11.3` 仅做文档修正（修正 `docs/ACCEPTANCE.md` 残留的 `0.11.1` 字样与 `CHANGELOG.md` 空行并同步版本锚点；不改库源码、公开 API、示例、脚本、夹具、测试、证据或任何断言）。
`0.11.2` 仅做文档口径修正（不改库源码、公开 API、示例、脚本、夹具、测试、证据或任何断言）：删除 §4.5 `TransferSubscriptions` 行边界列中残留的 `0.11.0` 旧句（「`sendInitialValues=true` 只记录不重发当前值」「同会话自迁的 `Bad_NothingToDo` 夹具已实现但示例未断言」），与该行及 §4.6 已记录的 `0.11.1` Phase 4 已构造并断言口径统一（`Bad_NothingToDo` 已断言、`Bad_SubscriptionIdInvalid` 后回退新建订阅已断言、`sendInitialValues=true` 无排队值重复末值/有排队值发下一值已断言；仅 `sendInitialValues=false` 未单独构造）；同步版本常量 0.11.2（`moon.mod`、README/README_EN/DELIVERY、`docs/ACCEPTANCE.md`、`docs/ROADMAP.md`、`scripts/verify_acceptance.ps1`）与 `docs/ACCEPTANCE.md` 中的申报书引用说明。

`0.11.1` 在 0.11.0 的 §6.7 恢复链路上补齐 §5.14.7 / §6.7 的回退与边界分支（不改协议实现、不改既有 Phase 1–3 断言）：`scripts/run_test_server.py` 的 `OPCUA_RECOVERY_FIXTURE=1` 新增 `OPCUA_RECOVERY_SEND_INITIAL_VALUES=1` 与 `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0` 两个受控开关（真实 asyncua 1.1.8 栈与真实 `InternalSubscription`/`MonitoredItemData` 状态，不是 UA-TCP 桩）：前者在 `sendInitialValues=true` 的成功迁移上按 §5.14.7 Table 94 对 Reporting 数据监控项实现「无排队值则下一次 Publish 重复最后已发值；有排队值则保留队列并发送队列下一值」，后者让一个真实存在但属另一会话的订阅在迁移时返回逐结果 `Bad_SubscriptionIdInvalid`（0x80280000）（模拟「存在但无法迁移」的服务端拒绝，不声称 stock asyncua 原生行为）。`examples/live_recover_67` 新增 Phase 4：同会话自迁 `TransferSubscriptions` 返回 `Bad_NothingToDo`（0x800F0000，§5.14.7 Table 96「already owned by the Session used to call TransferSubscription」）；上述不可迁移订阅返回 `Bad_SubscriptionIdInvalid` 后按 §6.7「If TransferSubscriptions fails, the Client needs to create a new Subscription」执行 CreateSubscription → CreateMonitoredItems → 写入 83.5 → Publish 收到新值（`PHASE4_FALLBACK_PUBLISH subscription=81 sequence=2 value=83.5`）；`sendInitialValues=true` 无排队值时重复 84.5（seq 3）、有排队值时发送 85.5（seq 4）；服务端日志记录拒绝、回退创建与 `PublishResult` 值。`scripts/run_recover_67_harness.py` 与 CI step 追加 Phase 4 断言（CI 逐行 grep 27 条）。库源码、公开 API 与四后端测试数不变（native 267、js/wasm/wasm-gc 各 263）；证据 `docs/evidence/2026-12-31-recover-67-branches/`。边界：stock asyncua 无 TransferSubscriptions，上述状态码/重发由夹具补齐；不可迁移订阅以 `PublishingInterval=777.0` 夹具约定标记；`sendInitialValues=false` 未单独构造；仅 asyncua 1.1.8 一栈。

`0.11.0` 响应 12 月黑客松报名初审第五次驳回（终态永久排除了订阅断线恢复标准行为、封闭服务集合缺 Republish 与 TransferSubscriptions、恢复示例只是重建会话订阅），补齐 OPC 10000-4 §6.7 Re-establishing connections 与 TransferSubscriptions（TypeId 841/844）并纳入 §3 终态服务集合：`services/subscription.mbt` 新增 `TransferResult`、`TransferSubscriptionsRequest`（`new` 校验至少一个订阅 id 且非负）/`TransferSubscriptionsResponse` 与 TypeId 841 编码、TypeId 844 解码、响应夹具编码器；`clientcore/session.mbt` 新增 `ClientSession::begin_reactivation`（`Active` 相位保留原会话令牌转入 `ActivatePending`，供新 SecureChannel 上以旧令牌调 ActivateSession）；新增 3 项白盒测试，四后端测试数 native 267、js/wasm/wasm-gc 各 263。受控夹具 `OPCUA_RECOVERY_FIXTURE=1`（真实 asyncua 1.1.8 栈与真实 `InternalSession`/`InternalSubscription`/`_not_acknowledged_results`，不是 UA-TCP 桩）补齐 stock asyncua 缺少的三项标准行为：断链不删会话与订阅、新连接 ActivateSession 重绑会话与订阅回调、TransferSubscriptions 迁移真实订阅并回报 availableSequenceNumbers（过期会话交原生路径回 `ServiceFault Bad_SessionIdInvalid` 0x80250000）。`examples/live_recover_67` + `scripts/run_recover_67_harness.py`（CI step `Re-establishing connections §6.7 (ActivateSession re-assign, TransferSubscriptions, Republish loop)` 逐行 grep 16 条）在真实 UA-TCP 上走完两段：断链（未读 Publish 留下待重传序号）→ 新连接 ActivateSession 返回 Good（未重建会话/订阅）→ Republish 循环从下一期望序号 2 取回 79.5 → `Bad_MessageNotAvailable`（0x807b0000）→ Publish 续传 80.5；再次断链等待 2600 ms 超过过期窗（`OPCUA_RECOVERY_SESSION_TIMEOUT_MS=2000`）→ ActivateSession 返回 `ServiceFault Bad_SessionIdInvalid`（0x80250000）→ 新建会话 → TransferSubscriptions 返回 `status=00000000 available=[1,3,4]`（未知 id `sub_id+9000` 返回 `Bad_SubscriptionIdInvalid` 0x80280000）→ Republish 循环取回 81.5 → Publish 续传 82.5 → 删除订阅、关闭会话；证据 `docs/evidence/2026-12-30-recover-67/`。边界：`sendInitialValues=true` 只记录不重发当前值；asyncua 未确认重传队列键集合含此前已投递的 1、3；`Bad_NothingToDo` 分支未在示例断言；未验证 node-opcua/open62541 的 TransferSubscriptions；`live_reconnect`/`live_liveness` 保留为重建会话的对照路径，不作 §6.7 证据。

`0.10.13` 完成五项维护核查：① BrowseNext 分页与② 入站序号严格序、④ 分块重组边界与通知序号断裂沿用既有真实/桩证据并补强白盒（新增“未以 F 结束的续块拒绝”与“传输 reset 丢弃半消息”）；③ Republish 在受控 asyncua 1.1.8 真实栈上通过夹具 `OPCUA_REPUBLISH_ERRORS=1`（不是 UA-TCP 桩）保留真实订阅/重传队列，在真实 TypeId 835 响应上按 OPC 10000-4 §5.14.6 区分 `Bad_MessageNotAvailable`（0x807B0000，已投递/未发送序号）与 `Bad_SubscriptionIdInvalid`（0x80280000，未知订阅 id），`examples/live_republish` 断言两者互不混淆；⑤ `examples/live_queue_overflow` Phase 4 在同一真实栈上对比两种丢弃策略：`discardOldest=true` 保留 50.3/50.4，`discardOldest=false` 保留最旧 50.1 并用带 bit 7 的 50.4 替换队尾，再写 51.5 三个监控项均恢复（`docs/evidence/2026-12-19-discard-oldest/`）；② 入站序号被拒计数新增 `SequenceState::rejected_inbound_count` 与 `ClientHandshake::rejected_inbound_count`，UA-TCP 桩真实帧断言计数为 2（`Sequence guard: rejected inbound count=2 PASS`；回绕仍为非零 UInt32 规则 0xFFFFFFFF→1，已有白盒/重组测试）；新增 4 项白盒测试，四后端测试数 native 264、js/wasm/wasm-gc 各 260；证据 `docs/evidence/2026-12-19-republish-errors/`、`docs/evidence/2026-12-19-discard-oldest/`。边界：stock asyncua 1.1.8 对 Republish 两个错误场景返回 Good+空消息（上游 TODO），错误码由受控夹具补齐；stock asyncua 忽略 `DiscardOldest`，`discardOldest=false` 的替换队尾由同一受控夹具按 §5.13.1.5 实现；`queueSize=1` 下 Overflow 位置位仍不可构造；BrowseNext（open62541 无 CP TTL）、入站序号与通知序号（三套参考实现不造乱序/陈旧序号，证据来自声明的桩）仍按 Partial 记录。

`0.10.12` 在受控 asyncua 1.1.8 真实栈上把通知队列溢出的 Overflow InfoBits（bit 7）、丢弃计数、FailBack 进入与恢复从白盒推进到真实链路（`examples/live_queue_overflow` Phase 3 + `scripts/run_queue_overflow_harness.py`，证据 `docs/evidence/2026-12-19-queue-overflow/`）。规范依据（OPC 10000-4 v1.05.07 原文核对）：§5.13.1.5「If a Notification is discarded for a DataValue and the size of the queue is larger than one, then the Overflow bit (flag) in the InfoBits portion of the DataValue statusCode is set...」；§7.21 Table 140 与 §7.25.2 Table 161 同义；§7.38 Table 177 InfoBits 规定 Overflow 为 bit 7 且「This bit shall only be set if the MonitoredItem queue size is greater than 1.」；§5.14.6.3 Table 93 `Bad_MessageNotAvailable` 仍属 Republish 返回码，与本条无关。受控夹具 `OPCUA_QUEUE_OVERFLOW=1` 只在真实 monitored-item enqueue 路径上计数丢弃（来自真实 `pop(0)`）并按规范给新的 DataValue 置 bit 7（`queueSize > 1` 才置位、`queueSize = 1` 保持 0；stock asyncua 1.1.8 自身不置位），不是 UA-TCP 桩。实测：同一订阅下 handle=1（queueSize=1）与 handle=2（queueSize=2、discardOldest=true）在一次 800 ms 发布间隔内各连写 4 次，服务端日志 `mid=112` 净丢弃 3 次全 `overflow_bit=0`、`mid=113` 丢弃 2 次全 `overflow_bit=1`；客户端收到 handle=1 的 1 条 40.4（bit 0、`dropped=3`）与 handle=2 的 2 条 40.3/40.4（bit 1、`dropped=2`）；随后 150 ms 真实 socket 读超时使 `PendingPublishRegistry`（FailBack 策略、容量 1）进入 `FailedBack`（`failed_back=1`、pending=0、requeue_pending=0、requeued=0）；消费迟到的 PublishResponse（服务端消费一次）后再写 41.5，两个监控项各收到 1 条 `value=41.5`、`overflow_bit=0`，随后 DeleteSubscriptions Good。白盒新增 1 项（`PublishResponse preserves DataValue Overflow InfoBits bit 7`），四后端测试数 native 260、js/wasm/wasm-gc 各 256。明确未覆盖：**queueSize=1 下 Overflow bit 置位不可构造**（§7.38 禁止且 stock asyncua 不置位），仅验证 bit 必须为 0；`discardOldest=false` 替换队尾仍未在真实栈实测；`FailBack` 是 Publish 超时策略而不是队列溢出的因果；未构造被动丢帧。

`0.10.9` 在真实 open62541 v1.3.19 服务器（固定 tag `v1.3.19`；本机 `C:\o62541work` 复用已构建 amalgamation 并重新编译 `scripts/open62541/demo_server.c`，oracle 新增 `Demo.Pressure` 101.3 与 `Demo.Humidity` 45.0 只读节点）上把订阅链路跑通并留下证据（`examples/live_crosscheck` + `docs/evidence/2026-12-18-open62541-subscription/`）：`CreateSubscription`（publishing interval 100 ms）→ `CreateMonitoredItems`（`Demo.Temperature`，SamplingInterval 50 ms、QueueSize 1）→ 写值 `26.25` 触发 `DataChange`（`Publish` 收到 client_handle=1、Double 26.25；服务端日志记录 `MonitoredItem 1` 创建/删除）→ `DeleteMonitoredItems`（新增 TypeId 781/784 编解码）→ `DeleteSubscriptions`，结果均 Good；同一客户端另以单个 `ReadRequest` 批量读取 `Demo.Temperature`/`Demo.Pressure`/`Demo.Humidity` 三个 NodeId，按请求顺序返回 25.75/101.3/45.0 且状态 Good；逐条打印 `[crosscheck-sub]` 断言行，CI open62541 作业对应 step 追加逐行 grep。库源码变更：`services/subscription.mbt` 新增 `DeleteMonitoredItemsRequest`/`DeleteMonitoredItemsResponse`、`new` 校验（至少一个 id、id 非负）、`encode_delete_monitored_items_request`（TypeId 781）/`decode_delete_monitored_items_response`（TypeId 784）与响应 fixture 编码器，`services/subscription_wbtest.mbt` 新增 2 项白盒测试，四后端测试数变为 native 257、js/wasm/wasm-gc 各 253；§3 服务集合加入 DeleteMonitoredItems，§4.5 订阅相关行补 open62541 第三实现证据并新增 DeleteMonitoredItems 行。A 中止块尝试：核对固定 open62541 v1.3.19 源码只有入站 `UA_CHUNKTYPE_ABORT` 解析（`src/ua_securechannel.c:784`），出站错误路径为 `UA_Connection_sendError`（`ERR+FINAL`，`src/ua_connection.c:42`）或 `sendServiceFault`（`MSG` 终块，`src/server/ua_server_binary.c:43-60`），无出站 A 块路径，无法由自然错误路径构造，未手工拼字节；§4.2 该行保持 Partial（`docs/evidence/2026-12-18-open62541-subscription/04-abort-probe.log`）。
`0.10.8` 在受控 asyncua 1.1.8 真实栈（`scripts/run_test_server.py` 未修改）上补齐通知队列溢出与有界重排队列溢出转 FailBack 的真实链路（`examples/live_queue_overflow` + `scripts/run_queue_overflow_harness.py`，证据 `docs/evidence/2026-12-18-queue-overflow/`）。规范依据（OPC 10000-4 v1.05.07 原文核对）：§5.13.1.5「If the queue size is one, the queue becomes a buffer that always contains the newest Notification... The discard policy is ignored if the queue size is one.」；§7.21 Table 140 `queueSize` 0/1 修订为 1、大于 1 为 FIFO；§7.25.2 Table 161 与 §7.38 Table 176/177 规定 Overflow 位为 InfoBits bit 7 且仅在队列大小大于 1 时置位；另核对 §5.14.6.3 Table 93 `Bad_MessageNotAvailable` 属 Republish 返回码、§7.25.4 Table 163 StatusChangeNotification 属订阅级状态变化，均与 MonitoredItem 队列溢出无关。Phase 1：800 ms 发布间隔、`queueSize=1`/`discardOldest=true` 的监控项在一个发布间隔内连写 30.1/30.2/30.3/30.4，真实 asyncua 1.1.8（`internal_subscription.py::_enqueue_event` 对满队列 `pop(0)` 后再 append，不区分 discardOldest、不置 Overflow 位）只投递最新值 30.4，客户端断言 Status Good（0x0）、Overflow 位 0、通知序号 1→2 `delta=+1`、`NotificationTracker::record` 判 `Accepted`（无 `SkippedAhead`/`Stale`）、分桶队列 `pending_count=2`/`dropped_oldest=0`、`FailBack` 探针计数 0。Phase 2：同一真实链路两次以 150 ms socket 读超时（服务器按 800 ms 发布 tick 应答）触发 `PendingPublishRegistry`（`Requeue`、容量 1），第一次返回 `Requeued`，第二次超上限后超额周期移出 outstanding、`failed_back_count()==1`、返回 `clientcore: requeue queue full`，已入队条目 handle/标签 `publish-a`/body 保持不变，两条迟到 keep-alive 被消费后同一通道完成 `DeleteSubscriptions`（Good）与关闭会话。夹具边界：asyncua 1.1.8 不实现 `discardOldest=false` 且从不置 Overflow 位，队列大小大于 1 的 Overflow 位/替换最近值服务端行为在真实栈上不可构造、未写成已覆盖；队列溢出转 FailBack 指客户端有界重排队列（`PendingPublishRegistry` Requeue）超上限的判定，不是服务端队列溢出。`PendingPublishRegistry::on_timeout` 的 Requeue 溢出路径现将 excess cycle 移出 outstanding 并计入 `failed_back_count()`（此前只返回错误）；新增 1 项白盒测试，四后端测试数变为 native 255、js/wasm/wasm-gc 各 251；§4.6 该行升为 Supported 并在已知限制写明夹具边界，§8 未结项两项→一项。
`0.10.7` 在受控 asyncua 1.1.8 真实栈（`scripts/run_test_server.py`）上补齐 DataChangeFilter 百分比死区的真实链路：新增夹具 `OPCUA_PERCENT_DEADBAND=1`，在真实 monitored-item 路径上按 OPC 10000-8 §7.2（OPC 10000-4 §7.22.2 表 142 把 deadbandType=2 定义为 Percent 并指向 OPC 10000-8）实现 PercentDeadband 判定（asyncua 1.1.8 自身仅打 warning 并恒上报），从被监控变量的 EURange Property 读取范围；`examples/live_deadband` 在 `ns=2;s=Analog.PercentTemperature`（EURange 0.0..100.0，Double 基线 50.0）上建 DataChangeFilter（Trigger=StatusValue、DeadbandType=Percent、DeadbandValue=10.0，阈值 (10.0/100.0)*(100.0-0.0)=10.0）的 MonitoredItem，逐条写入并断言：|Δ|≤阈值（55.0、59.0、66.0、52.0）被抑制，|Δ|==阈值（60.0、51.0）按 Part 8 §7.2 伪代码的严格 `>` 不产生通知，|Δ|>阈值（61.0、48.0、95.0）恢复投递，服务端夹具判定与客户端 Publish 流逐条一致（`docs/evidence/2026-12-17-datachange-deadband/`）；证据边界：asyncua 1.1.8 未实现 Percent 判定，由受控夹具补齐（真实 asyncua 栈 + 判定实现，不是 UA-TCP 桩，不是新的互操作栈）。库源码与公开 API 不变，四后端测试数仍为 native 254、其余 250；§4.5 该行升为 Supported 并在已知限制写明夹具边界。
`0.10.6` 在真实 open62541 v1.3.19 服务器上复现 BrowseNext 过期/非法 ContinuationPoint 的安全失败路径：本机用 VS 2022 BuildTools 的 `cl.exe` 与便携 CMake 3.31.6 在 ASCII 工作目录从固定 tag `v1.3.19` 源码构建 amalgamation，并启动本仓自写的最小 oracle（`scripts/open62541/demo_server.c`，端口 4842，证据 `docs/evidence/2026-12-17-browse-next-stale-cp/`）：① 已被 `BrowseNext(releaseContinuationPoints=true)` 释放的游标再请求，服务器逐结果返回 `BadContinuationPointInvalid`（`0x804A0000`），`BrowsePaginator` 拒绝继续已释放的走查并保留已收集的 21 条引用；② 篡改的 16 字节游标同样返回 `0x804A0000`，`accept_next` 以 `clientcore: BrowseNext result 0 failed with StatusCode 2152333312; the continuation point may be invalid or expired` 失败且不丢已收集引用；③ 空/超上限的 `continuationPoints` 数组在 `BrowseNextRequest::new` 被本地精确拒绝（空数组、超过 100000 项、单个游标超过 65535 字节，不发任何字节）；另验证 open62541 会话游标池 `UA_MAXCONTINUATIONPOINTS = 5` 占满时第 6 个并发分页 Browse 返回逐结果 `BadNoContinuationPoints`（`0x804B0000`）。每个场景后均断言同一会话通道可继续 Browse 且引用集合不变。请求侧上限与 1 项白盒测试使四后端测试数变为 native 254、js/wasm/wasm-gc 各 250。**仍未复现**：open62541 的 ContinuationPoint 无超时过期机制（源码只在 BrowseNext 释放、取尽或 Session 销毁时移除），「超时过期」在真实服务器上不可构造，仍由单测覆盖；asyncua 1.1.8 分页仍为受控工具强制，故 §4.5 BrowseNext 行仍记 Partial 并写明剩余限制。
`0.10.3` 把 Variant 递归嵌套上限从 8 层提高到 Part 6 §5.1.9 的 100 层下限（`MAX_VARIANT_NESTING = 100`，第 101 层显式拒绝），三条构造字节白盒测试覆盖 100 层成功与 101 层拒绝，该上限由本地单测验证、真实链路仍为两层嵌套（第 5、7 节）。`0.10.2` 修正 `0.10.0` 的两处回归并保留 BrowseNext 实测口径：open62541 最小 oracle 的 `Paging` 对象实际返回 21 个引用（20 个子节点 + 1 个 `HasTypeDefinition`），`examples/live_browse_next` 以 maxReferencesPerNode=5 走完 5 页（非末页 CP 非空、末页 CP 为空、累计 21 引用、分页集合与单页全量按 NodeId+ReferenceType 键控一致）；连续页返回同一 CP 字节按规范视为合法（CP 是服务器的不透明句柄，不是页码），`BrowsePaginator` 不再把重复 CP 判为协议错误，改由 `max_pages` / `max_references` 两道上限兜底，同时保留 CP 超 65535 字节、空 CP 仍返回结果、无待续 CP 时 `accept_next` 的精确错误；9 项白盒测试，四后端测试数 native 251、js/wasm/wasm-gc 各 247。asyncua 分页为工具强制、过期游标仍仅单测与桩层覆盖，故 §4.5 BrowseNext 行仍记 Partial。
`0.9.0` 在 §4.5 CreateMonitoredItems 范围内新增 DataChangeFilter（MonitoringFilter 二进制编码 id 724，绝对/百分比死区）：`services/subscription.mbt` 新增 `DataChangeTrigger`、`DeadbandType`、`DataChangeFilter`（校验有限、非负、Percent 0..100、NoDeadband 须为 0）、`encode_data_change_filter` / `decode_data_change_filter` 与 `encode_create_monitored_items_request_with_data_change_filters`（既有 `encode_create_monitored_items_request` 与 `MonitoredItem` 签名不变）；新增 16 项白盒测试（含负值、越界百分比、非有限值、非法编码精确错误断言），四后端测试数 native 226→242、其余三后端 222→238；`examples/live_deadband` + `scripts/run_deadband_harness.py` 在受控 asyncua 1.1.8（`OPCUA_DEADBAND_TRACE=1`，仅添加服务端判定日志，不是 UA-TCP 桩）上验证绝对死区 2.0 的抑制与恢复（`docs/evidence/2026-12-16-deadband-filter/`）；asyncua 1.1.8 未实现百分比死区，Percent/NoDeadband 仅编解码与白盒覆盖，故 §4.5 该行记 Partial。
`0.8.0` 关闭 §4.6 `Publish deadline 与 KeepAlive 空闲窗口` / `KeepAlive 超时联动重连规划` 的余下证据：新增受控 asyncua 1.1.8 的 `OPCUA_SILENT_PUBLISH=1` 夹具（服务器收到 Publish 后不应答并保持 TCP 打开）、`examples/live_silent_publish` 与 `scripts/run_silent_publish_harness.py`，在真实时钟与真实 socket 上验证 Publish deadline、KeepAlive 空闲窗口到期、`ReconnectScheduled` 退避、`ReconnectExhausted` 与 `ReconnectCancelled` 终态（`docs/evidence/2026-12-15-silent-publish-liveness/`）；新增 20 项白盒测试（含 Publish 编解码与非法输入精确错误断言），四后端测试数 native 206→226、其余三后端 202→222；新增 `docs/ACCEPTANCE.md` 验收自查、§9 `.mbti` 工程约定记录与数字对账（2026-12-15 取证 154 提交、run `#85 @ a9de4ac`）；库源码与公开 API 与 `0.7.4` 相同。
`0.7.9` 只加单元测试与文档：把 0.7.8 由 UA-TCP 桩与常驻接收循环验证过的行为补进 `moon test`——新增
`securechannel/sequence_test.mbt`（入站严格序六种情形）、`clientcore/notification_tracker_test.mbt`
（Accepted / Duplicate / Stale / SkippedAhead 四态）、`clientcore/notification_queue_test.mbt`
（桶满丢本桶最旧、单批超限整批拒绝、跨桶保序）、`uatcp/chunk_assembler_test.mbt`（`C`→`A` 中止后
缓冲归零且下一消息可继续），四后端测试数 native 191→206、其余三后端 187→202；§8 标题改为
「已全部完成」并保留六条原文，§9 新增「UA-TCP 桩证据的边界」一条；库源码与公开 API 与 `0.7.4` 相同。
`0.7.8` 关闭 §8 第 4 项余下四项证据缺口：新增可编程 UA-TCP 桩（`scripts/ua_tcp_stub.py`，Python 标准库）
与 `examples/live_stub_guard`，在真实帧上验证入站 SequenceNumber 乱序/重放被拒且不推进基线、
通知序号陈旧/跳跃的 tracker 判定、`C` 后接 `A` 中止块释放缓冲且通道仍可用、
`Bad_SequenceNumberInvalid`（`0x80880000`）丢弃分支；并把 `live_subscription` 的通知队列喂入改成
常驻接收循环，在真实 DataChange 上同时验证桶满只丢本桶最旧与单批超限整批拒绝。
证据目录见 `docs/evidence/2026-12-15-*`；库源码与公开 API 与 `0.7.4` 相同。
`0.7.7` 把最后两族 `Null`（0）与 `XmlElement`（16）从「只有单测」推进到真实链路：`Null` 在 asyncua 1.1.8
受控服务器上读回 `null`，`XmlElement` 在 node-opcua 2.191.0 oracle 上读回 `<Demo><v>7</v></Demo>`
（新增 `examples/live_read_xml_element`，证据 `docs/evidence/2026-12-15-null-xmlelement/`）；库源码与公开 API
与 `0.7.4` 相同。
`0.7.6` 是文档校准版：把 README/README_EN 的实测数字与复用边界改成本机实测值（测试数 191/187、
`uabinary` 编解码层 1699 行约占 17.5%、包结构中 NodeId 与 BuiltInType 23–25 的本地实现说明）；
`0.7.5` 修掉 `CONTRIBUTION.md` 里把递归嵌套 Variant 记成永久非目标的旧口径并补齐
`docs/evidence/2026-12-15-variant-array-nesting/` 的说明；`0.7.5`、`0.7.6` 库源码与公开 API 均与 `0.7.4` 相同。
`0.7.4` 相对 `0.7.3` 把 BuiltInType 23（DataValue）、24（Variant）、25（DiagnosticInfo）作为 Variant 值纳入实现，
支持 `Variant[]` 异构数组与递归嵌套 Variant（发布时上限 8 层，`0.10.3` 起按 Part 6 §5.1.9 提高到 100 层），并在真实 asyncua 服务器上逐条比对；
`0.7.3` 新增 BuiltInType 标量 21 族的逐族读取与值比对、发布结果确认区间的实测，并修掉
live 读取撞分页上限 8 的夹具问题；`0.7.1` 与 `0.7.2` 只校订文档与安装版本锚点，库源码与公开 API
与 `0.7.0` 一致；该版本发布时 `main` 与它一致。
审核者可据此判断每一项兼容限制属于「本阶段尚未完成」「后续里程碑」还是「明确不做」，
而不是含糊的 TODO。本文件只记录必要事实，不复制规范正文；本项目未参加 OPC Foundation
官方认证测试，不声称通过 CTT。

## 1. 目标声明

`moon-opcua-client` 是面向受控工业数据采集场景的 **OPC UA Client/Server 数据访问客户端子集**，
用 MoonBit 实现 UA-TCP 传输、SecureChannel/Session 状态机与一组常用服务调用的客户端侧编解码与编排。
它**不是**完整 OPC UA SDK，也不替代任何服务器实现。

## 2. 规范基线

访问日期统一为 **2026-12-08**。下表逐 Part 固定发布修订号；不同 Part 的修订号并不一致，
因此本项目不使用笼统的「OPC UA 1.05」表述。

| Part | 正式名称 | Release Version | Publication Date | 官方链接 | 本项目使用范围 |
|---|---|---|---|---|---|
| Part 2 | Security Model | 1.05.06 | 2025-10-22 | https://reference.opcfoundation.org/Core/Part2/v105/docs/ | 仅对照安全策略、消息安全模式与身份令牌的术语与分类；不实现签名/加密/证书校验 |
| Part 3 | Address Space Model | 1.05.06 | 2025-10-31 | https://reference.opcfoundation.org/Core/Part3/v105/docs/ | 仅对照 Browse 结果、ReferenceDescription、NodeId/QualifiedName/LocalizedText 等地址空间数据模型 |
| Part 4 | Services | 1.05.07 | 2026-04-21 | https://reference.opcfoundation.org/Core/Part4/v105/docs/ | 对照本项目已实现服务的请求/响应参数、TypeId 与状态码行为 |
| Part 6 | Mappings | 1.05.07 | 2026-04-15 | https://reference.opcfoundation.org/Core/Part6/v105/docs/ | 仅使用 UA-TCP 传输映射（HEL/ACK/ERR、帧头、分块）与 OPC UA Binary 编码映射两节；不涉及其他协议映射 |

> 注意：Part 4 为 1.05.07，而 Part 2/Part 3 为 1.05.06。这正是必须逐 Part 固定版本、
> 不能写成「OPC UA 1.05」的原因。

## 3. 最终符合性目标（项目终态）

**本节即项目的最终协议范围，不是阶段性快照。** 后续版本只在这张表的范围内加深实现与补
齐证据，不新增服务、不新增安全策略或身份模式、不扩大数据类型范围。凡不在本表内的能力，
一律属于第 9 节永久非目标，而不是「以后会做」；第 8 节的后续里程碑全部落在本表范围内。

**「终态」指协议范围封闭，不指证据覆盖率 100%**：范围内仍允许 Partial 与 Planned 条目存在，
后续工作方向是补证据而不是扩范围。

| 维度 | 终点范围 |
|---|---|
| 传输 | UA-TCP（Part 6 UA-TCP 映射），端点方案 `opc.tcp://` |
| 编码 | OPC UA Binary（Part 6 Binary 映射） |
| SecurityPolicy | 仅 `http://opcfoundation.org/UA/SecurityPolicy#None`（终态即如此；签名/加密策略为永久非目标） |
| MessageSecurityMode | 仅 `None`（终态即如此） |
| 身份模式 | 仅 Anonymous IdentityToken（终态即如此；用户名口令与 X.509 令牌为永久非目标） |
| 服务集合 | **封闭列表**：OpenSecureChannel、CreateSession、ActivateSession、CloseSession、Browse、BrowseNext、TranslateBrowsePathsToNodeIds、Read、Write、CreateSubscription、CreateMonitoredItems、DeleteMonitoredItems、Publish、Republish、DeleteSubscriptions、TransferSubscriptions。未列入的服务均为永久非目标 |
| 通知载荷 | DataChangeNotification、EventNotificationList、StatusChangeNotification 三种 NotificationData 均已解码，且三种都有真实链路证据（第 4.5 节）；Publish 按接收序号携带 Acknowledgement，确认回执的确认区间已在 node-opcua 2.191.0 上验证（Good 推进、BadSequenceNumberUnknown 不推进，第 4.5 节） |
| 数据范围 | 见第 5 节：NodeId（Numeric/String/Guid/ByteString）、OPC UA BuiltInType 0–25 Variant 标量（含 23 DataValue、24 Variant、25 DiagnosticInfo 作为 Variant 的值）、同质一维数组（含显式类型空数组）、以 Variant 为元素类型的异构数组与递归嵌套 Variant（深度上限 100 层，满足 Part 6 §5.1.9 的 100 层下限）、带维度校验的多维矩阵、DataValue（值 + StatusCode + 源/服务时间戳与皮秒）、DiagnosticInfo |
| 可靠性 | 连接阶段超时映射、传输无关退避重连规划、Publish 超时处置（Requeue/FailBack）、KeepAlive 空闲监督、通知序列号追踪、有界通知队列 |
| 资源限制与失败行为 | 见第 7 节，逐项给出实际值与来源；范围内的失败一律显式拒绝并返回错误，不静默截断 |
| 互操作 | 三套独立实现交叉验证：asyncua 1.1.8（`SecurityPolicy None`，`opc.tcp://127.0.0.1:4840`）、node-opcua 2.191.0（`opc.tcp://127.0.0.1:4841`）、open62541 v1.3.19（`opc.tcp://127.0.0.1:4842`，公开 CI 从源码构建）；MoonBit 客户端对三套栈均跑通 Browse → Read → Write → 回读 → CloseSession |
| 平台分层 | Native 为真实网络客户端（含 Native TCP FFI）；JavaScript / Wasm / Wasm-GC 仅编译并验证纯协议核心（编解码、状态机、队列与策略），不提供 socket I/O。该分层是终态设计，不是待补平台 |
| 认证测试 | 不参加 OPC Foundation CTT，不声称官方认证（永久非目标） |

## 4. 能力矩阵

### 4.1 状态定义

- **Supported**：有 MoonBit 实现 + 自动测试 + 真实服务器互操作证据，三者齐备。
- **Partial**：只有部分字段/类型/行为；或核心有实现与单测，但缺少真实互操作证据；或仅覆盖成功路径。
- **Planned**：已在第 3 节最终目标范围内，但当前实现或证据尚未到位，列入第 8 节后续里程碑。
- **Out of scope**：不在第 3 节最终范围内，永久不做，见第 9 节；不得同时出现在第 8 节。

### 4.2 传输与分帧（Part 6）

| 标准部分 / 能力 | 状态 | MoonBit 实现文件 | 自动测试 | 真实互操作证据 | 已知限制 |
|---|---|---|---|---|---|
| UA-TCP 帧头解码与校验（消息类型、分块类型、帧长） | Supported | `uatcp/message.mbt`、`uatcp/framer.mbt` | 帧长下限、未知类型、声明帧长超限、缓冲上限拒绝 | `live_read`/`live_handshake` 经真实 TCP 完成握手 | — |
| HEL / ACK / ERR 握手消息编解码 | Supported | `uatcp/message.mbt` | HEL 线序、ACK 固定 28 字节、ERR 状态码与 UTF-8 原因 | `live_read` 真实链路 HEL→ACK→OPN | — |
| 增量分帧（半包/粘包，有界缓冲） | Supported | `uatcp/framer.mbt` | 半包保留、粘包多帧、缓冲与帧长上限 | 真实链路分帧收发 | — |
| Secure Conversation `C`/`F` 分块重组与 `A` 中止 | Partial | `uatcp/chunk_assembler.mbt`、`securechannel/conversation.mbt`、`clientcore/handshake.mbt` | 类型/数量/长度一致性、续块拼接、中止清空状态；入站重组跨块聚合、序号连续、RequestId 一致、多帧响应归属关联；发送侧 `C`/`F` 拆分序号连续、RequestId 一致、多帧归属关联；协商缓冲推导出站阈值（对端声明 300→服务字节上限 276、声明 0/缺失回落 65511、ACK 缺失报错）、显式覆盖生效、超大 body 分块数正确；重组序号 UInt32 回绕（0xFFFFFFFE、0xFFFFFFFF→1 聚合通过，跳过回绕值 2 拒绝）；更大消息多续块聚合与双缓冲档对照；仅 `C` 续块而无 `F` 终块被拒（消息不会以半消息形式交给上层）、`A` 中止块不可重组、传入 `reset()` 丢弃挂起半消息（各 1 项白盒） | 出站：`examples/live_chunk` + `scripts/run_chunking_harness.py`，400 字节 ASCII String 写入被拆为 20 块（19 个 `C` + 1 个 `F`），asyncua 重组后回读逐字节一致（日志 `docs/evidence/2026-12-08-chunking-local/01-live_chunk.log`）。入站：`examples/live_inbound_chunk` + `scripts/run_inbound_chunking_harness.py`，Read `Demo.LargeText` 2500 字节 String 响应，双缓冲档对照：`ReceiveBufferSize=300` 拆 10 块（9 个 `C` + 1 个 `F`），帧字节 300×9 + 102，序号 6–15 连续；`ReceiveBufferSize=1024` 拆 3 块（2 个 `C` + 1 个 `F`），帧字节 1024/1024/586，序号 4–6 连续；两档重组解码值均与节点值逐字节一致（2026-12-08 本机，日志 `docs/evidence/2026-12-08-chunking-local/02-live_inbound_chunk.log`）。node-opcua 中止块探测：默认限额与夹紧 `maxMessageSize=300` 两档下服务端回帧均为 ERR，未出现 `0x41`（A）中止块（2026-12-08 本机，日志 `docs/evidence/2026-12-08-chunking-local/03-nodeopcua-abort-probe.log`）。中止块（UA-TCP 桩）：`examples/live_stub_guard abort-chunk` + `scripts/run_ua_stub_harness.py` 先回 `C`（24 字节 body）再回 `A`（`0x41`，`0x80050000`），客户端 `Pending`（缓冲 40 字节）→ `Aborted`（缓冲归零），下一请求同通道成功（`docs/evidence/2026-12-15-abort-chunk/`） | 出站分块阈值已绑定通道协商缓冲：默认取 ACK 中对端接收容量（`send_buffer_size`）并与本端 HEL 声明的发送缓冲取小，0/缺失时回落默认帧 65535（服务字节上限 65511，扣除 24 字节对称头开销），显式 `max_payload` 覆盖入口保留；`A` 中止块仍只有桩证据：`scripts/ua_tcp_stub.py` 在真实帧上把 `C`→`A` 交给 `ChunkAssembler`，三套参考实现仍不主动发 `A`（受控 asyncua 1.1.8 不支持传输中途主动发 Abort，第二实现 node-opcua 2.191.0 本机探测同样不主动发 A（重组/校验失败回 ERR 帧后断连，超限回 BadTcpMessageTooLarge `0x80800000`，策略校验失败回 BadTcpInternalError `0x80820000`），桩不是互操作对端，故本行保持 Partial；重组序号回绕与发送侧同为非零计数器规则（1 起、0xFFFFFFFF→1），非 LegacySequenceNumbers=FALSE 的 0 起/回 0 剖面未覆盖；更大消息已在 300 与 1024 两档缓冲下验证多续块聚合；open62541 v1.3.19 核对：只有入站 A 块解析（`src/ua_securechannel.c:784`），出站错误路径为 `ERR+FINAL` 或 `MSG` ServiceFault 终块，无出站 A 路径，真实 A 块仍不可构造（`docs/evidence/2026-12-18-open62541-subscription/04-abort-probe.log`） |
| Native TCP 完整帧收发与超时映射 | Supported | `transport/transport.mbt` | 端点参数校验；socket 级单测在真实 loopback 上覆盖接收超时、对端关闭、半帧截断（`transport/transport_wbtest.mbt`） | `live_read` 等真实连接读写；`live_socket_edge` 本地桩保留为补充 | 桩 harness 仍保留作对照，但不再是唯一覆盖手段 |

### 4.3 SecureChannel（Part 4 / Part 6）

| 标准部分 / 能力 | 状态 | MoonBit 实现文件 | 自动测试 | 真实互操作证据 | 已知限制 |
|---|---|---|---|---|---|
| SequenceNumber 与 RequestId 独立计数、回绕与重置 | Supported | `securechannel/sequence.mbt` | 独立计数、入站严格序、回绕到 1、新通道重置 | 真实链路请求/响应关联 | — |
| 入站 SequenceNumber 严格序校验 | Partial | `securechannel/sequence.mbt` | 基线建立、缺口报错、被拒值不推进基线、非零 UInt32 回绕（0xFFFFFFFF→1）、被拒序号计数 API 与 reset 清零（1 项白盒） | UA-TCP 桩（真实帧）：基线建立在 2，后收到 4（跳号）与 2（重放）均被拒且基线不动，`ClientHandshake::rejected_inbound_count()==2`，3 仍被接受且计数不变，下一请求同通道成功（`docs/evidence/2026-12-15-inbound-sequence-guard/`） | 三套参考实现都不发乱序/重放帧，该路径只能由桩触发；桩只到 `ChannelOpen`，不是互操作对端 |
| OPN / MSG / CLO 分块与通道令牌封装 | Supported | `securechannel/conversation.mbt` | None 策略空证书往返、MSG/CLO 令牌与正文保留、长度不一致拒绝 | 真实链路 OPN/MSG/CLO | — |
| OpenSecureChannel Issue / Renew 与令牌响应 | Supported | `services/open_secure_channel.mbt`、`services/open_secure_channel_response.mbt`、`clientcore/handshake.mbt` | Issue 往返、服务端 nonce 保留、错误 TypeId 拒绝、Renew 请求类型编码、OPN(Renew) 分块沿用现有通道 id、RequestId 与入站序号校验、令牌替换、续期与在途服务请求互斥、续期后通道继续可用 | Issue 与 Renew 都在 `live_read` 真实链路：开通通道并激活会话后发 OPN(Renew)，服务器回新令牌（同 `channel=6`，`token 13 -> 14`），随后同一会话的分页浏览、读取、回写、回读、元数据断言与 CloseSession 全部成功（`docs/evidence/2026-12-12-renew-local/01-live_read.log`） | 只覆盖 `SecurityPolicy None`；未实现按 `revised_lifetime` 自动续期的后台调度，续期由调用方显式发起 |

### 4.4 Session（Part 4）

| 标准部分 / 能力 | 状态 | MoonBit 实现文件 | 自动测试 | 真实互操作证据 | 已知限制 |
|---|---|---|---|---|---|
| CreateSession（匿名、None） | Supported | `services/create_session.mbt` | TypeId 461/464、协商限额校验、会话身份暴露、错误 TypeId 拒绝 | `live_read` 真实建会 | 端点描述与服务器证书被解码器跳过、不保留 |
| ActivateSession（匿名令牌） | Supported | `services/activate_session.mbt`、`clientcore/session.mbt` | TypeId 467/470、nonce 与逐证书结果往返、诊断数组解码并暴露；`ClientSession::begin_reactivation` 在 `Active` 相位保留原会话令牌转入 `ActivatePending` 并以原 ResponseHandle 关联（1 项白盒：重激活成功、被拒后复位、`reset()` 后再建会话） | `live_read` 真实激活；0.11.0 §6.7：`examples/live_recover_67` 在真实 asyncua 上以原令牌在新 SecureChannel 重激活成功（`PHASE2_REACTIVATED_SESSION status=00000000`），会话过期时原样保留 `ServiceFault Bad_SessionIdInvalid`（0x80250000，`PHASE3_ACTIVATE_REJECTED`）（`docs/evidence/2026-12-30-recover-67/`） | 仅匿名身份 |
| CloseSession（含 delete_subscriptions） | Supported | `services/close_session.mbt` | TypeId 473/476、删除策略标志、错误 TypeId 拒绝 | `live_read` 主动关闭会话 | — |
| 端点选择 / 发现服务（GetEndpoints、FindServers） | Out of scope | — | — | — | 永久非目标（第 9 节）：本项目不做端点选择与服务发现，端点由调用方直接给定；CreateSession 响应中的端点描述被解码器跳过 |

### 4.5 服务调用（Part 4）

| 标准部分 / 能力 | 状态 | MoonBit 实现文件 | 自动测试 | 真实互操作证据 | 已知限制 |
|---|---|---|---|---|---|
| Browse（TypeId 527/530） | Supported | `services/browse.mbt` | 前向浏览、引用身份与显示元数据、续传点索引、错误服务/畸形 Boolean 拒绝 | `live_read` 真实浏览 Objects/Demo 分支 | — |
| BrowseNext（TypeId 533/536）分页 | Partial | `services/browse.mbt`、`clientcore/browse_pager.mbt` | 续传点校验、结果/引用/CP 字节上限、请求侧 CP 数组上限（100000 项）与单游标上限（65535 字节）、分页页数与累计引用上限、无效/过期游标安全失败；CP 超 65535 字节、空 CP 仍返回结果、无待续 CP 时 `accept_next` 均精确错误；连续页返回同一 CP 字节按规范视为合法（不透明句柄，由页数/引用数上限兜底）；CP 截断字节拒绝 | open62541 最小 oracle（真实第三实现）`Paging` 对象 21 个引用（20 个子节点 + 1 个 `HasTypeDefinition`），`examples/live_browse_next` 以 maxReferencesPerNode=5 走完 5 页：非末页 CP 非空、末页 CP 为空、累计 21 引用、分页集合与单页全量按 NodeId+ReferenceType 键控一致（`docs/evidence/2026-12-16-browse-next/`）；同一真实 open62541 v1.3.19（本机 `cl.exe` + 便携 CMake 3.31.6 从同 tag 源码构建）上复现过期/非法游标安全失败：已释放游标再请求与篡改游标均返回逐结果 `BadContinuationPointInvalid`（`0x804A0000`），`BrowsePaginator` 不丢已收集的 21 条引用且通道可继续 Browse；空/超上限 `continuationPoints` 数组由 `BrowseNextRequest::new` 本地精确拒绝；会话游标池占满（open62541 `UA_MAXCONTINUATIONPOINTS = 5`）时第 6 个并发分页 Browse 返回逐结果 `BadNoContinuationPoints`（`0x804B0000`）（`docs/evidence/2026-12-17-browse-next-stale-cp/`；CI `open62541` job 的 `BrowseNext multi-page paging against open62541` step 逐行 grep，日志 artifact `open62541-crosscheck-log`） | asyncua 1.1.8 的 PagedViewService 是受控工具强制分页（工具强制而非协议实现）；open62541 为真实服务器分页与真实服务器过期/非法游标；**open62541 的 ContinuationPoint 无超时过期机制（无 TTL，仅在 BrowseNext 释放、取尽或 Session 销毁时移除），「超时过期」子路径在真实服务器上不可构造，仍由单测覆盖**，故本行记 Partial |
| TranslateBrowsePathsToNodeIds（TypeId 554/557） | Supported | `services/translate_browse_paths.mbt` | `TranslateBrowsePathsToNodeIdsRequest::new` 校验（至少 1 条 browse path、relativePath elements 非空、每个 targetName 非 null 且命名空间索引在 UInt16、100000 上限；null ReferenceTypeId 合法）、TypeId 554 请求编码/解码往返、TypeId 557 响应解码与夹具编码往返、逐结果 StatusCode 保真（`Bad_NodeIdUnknown` 0x80340000、`Bad_NoMatch` 0x806F0000、`Bad_BrowseNameInvalid` 0x80600000）、ExpandedNodeId 远端字段与 DiagnosticInfo 往返、截断/空数组/畸形 Boolean/错误 TypeId/超限精确错误文本、Browse/BrowseNext TypeId 不回归（6 项白盒） | `examples/live_translate_browse_paths` + `scripts/run_translate_harness.py` 在受控 asyncua 1.1.8 真实栈（非 UA-TCP 桩；PagedViewService 委托 stock ViewService.translate_browsepaths_to_nodeids）：一条 TypeId 554 请求三条 BrowsePath，`Objects --Organizes--> Demo --HasComponent--> Temperature` 解析为 `ns=2;s=Demo.Temperature`（`remainingPathIndex=4294967295`）、缺失目标回逐结果 `Bad_NoMatch`（0x806f0000）、未知起始节点回逐结果 `Bad_NodeIdInvalid`（0x80330000）；服务端日志记录三条解析（`docs/evidence/2026-12-31-translate-browse-paths/`；CI `live-interop` 的 `TranslateBrowsePathsToNodeIds against asyncua` step 逐行 grep） | 仅 asyncua 1.1.8 一栈；`Bad_NodeIdUnknown`/`Bad_BrowseNameInvalid` 逐结果保真与远端目标/`Uncertain_ReferenceOutOfServer` 仅白盒夹具覆盖，未在真实对端构造；空 browsePaths/空 elements/缺失 targetName 由客户端本地精确拒绝，未向对端发送畸形请求 |
| Read（TypeId 631/634） | Supported | `services/read.mbt` | Value 属性 13、四种时间戳选择、结果按序号配对、缺结果拒绝、源/服务时间戳与皮秒暴露、诊断数组解码（上限 4096 条） | `live_read` 读取 23.5 并回读校验；写带源时间戳的值后以 `Both` 回读，源时间戳逐 tick 相等、服务时间戳落在本次运行窗口（`docs/evidence/2026-12-11-read-metadata-ack/01-live_read.log`）；open62541 第三实现已验证：同一 `ReadRequest` 批量读取 `Demo.Temperature`/`Demo.Pressure`/`Demo.Humidity` 3 个 NodeId 返回 25.75/101.3/45.0 且状态 Good（`docs/evidence/2026-12-18-open62541-subscription/`） | 其余服务响应的诊断数组于 2026-12-12 补齐解码 |
| Write（TypeId 673/676） | Supported | `services/write.mbt` | Value 属性 13、结果保序配对、缺结果拒绝、坏状态码保留 | `live_read` 回写 25.75 并回读 25.75；`live_badcode` 写只读变量返回 BadUserAccessDenied（0x801F0000），逐节点结果保序保留 | — |
| CreateSubscription（TypeId 787/790） | Supported | `services/subscription.mbt` | 限额校验、请求/响应往返 | `live_subscription`、`live_subscription_lifecycle`、`live_liveness`、`live_requeue`；open62541 第三实现已验证：`examples/live_crosscheck` 在真实 open62541 v1.3.19 上建订阅（Publishing interval 100.00ms）并跑通 CreateSubscription → CreateMonitoredItems → 写值触发 DataChange → DeleteMonitoredItems → DeleteSubscriptions 闭环（`docs/evidence/2026-12-18-open62541-subscription/`，CI step 逐行 grep `[crosscheck-sub]`） | — |
| CreateMonitoredItems（TypeId 751/754） | Supported | `services/subscription.mbt` | 结果配对、逐监控项状态码与修订采样间隔 | 同上；open62541 第三实现已验证：`examples/live_crosscheck` 创建 `Demo.Temperature` 监控项（SamplingInterval 50.00ms、QueueSize 1）返回 Good，服务端日志记录 `MonitoredItem 1` 创建/删除（`docs/evidence/2026-12-18-open62541-subscription/`） | — |
| DeleteMonitoredItems（TypeId 781/784） | Supported | `services/subscription.mbt` | `DeleteMonitoredItemsRequest::new` 校验（至少一个 id、subscription id 与 monitored item id 非负）、TypeId 781 请求编码、TypeId 784 响应解码与坏状态码保留（2 项白盒） | open62541 第三实现已验证：`examples/live_crosscheck` 删除监控项返回结果 1 项 Good，服务端日志 `Deleting the MonitoredItem`（`docs/evidence/2026-12-18-open62541-subscription/`；CI open62541 step 逐行 grep `[crosscheck-sub] DeleteMonitoredItems: status=Good PASS`） | 仅验证删除成功路径与结果长度配对；坏状态码分支由 2 项白盒测试保留，未在真实 open62541 上构造失败删除 |
| CreateMonitoredItems DataChangeFilter（MonitoringFilter id 724，绝对/百分比死区） | Supported | `services/subscription.mbt` | `DataChangeFilter::new` 参数校验（有限、非负、Percent 0..100、NoDeadband 须 0）、TypeId 724 编码/解码往返、请求按监控项位置携带过滤器且数量不匹配/与 EventFilter 冲突显式拒绝、截断/错误编码/未知枚举值精确错误（16 项白盒） | `examples/live_deadband` + `scripts/run_deadband_harness.py`：① 绝对死区 2.0（受控 asyncua 1.1.8 夹具 `OPCUA_DEADBAND_TRACE=1`，真实栈加判定日志）：死区内写入 25.0/25.8/26.5 被抑制、死区外 28.0/24.0 恢复投递，服务端日志与客户端 Publish 流一致（`docs/evidence/2026-12-16-deadband-filter/`）；② 百分比死区 10.0（受控 asyncua 1.1.8 夹具 `OPCUA_PERCENT_DEADBAND=1` 按 OPC 10000-8 §7.2 实现 PercentDeadband 判定并读被监控节点 EURange Property）：`ns=2;s=Analog.PercentTemperature`（EURange 0.0..100.0，阈值 10.0）上 \|Δ\|≤阈值的 55.0/59.0/66.0/52.0 与 \|Δ\|==阈值的 60.0/51.0 被抑制、\|Δ\|>阈值的 61.0/48.0/95.0 恢复投递，服务端日志与客户端 Publish 流逐条一致（`docs/evidence/2026-12-17-datachange-deadband/`） | asyncua 1.1.8 原生只实现 Absolute，Percent 由受控夹具按 OPC 10000-8 §7.2 在真实 asyncua 栈上实现（不是 UA-TCP 桩，不是新的互操作栈），故证据边界为受控夹具；Percent/NoDeadband 的参数校验由 16 项白盒覆盖 |
| Publish（TypeId 826/829）与 DataChange / Event 两类 NotificationData（811 / 916） | Supported | `services/subscription.mbt`、`clientcore/acknowledgement.mbt` | 订阅归属校验、错误 TypeId 拒绝、DataChange 值解码、EventFilter 编码（select clause 内联结构）、EventNotificationList 解码与字段提取、未知 NotificationData 类型显式拒绝、确认台账（记录/重发/重投抑制） | DataChange：`live_subscription`、`live_subscription_lifecycle`、`live_liveness`、`live_requeue`；Event：在 Server 对象 EventNotifier（属性 12）上建带 EventFilter 的监控项，受控服务器每 300 ms 发一次事件，客户端解出 5 个字段（Severity=500、SourceName=Demo、Message 含 over-temperature），`docs/evidence/2026-12-12-event-local/01-live_subscription.log`；确认发送：`docs/evidence/2026-12-11-read-metadata-ack/`；确认区间：`live_publish_results` + node-opcua 2.191.0 oracle，Good 推进到序号 1、`BadSequenceNumberUnknown` 不推进（`docs/evidence/2026-12-14-publish-results/01-live_publish_results.log`）；open62541 第三实现已验证：写 `Demo.Temperature=26.25` 触发 DataChange，`Publish` 收到 client_handle=1、Double 26.25（`docs/evidence/2026-12-18-open62541-subscription/`） | asyncua 1.1.8 的确认回执 `results` 为空，发送侧由它证明、确认侧由 node-opcua 证明；`Bad_SequenceNumberInvalid`（0x80880000）丢弃条目分支由 UA-TCP 桩在真实 PublishResponse 上验证：条目出队、水位不动、序号仍需投递（`docs/evidence/2026-12-15-ack-invalid-result/`；node-opcua 对未知序号回 0x807A0000，走不到这个分支） |
| StatusChangeNotification（TypeId 820） | Supported | `services/subscription.mbt` | 解码 Status + 单个 DiagnosticInfo，坏状态位断言 | `live_subscription`：受控服务器以 `OPCUA_STATUSCHANGE=1` 在订阅建立后每 0.8 s 入队 `BadTimeout`（`0x800B0000`），客户端在真实 UA-TCP 链路上解出 `StatusChange: status=2148139008 PASS`，并验证同一 Publish 响应可同时携带 Event/DataChange 多个 body（`docs/evidence/2026-12-14-statuschange-local/`，客户端与服务端双日志） | 服务端侧的生成策略不在客户端范围；受控对端需绕过 asyncua 1.1.8 的 `has_published_results` 漏检（该证据目录 README 写明改了什么、没改什么） |
| DeleteSubscriptions（TypeId 847/850） | Supported | `services/subscription.mbt` | 坏状态码保留、响应往返 | `live_subscription_lifecycle` 删除返回 Good，删除后窗口内零通知；`live_badcode` 删未知 subscription id 返回 BadSubscriptionIdInvalid（0x80280000），坏码保留在结果数组；open62541 第三实现已验证：`examples/live_crosscheck` 删除订阅结果 1 项 Good，服务端日志 `Subscription deleted`（`docs/evidence/2026-12-18-open62541-subscription/`） | 只证明观察窗口内无通知，不证明服务端队列已清空 |
| Republish（TypeId 832/835） | Supported | `services/subscription.mbt` | `RepublishRequest::new` 校验（subscription id 与 retransmit sequence number 非负）、TypeId 832 请求编码（含 TypeId 字节断言）、TypeId 835 响应解码、通知消息往返（序号/PublishTime/NotificationData 逐项相等）、`Bad_MessageNotAvailable`（0x807B0000）与 `Bad_SubscriptionIdInvalid`（0x80280000）坏码原样保留且互不混淆、错误 TypeId 833 拒绝（3 项白盒） | ① 0.10.11：`examples/live_republish` + `scripts/run_republish_harness.py` 在受控 asyncua 1.1.8 真实栈上写 `Demo.Temperature=77.5` 触发真实 DataChange，Publish 得序号 1，Republish(1) 返回同序号、同 PublishTime、同条数且 ServiceResult Good；服务端日志 `re-publishing ack 1 in subscription`（`docs/evidence/2026-12-18-republish/`）。② 0.10.13：同一真实栈开启受控夹具 `OPCUA_REPUBLISH_ERRORS=1`（保留 asyncua 真实订阅与重传队列，只按 Part 4 置状态码）：重复取已 `pop` 的序号与取未发送的 901 均返回 `Bad_MessageNotAvailable`（0x807B0000）+ 空 NotificationMessage；未知订阅 id 返回 `Bad_SubscriptionIdInvalid`（0x80280000）+ 空 NotificationMessage；客户端逐条断言码值不同且非空（`docs/evidence/2026-12-19-republish-errors/`；CI step 逐行 grep） | stock asyncua 1.1.8 的 `SubscriptionService.republish` 对未知订阅与已不在重传队列的序号都返回空消息且 ServiceResult Good（上游 TODO），两个错误码由受控夹具 `OPCUA_REPUBLISH_ERRORS=1` 在真实 TypeId 835 响应上补齐，不声称 stock asyncua 原生具备该行为；未验证 node-opcua/open62541 的 Republish；客户端不做本地重传缓存，Republish 只负责取回并原样保留服务端返回的 ServiceResult；0.11.0：`examples/live_recover_67` 在 §6.7 恢复流程中以 Republish 循环从下一期望序号递增取回待重传通知直到 `Bad_MessageNotAvailable`（Phase 2 序号 2→3、Phase 3 序号 4→5；`docs/evidence/2026-12-30-recover-67/`） |
| TransferSubscriptions（TypeId 841/844） | Supported | `services/subscription.mbt` | `TransferSubscriptionsRequest::new` 校验（至少一个订阅 id、全部非负）、TypeId 841 请求编码、TypeId 844 响应解码（逐结果状态码与 availableSequenceNumbers 保留，`Bad_SubscriptionIdInvalid` 0x80280000 原样）、响应往返与夹具编码器（2 项白盒） |  `examples/live_recover_67` + `scripts/run_recover_67_harness.py`（受控夹具 `OPCUA_RECOVERY_FIXTURE=1`，真实 asyncua 1.1.8 栈）：Phase 3 会话过期后新建会话，`TransferSubscriptions([sub_id], true)` 在真实 TypeId 844 响应上返回 `status=00000000 available=[1,3,4]`（`holds_pending=true`），服务端把真实 `InternalSubscription` 的 `session_id` 迁到新会话并重绑 Publish 回调，随后 Republish 取回序号 4（81.5）、Publish 续收序号 5（82.5）；未知 id `sub_id+9000` 返回 `Bad_SubscriptionIdInvalid`（0x80280000，`TRANSFER_UNKNOWN_SUBSCRIPTION`）（`docs/evidence/2026-12-30-recover-67/`；CI step 逐行 grep）；0.11.1 Phase 4：同会话自迁返回 `Bad_NothingToDo`（0x800f0000，§5.14.7 Table 96）；存在但不可迁移的跨会话订阅返回 `Bad_SubscriptionIdInvalid`（0x80280000）后，按 §6.7 回退 CreateSubscription → CreateMonitoredItems → 写入 83.5 → Publish 收到新值（`PHASE4_FALLBACK_PUBLISH subscription=81 sequence=2 value=83.5`），服务端日志记录拒绝/回退创建/PublishResult；`sendInitialValues=true` 无排队值重复 84.5（seq 3）、有排队值发送 85.5（seq 4），服务端日志 `initial_values=[(1, 84.5)]` 与 `queued_preserved=[112]`（`docs/evidence/2026-12-31-recover-67-branches/`；CI step 逐行 grep 27 条） | stock asyncua 1.1.8 的 `transfer_subscriptions` 抛 `NotImplementedError`，迁移、`Bad_NothingToDo`、不可迁移拒绝与 `sendInitialValues=true` 重发由受控夹具在真实订阅/监控项状态上补齐（不是 UA-TCP 桩；`OPCUA_RECOVERY_SEND_INITIAL_VALUES=1` 按 §5.14.7 Table 94 在无排队值时重复末值、有排队值时保留队列发下一值，`OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0` 标记“存在但不可迁移”的订阅返回 `Bad_SubscriptionIdInvalid` 0x80280000，不声称 stock asyncua 原生具备）；`availableSequenceNumbers` 取 asyncua 未确认重传队列键集合（客户端未携带 Acknowledgement，含此前已投递序号）；`sendInitialValues=false` 未单独构造；未验证 node-opcua/open62541 |

### 4.6 可靠性与监督（Part 4 客户端侧编排）

| 标准部分 / 能力 | 状态 | MoonBit 实现文件 | 自动测试 | 真实互操作证据 | 已知限制 |
|---|---|---|---|---|---|
| 退避重连策略：最大次数、指数退避、上限因子、可取消 | Supported | `clientcore/reconnect.mbt` | 策略参数校验、退避增长与封顶、成功重置预算、耗尽、二次超时计入、取消终态 | `run_reconnect_harness.py`：受控服务器被杀掉再拉起后重连重建、稳态读 23.5 | 耗尽/取消路径仅纯时钟单测，无真实链路证据 |
| 通知序列号追踪：去重、陈旧、跳跃区间 | Partial | `clientcore/notification_tracker.mbt` | 严格序与缺口、重复去重、陈旧判定、首条接受推进 | UA-TCP 桩（真实 PublishResponse 帧）：序号 5 接受、5 重复、4 判 `Stale(5)` 且水位不动、8 报 `SkippedAhead(2)`、9 恢复接受（`docs/evidence/2026-12-15-notification-sequence/`） | 三套参考实现造不出陈旧/跳跃的通知序号（asyncua 的 `results` 为空且不重传），证据来自桩；桩只到 `ChannelOpen`，不是互操作对端 |
| Publish deadline 与 KeepAlive 空闲窗口 | Supported | `clientcore/notification_tracker.mbt`、`clientcore/liveness.mbt` | deadline 到期判定、空闲窗口内健康、超时后调度重试；`clientcore/liveness_wbtest.mbt` 新增纯静默空闲窗口边界、空 KeepAlive 刷新、通知刷新、耗尽终态、取消终态、恢复刷新、退避封顶、连续通知用例；`clientcore/notification_tracker_wbtest.mbt` 新增 Publish deadline 负数 timeout hint 精确错误、重新 arm/clear 与负序号拒绝；`services/subscription_wbtest.mbt` 新增 Publish 请求编码与 KeepAlive 响应/截断/超限精确错误用例 | `run_liveness_harness.py` 复现空闲超时→重建订阅→恢复通知（runner 实测 run `#85 @ a9de4ac`，2026-12-15 取证；2026-12-08 本机等价复跑保留为历史）；纯静默：`examples/live_silent_publish` + `scripts/run_silent_publish_harness.py` 在受控 asyncua 1.1.8 的 `OPCUA_SILENT_PUBLISH=1` 夹具上让 TCP 保持打开而服务器消耗 Publish 不应答，真实时钟断言 socket 接收超时→Publish deadline 到期→KeepAlive 空闲窗口→`ReconnectScheduled(100/200)`→`ReconnectExhausted(clientcore: keepalive idle timeout)`→`ReconnectCancelled(...)` 终态（`docs/evidence/2026-12-15-silent-publish-liveness/`，客户端/服务端/harness 三份日志） | 静默与耗尽/取消由受控夹具的故障注入开关触发（asyncua 常规行为不会静默 Publish），证明的是客户端侧真实时钟/真实 socket 路径；不声称服务器侧 Publish 语义互操作 |
| KeepAlive 超时联动重连规划 | Supported | `clientcore/liveness.mbt`、`clientcore/reconnect.mbt` | 健康/调度重试/耗尽/取消四态、恢复重置预算；`clientcore/liveness_wbtest.mbt` 新增耗尽终态、取消终态、恢复重置与退避封顶等白盒用例 | 同上本地 harness 与 CI 串接；runner 实测 run `#85 @ a9de4ac`（2026-12-15 取证）；2026-12-08 本机串行复跑链路见 `06-liveness.log` 保留为历史；纯静默下耗尽/取消终态见 `docs/evidence/2026-12-15-silent-publish-liveness/` | 同上一行；受控夹具只注入 Publish 不应答 |
| Publish 超时处置：Requeue 有序保留原始 body 与归属标签 | Supported | `clientcore/notification_queue.mbt`（注册表部分） | 负/重复/未知句柄拒绝、按序回放、标签归属命中、回放保序 | `run_requeue_harness.py`：旧句柄→新句柄、标签命中、deadline 重新武装、回放值 23.5 | — |
| FailBack 丢弃与队列溢出转 FailBack | Supported | `clientcore/notification_queue.mbt` | FailBack 计数、队列超上限拒绝、溢出转 FailBack（`Requeue` 超上限时移出 outstanding、`failed_back_count()+1` 并返回容量错误，已入队条目归属与顺序保留） | ① `examples/live_subscription` + `scripts/run_subscription_bucket_harness.py`：Publish 已发出后 socket 接收超时 150 ms，`on_timeout` 在 `FailBack` 策略下返回 `FailedBack`，`failed_back_count()==1`，迟到的 keep-alive 响应被消费后通道继续可用（`docs/evidence/2026-12-12-bucket-failback/01-live_subscription.log`）；② `examples/live_queue_overflow` + `scripts/run_queue_overflow_harness.py`：受控 asyncua 1.1.8 真实栈上 `queueSize=1` 在 800 ms 发布间隔内连写 4 次只保留最新值 30.4、Status Good 且 Overflow 位 0、通知序号 1→2 delta=+1、tracker Accepted；同一链路两次 150 ms socket 超时在 `Requeue` 容量 1 下第一次 `Requeued`、第二次溢出有界重排队列转 FailBack（`failed_back_count()==1`，返回 `clientcore: requeue queue full`），已入队条目 handle/标签 `publish-a`/body 不变，迟到 keep-alive 消费后同一通道 `DeleteSubscriptions` Good（`docs/evidence/2026-12-18-queue-overflow/`；CI `live-interop` step `Notification queue overflow and requeue FailBack` 逐行 grep）；③ 0.10.12：同一真实栈（受控夹具 `OPCUA_QUEUE_OVERFLOW=1` 只在真实 enqueue 路径计数丢弃并按 §5.13.1.5 / §7.21 Table 140 / §7.38 给新的 DataValue 置 InfoBits bit 7，stock asyncua 自身不置位）：`queueSize=1`（handle=1）连写 4 次后 `dropped=3`、bit 0；`queueSize=2`、`discardOldest=true`（handle=2）连写 4 次后收到 40.3/40.4 两条且 `overflow_bit=1`、`dropped=2`；150 ms 真实 socket 读超时进入 `FailedBack`（`failed_back=1`、pending=0）；消费迟到 PublishResponse 后再写 41.5，两监控项各收到 1 条 `value=41.5`、`overflow_bit=0`（`docs/evidence/2026-12-19-queue-overflow/`；CI step `Queue overflow InfoBits and FailBack recovery` 逐行 grep）；④ 0.10.13：同一夹具上 `examples/live_queue_overflow` Phase 4 同一次 4 写连发对比丢弃策略：handle=2（`discardOldest=true`）保留 50.3/50.4 且均带 bit 7；handle=3（`discardOldest=false`）保留最旧 50.1（bit 0）并替换队尾为带 bit 7 的 50.4，服务端日志 `mid=114 discard_oldest=False dropped=1/2 overflow_bit=1 value=50.3/50.4`；再写 51.5 后 handle=1/2/3 各收到 1 条 `value=51.5 overflow_bit=0`（`docs/evidence/2026-12-19-discard-oldest/`） | 受控 asyncua 1.1.8 边界：`_enqueue_event` 对任何队列大小都只 `pop(0)` 且从不置 Overflow 位、不实现 `discardOldest=false`；0.10.12 的 Overflow 位由受控夹具按规范补齐（`queueSize > 1` 置位、`queueSize = 1` 按 §7.38 保持 0），**`queueSize=1` 下 Overflow 位置位不可构造、未写成已覆盖**；0.10.13 的 `discardOldest=false` 保留最旧/替换队尾策略同样由该受控夹具按 §5.13.1.5 实现（真实 asyncua 栈，不是 UA-TCP 桩；不声称 stock asyncua 原生实现该策略）；本行真实的队列溢出转 FailBack 指客户端有界重排队列（`PendingPublishRegistry` Requeue）超上限，服务端队列溢出（保留最新值）不触发 FailBack |
| 断线恢复（OPC 10000-4 §6.7 Re-establishing connections） | Supported | `clientcore/session.mbt`、`services/subscription.mbt` | 重激活相位与 TransferSubscriptions 编解码（3 项白盒） |  `examples/live_recover_67` + `scripts/run_recover_67_harness.py`（受控夹具 `OPCUA_RECOVERY_FIXTURE=1`，2600 ms > 过期窗 2000 ms）：A. 断链保留会话→新 SecureChannel 上 ActivateSession 重绑（Good，未重建会话/订阅）→ Republish 循环取回 79.5 → `Bad_MessageNotAvailable` → Publish 续传 80.5；B. 断链过期→ActivateSession 在新建之前返回 `ServiceFault Bad_SessionIdInvalid`（0x80250000）→ 新建会话 → TransferSubscriptions 迁移订阅（available=[1,3,4]，未知 id 0x80280000）→ Republish 取回 81.5 → Publish 续传 82.5 → 删除订阅与关闭会话；`docs/evidence/2026-12-30-recover-67/`；CI step 逐行 grep 16 条并在服务端日志核对断链保留、会话重绑、过期拒绝、Republish 重传与两条 TransferSubscriptions；0.11.1 Phase 4：同会话自迁返回 `Bad_NothingToDo`（0x800f0000，Table 96）；另一会话拥有的不可迁移订阅（夹具 `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0`）返回 `Bad_SubscriptionIdInvalid`（0x80280000）后，回退 CreateSubscription → CreateMonitoredItems → 写 83.5 → Publish 收到 83.5（`PHASE4_FALLBACK_PUBLISH subscription=81 sequence=2 value=83.5`）；`sendInitialValues=true`（`OPCUA_RECOVERY_SEND_INITIAL_VALUES=1`，Table 94）无排队值重复 84.5（seq 3）、有排队值保留队列发 85.5（seq 4）；服务端日志含拒绝、回退创建、`PublishResult` 与 `sendInitialValues` 记录（`docs/evidence/2026-12-31-recover-67-branches/`；CI step 逐行 grep 27 条） | 受控夹具补齐 stock asyncua 1.1.8 缺少的断链保留会话与订阅、ActivateSession 重绑、TransferSubscriptions，以及 0.11.1 的 `sendInitialValues=true` 重发与“存在但不可迁移”拒绝（均不是 UA-TCP 桩；不声称 stock asyncua 原生具备）；`sendInitialValues=false` 未单独构造；不可迁移订阅以 `PublishingInterval=777.0` 夹具约定标记；仅 asyncua 1.1.8 一栈；本地 `live_reconnect`/`live_liveness` 的“重建会话/订阅”路径保留为对照，不作 §6.7 证据 |
| 通知分桶队列（按监控项分桶、桶满丢最旧、单批超限整批拒绝） | Supported | `clientcore/notification_queue.mbt` | 单桶丢最旧不挤占他桶、整批拒绝、跨桶保序入队 | `examples/live_subscription` + `scripts/run_subscription_bucket_harness.py`：同一订阅两个监控项（handle 1/2），桶长 2 不 drain，实测 `dropped_oldest=1` 且另一桶条目仍在（`docs/evidence/2026-12-12-bucket-failback/01-live_subscription.log`）；通知队列改由 `resident_receive_loop` 从真实 Publish 批次整批喂入（3 次 Publish、`max_batch=2`），新增 handle 3 后 `max_notifications_per_publish=1` 的批次整批拒绝且 `pending_count` 未变（`docs/evidence/2026-12-15-bucket-resident-loop/01-live_subscription.log`）；已串入 CI `live-interop` | 分桶查找为线性（见第 7 节）；循环由示例宿主进程驱动，不是独立接收任务 |

## 5. 数据类型与编码范围

| 类型 | 状态 | 范围与限制 | 实现文件 |
|---|---|---|---|
| NodeId | Supported | 标识符覆盖 Numeric / String / Guid / ByteString；线序支持 TwoByte / FourByte / Numeric / String 紧凑编码；Guid/ByteString 用于解码服务端会话令牌并在请求头中原样回送，客户端不主动构造这两类 NodeId | `uabinary/node_id.mbt` |
| Variant：BuiltInType 0–25 全部 26 个标量族（`Null`、Boolean、SByte、Byte、Int16、UInt16、Int32、UInt32、Int64、UInt64、Float、Double、String、DateTime、Guid、ByteString、`XmlElement`、NodeId、ExpandedNodeId、StatusCode、QualifiedName、LocalizedText、ExtensionObject、DataValue、Variant、DiagnosticInfo；规范 §5.1.9 说明 Variant 不应携带 DiagnosticInfo，解码器对编码字节 25 按容错解码并保留）、同质一维数组、以 Variant 为元素类型的异构数组、递归嵌套 Variant 与多维矩阵 | Supported | 同质一维数组（含显式类型空数组）；`element_type=24` 的数组允许元素各自不同类型（异构），元素本身可以再是 Variant 数组，嵌套深度上限 100 层（Part 6 §5.1.9 要求解码器至少支持 100 层）、第 101 层显式拒绝；行主序扁平值加维度的多维矩阵；拒绝非法维度、越界标量与非 24 元素型的混合类型数组 | `uabinary/variant.mbt`、`uabinary/variant_wbtest.mbt`；真实链路：`examples/live_read_builtin_types` 在一次 ReadResponse 内读回 25 族共 25 个节点（含 `Null`）并逐条比对发布值，其中 `VariantArray` 读回三元素异构 `Variant[]`（`array[7,"hi",true]`）、`VariantNested` 读回两层嵌套 `Variant[]`（`array[array[7,8] element_type=24] element_type=24`，`docs/evidence/2026-12-15-variant-array-nesting/live-builtin-types.log`），`Null` 行为 `decoded=null published=null`（`docs/evidence/2026-12-15-null-xmlelement/01-live-builtin-types.log`）；标量 21 族证据见 `docs/evidence/2026-12-14-builtin-type-coverage/01-live_read_builtin_types.log`，`live_read` 另读 Float[3]、Float[2,2] 与 NodeId/StatusCode/LocalizedText/QualifiedName 四族（`docs/evidence/2026-12-13-scalar-coverage/01-live_read.log` 与 `docs/evidence/2026-12-14-scalar-coverage/01-live_read.log`） |
| `XmlElement`（BuiltInType 16） | Supported | 编解码按 Part 6 当 UTF-8 String 处理，空值解码为 `XmlElement(None)`；asyncua 1.1.8 没有该族的变体编码器（`variant_to_binary` 抛 TypeError，见 `scripts/preflight_asyncua_xmlelement.py`），故真实链路取 node-opcua 2.191.0：其 `Variant` 对 XmlElement 只接受字符串本体，传 `{ xml: ... }` 会在编码时崩 | `uabinary/variant.mbt`、`uabinary/variant_wbtest.mbt`；真实链路：`examples/live_read_xml_element` 读 `ns=1;s=Demo.XmlElement`，`decoded=<Demo><v>7</v></Demo> published=<Demo><v>7</v></Demo> PASS`（`docs/evidence/2026-12-15-null-xmlelement/02-live-xml-element.log`） |
| DataValue | Supported | 对外暴露值、StatusCode、源/服务时间戳（UA DateTime ticks）与源/服务皮秒；皮秒缺失时对应时间戳必须缺失，越界皮秒显式拒绝 | `uabinary/variant.mbt`、`uabinary/variant_wbtest.mbt`；`live_read` 真实回读写入的源时间戳与服务时间戳（`docs/evidence/2026-12-11-read-metadata-ack/01-live_read.log`） |
| DiagnosticInfo | Supported | 七个字段全量解码并对外暴露：SymbolicId、NamespaceUri、LocalizedText、Locale、AdditionalInfo、InnerStatusCode、InnerDiagnosticInfo；嵌套深度上限 8（DiagnosticInfo 自身的 InnerDiagnosticInfo 链，Part 6 v105 §5.2.2.12 要求解码器至少支持 4 层递归、预期不超过 10 层，8 层在此范围内；与 Variant 嵌套上限是两个独立限额），超限显式拒绝；单响应条目上限 4096 | `uabinary/diagnostic_info.mbt`、`uabinary/diagnostic_info_wbtest.mbt`、`services/read_wbtest.mbt` |
| ExpandedNodeId | Supported | 嵌入 NodeId + 可选 NamespaceUri 与 ServerIndex；用于 Browse 引用描述与 Variant 类型 18 解码，客户端不主动构造。带 NamespaceUri 时按 Part 6 把命名空间索引正常化为 0（受控 asyncua 会同时写 URI 与索引 2，两行断言都在证据里） | `uabinary/node_id.mbt`、`uabinary/node_id_wbtest.mbt`；真实链路：`live_read` 浏览引用描述，`live_read_builtin_types` 的 `ExpandedNodeId` 与 `ExpandedNodeIdIndexOnly` 两行（`docs/evidence/2026-12-14-builtin-type-coverage/01-live_read_builtin_types.log`） |

**矩阵与嵌套 Variant 的区分**：本文件的「多维矩阵」指扁平值序列加一份独立的维度数组（`Dimensions`），
维度乘积必须等于值个数，乘积不符或维度非法一律显式拒绝；「递归嵌套 Variant」指 `element_type=24` 的
数组元素本身又是 Variant（可再是 Variant 数组），已实现并纳入终态，深度上限 100 层（Part 6 §5.1.9：解码器至少支持 100 层，超出须报错），第 101 层返回
`uabinary: Variant nesting exceeds 100 levels`。二者都是终态内的能力：矩阵靠维度数组表达形状，
嵌套靠类型 24 逐层自描述，解码时不混淆。

编解码复用边界：Variant 的 0–22 标量与同质数组、以及 StatusCode 的二进制编解码委托给
`oilleelssq-wq/moonua@0.3.0`；BuiltInType 23/24/25 作为 Variant 值、以 Variant 为元素类型的数组、
递归嵌套 Variant 与 DataValue 容器由本项目本地编解码（moonua 0.3.0 无这些分支）；NodeId 线序、
UA-TCP 帧与分块、SecureChannel 序号与安全头、
全部服务结构与会话/连接状态机均为本项目本地实现，详见 `PROVENANCE.md`。

## 6. 安全能力范围

- **本版本唯一安全配置**：`SecurityPolicy None` + `MessageSecurityMode None` + 匿名身份令牌，
  客户端不携带客户端证书，服务端证书字段为空或被跳过。
- 该配置**只用于本地、受控开发与测试网络**，**不是生产安全部署方案**，不得被描述为可用于生产环境。
- 签名、加密（Sign / SignAndEncrypt）、证书链校验、用户名口令与 X.509 身份令牌均未实现，
  且**属永久非目标**（第 9 节），不列入任何后续里程碑；本项目不规划安全面扩张。
- 编码器对越界 UInt32 字段、非法 ByteString/字符串长度直接 `abort`，属调用方违反前置条件的
  已知行为，不是已处理并返回错误的运行时路径；库不对越界数值做静默截断。

## 7. 资源限制与失败行为

| 项 | 实际值 / 行为 | 来源 |
|---|---|---|
| 默认连接 deadline | 10 秒；示例重连路径使用 2~5 秒 | `transport/transport.mbt`、`examples/*/main.mbt` |
| Native 套接字收发超时 | 默认 10 秒；Publish `timeout_hint` 绑定到真实 socket 接收超时 | `transport/transport.mbt` |
| 分帧上限 | 单帧 16,777,216 字节；接收缓冲 33,554,432 字节（Native 传输默认值） | `transport/transport.mbt`、`uatcp/framer.mbt` |
| 分页浏览限额 | 示例默认 4 页、累计 100 条引用；超限安全失败且不丢弃已收集引用 | `clientcore/browse_pager.mbt`、`examples/live_read/main.mbt` |
| 重连策略示例默认 | 最多 5 次，初始退避 500 ms，退避上限 2,000 ms，因子 2.0；可取消 | `clientcore/reconnect.mbt`、`examples/*/main.mbt` |
| 重排队列示例容量 | 5 条；超上限条目移出 outstanding、计一次 FailBack 并返回容量错误 | `clientcore/notification_queue.mbt`、`examples/live_requeue/main.mbt` |
| 通知队列 | 每监控项桶长与单 Publish 通知数上限由 `NotificationLimits` 配置；桶满丢本桶最旧，单批超限整批拒绝 | `clientcore/notification_queue.mbt` |
| KeepAlive 空闲窗口 | 示例默认 3,000 ms | `clientcore/notification_tracker.mbt`、`examples/*/main.mbt` |
| 确认台账窗口 | 待确认序号上限由 `AcknowledgementLedger::new(subscription_id, max_pending)` 配置；示例取 16，超限显式报 `acknowledgement window is full` | `clientcore/acknowledgement.mbt`、`examples/live_subscription/main.mbt` |
| DiagnosticInfo 解码限额 | 单个响应最多 4096 条（Read、Publish、Write、Browse、BrowseNext、TranslateBrowsePathsToNodeIds、ActivateSession、CreateMonitoredItems、DeleteMonitoredItems、DeleteSubscriptions 共用 `uabinary.decode_diagnostic_info_array`）；嵌套深度上限 8 层 | `uabinary/diagnostic_info.mbt`、`services/*` |
| TranslateBrowsePaths 限额 | browse paths 与 relativePath elements 各最多 100000；响应 results 与 targets 各最多 100000；超限显式拒绝 | `services/translate_browse_paths.mbt` |
| Variant 嵌套深度 | 递归嵌套 Variant（`element_type=24` 数组元素为 Variant，或 Variant 值本身是 Variant）解码与校验上限 100 层，满足 Part 6 §5.1.9「Decoders shall support at least 100 nesting levels」；第 101 层返回 `uabinary: Variant nesting exceeds 100 levels`；`MAX_VARIANT_NESTING` 为公开常量。100 层链解码成功、101 层链解码拒绝、101 层值校验拒绝三条白盒测试以程序构造字节覆盖；**该上限的验证方式是本地构造字节与单测，不是对端服务器**（asyncua / node-opcua / open62541 均不提供 100 层嵌套节点），真实链路证据只覆盖两层嵌套 | `uabinary/variant.mbt`、`uabinary/variant_wbtest.mbt` |
| 单通道在途请求 | 同一时刻只允许一个在途 service 请求；失败后未重置通道实例时，再次发请求会报 `clientcore: one service request is already outstanding`；重连路径在重建通道前调用 `channel.reset()` 清除，非重连复用路径不自动清除 | `clientcore/handshake.mbt`、README「通道 outstanding 标志观察」 |
| Session 响应 RequestHandle 关联 | `begin_create_with_handle`、ActivateSession、CloseSession 保存预期句柄；错配/迟到响应明确失败，不推进 Session 状态。兼容入口 `begin_create` 因调用方未提供句柄而不执行该项校验 | `clientcore/session.mbt` 回归测试 |
| 编码失败行为 | 合法范围内的报文截断、错误 TypeId、非法数组长度、资源上限由解码器显式拒绝并返回错误；调用方前置条件违约由编码器 `abort` | 各 `services/*`、`uabinary/*` |

## 8. 后续里程碑（历史清单已全部完成；0.12.0 当前未结证据项见第 4 节对应 Partial 行）

以下条目是**终点内加深**：只补齐已声明服务/类型的字段、行为与证据，不新增服务、不新增安全
策略或身份模式、不扩大数据类型范围。每条在落地前不写入 Supported。
条目细化（现状、验收标准、证据来源、状态）见 [docs/ROADMAP.md](docs/ROADMAP.md)。
与本节互斥的排除项一律在第 9 节，两处不得重复出现同一条能力。

> 本节只记录已落地的历史条目，不代表当前已无未结项。当前未结的一项为：`A` 中止块真实对端触发（第 4.2 节对应行仍记 Partial）。0.11.0 把 `Republish` 与 `TransferSubscriptions` 写入 §3 封闭服务集合，并新增 §6.7 断线恢复（ActivateSession 会话重绑、TransferSubscriptions 迁移订阅、Republish 循环取回、Publish 续传）真实链路证据 `docs/evidence/2026-12-30-recover-67/`，§4.4/§4.5/§4.6 对应行升为 Supported（夹具边界见各行）；Republish 的两个错误码已于 0.10.13 在受控 asyncua 1.1.8 真实栈上以受控夹具 `OPCUA_REPUBLISH_ERRORS=1` 构造并区分（`docs/evidence/2026-12-19-republish-errors/`，§4.5 该行升为 Supported，边界见对应行）；队列溢出与 `discardOldest=false` 丢弃策略已于 2026-12-18/19 补齐（`docs/evidence/2026-12-19-queue-overflow/`、`docs/evidence/2026-12-19-discard-oldest/`，§4.6 保持 Supported；`queueSize=1` 下 Overflow 位置位不可构造、未写成已覆盖）；open62541 订阅链路、DeleteMonitoredItems 与多节点批量 Read 已于 2026-12-18 在真实 open62541 v1.3.19 上补齐（`docs/evidence/2026-12-18-open62541-subscription/`）；0.11.1 又补齐 §6.7/§5.14.7 边界分支：同会话自迁 `Bad_NothingToDo`（0x800f0000，Table 96）、不可迁移订阅 `Bad_SubscriptionIdInvalid`（0x80280000）后 CreateSubscription → CreateMonitoredItems → Publish 新值回退、`sendInitialValues=true` 的重复末值/保留排队值两种分支，均为受控夹具在真实 asyncua 栈上实现，证据 `docs/evidence/2026-12-31-recover-67-branches/`（边界见 §4.5/§4.6 对应行）；0.12.0 把 `TranslateBrowsePathsToNodeIds`（TypeId 554/557，OPC 10000-4 §5.8.4）加入 §3 封闭服务集合（15→16 项），实现、真实链路与边界见 §4.5 对应行与 `docs/evidence/2026-12-31-translate-browse-paths/`；申报书本轮按用户口径不更新。

1. ~~**读取结果元数据**~~（2026-12-11 已完成）：Read 响应的源/服务时间戳与皮秒、诊断信息数组均对外暴露；
   `live_read` 写带源时间戳的值后回读，源时间戳逐 tick 相等，服务时间戳落在本次运行窗口
   （`docs/evidence/2026-12-11-read-metadata-ack/01-live_read.log`）。
2. ~~**订阅通知解码**~~（2026-12-11 解码完成；Event 真实链路 2026-12-12、StatusChange 真实链路
   2026-12-14 分别补齐）：EventNotificationList（916）、StatusChangeNotification（820）解码，未知
   NotificationData 类型显式拒绝。EventNotificationList 已有真实链路：受控服务器在 Server 对象的
   EventNotifier 上每 300 ms 发一次事件，客户端解出 5 个字段（Severity=500、SourceName=Demo、
   Message 含 over-temperature），日志
   `docs/evidence/2026-12-12-event-local/01-live_subscription.log`（§4.5）。
   StatusChangeNotification 也已有真实链路：受控服务器在订阅建立后每 0.8 s 入队 `BadTimeout`，
   客户端在 6 s 监听窗口内解出 `status=2148139008`（`0x800B0000`），日志
   `docs/evidence/2026-12-14-statuschange-local/`（§4.5）。
3. ~~**Publish 序列号确认（发送）**~~（2026-12-11 已完成）：`AcknowledgementLedger` 记录待确认序号、
   断线后重发、已确认序号不重投；`live_subscription` 在真实链路上携带确认，服务器日志独立记录该请求。
   确认回执的确认区间于 2026-12-14 补齐真实链路：换用会回逐条结果的 node-opcua 2.191.0 对端，
   Good 把 `acknowledged_through` 推进到序号 1 且 pending 归零，`BadSequenceNumberUnknown`
   （`0x807A0000`）不推进、条目保持 pending（`docs/evidence/2026-12-14-publish-results/`）。
   `Bad_SequenceNumberInvalid`（`0x80880000`）丢弃条目的分支于 2026-12-15 由 UA-TCP 桩补齐：
  真实 PublishResponse 的 `results=[0x80880000]` 使条目出队、水位不动、序号仍需投递
  （`docs/evidence/2026-12-15-ack-invalid-result/`）。
4. ~~**证据补齐**~~（2026-12-15 完成）：OpenSecureChannel Renew（`channel=6 token 13 -> 14`，§4.3）、
   FailBack（真实 socket 超时触发，§4.6）、Event 通知（2026-12-12，§4.5）与 StatusChange 通知
   （2026-12-14，§4.5）、确认回执的确认区间（2026-12-14，§4.5）已补齐真实链路。
   余下四项由可编程 UA-TCP 桩与常驻接收循环补齐：入站序号乱序/重放
   （`docs/evidence/2026-12-15-inbound-sequence-guard/`）、通知序号陈旧/跳跃
   （`docs/evidence/2026-12-15-notification-sequence/`）、分桶队列从常驻接收循环喂入与单批超限整批拒绝
   （`docs/evidence/2026-12-15-bucket-resident-loop/`）、`A` 中止块
   （`docs/evidence/2026-12-15-abort-chunk/`）。桩场景（`examples/live_stub_guard` + `scripts/run_ua_stub_harness.py`）
   已串入 CI `live-interop` 的 `Negative-path UA-TCP stub scenarios` step（15 行逐行 grep）；桩不是互操作对端，
   三套参考实现的行为不变，§4.2/§4.3/§4.6 相应行仍按「缺真实服务器证据」记 Partial 并写明限制。
   条目细化见 [docs/ROADMAP.md](docs/ROADMAP.md)。
5. ~~**其余服务响应的诊断数组**~~（2026-12-12 已完成）：Write、Browse/BrowseNext、ActivateSession、
   CreateMonitoredItems、DeleteMonitoredItems、DeleteSubscriptions 的响应都解码并暴露 DiagnosticInfo 数组，与 Read、
   Publish 一致；共用 `uabinary.decode_diagnostic_info_array`，单响应上限 4096 条。
6. ~~**第二实现互操作**~~（2026-12-08 已完成 node-opcua 路径）：node-opcua 2.191.0 本地独立实现服务器交叉验证通过（Browse/Read/Write/回读/CloseSession）。~~**第三实现互操作**~~（2026-12-09 已完成 open62541 路径）：open62541 `v1.3.19` 在公开 CI 从源码构建并启动自写最小 oracle（端点 4842），`examples/live_crosscheck` 跑通同一组断言，run `48308550400` @ `e4fe801` 全绿；该路径暴露并修复了四个此前两栈互操作未触发的客户端缺陷（非空/null StringTable、RequestHeader 时间戳、匿名 PolicyId）。

## 9. 永久非目标（Out of scope）

以下能力**不在第 3 节最终范围内，本项目永久不做**，不会作为后续里程碑出现在任何文档或申报材料中：

- 实现全部 OPC UA 服务；本项目只覆盖第 3 节列出的封闭服务集合。
- 替代完整 OPC UA 服务器 SDK，或提供服务器侧地址空间/会话管理实现。
- OPC UA PubSub（发布订阅消息代理模型）。
- 全部 Companion Specification（机器人、机床、楼宇等配套信息模型）。
- OPC Foundation CTT 认证；本项目未参加官方认证测试，不声称通过 CTT，任何文档均不表述为获得官方认证。
- **TLS、签名/加密通道（Sign / SignAndEncrypt）、证书签发链校验、用户名口令与 X.509 证书身份令牌。**
  本项目终态即 `SecurityPolicy None` + `MessageSecurityMode None` + 匿名，仅面向受控网络；
  安全面扩张不属于本项目目标，如需生产级安全通道应由宿主网关或另一项目承担。
- **端点选择与服务发现（GetEndpoints / FindServers）**：端点由调用方直接给定。
- HistoryRead / HistoryUpdate、MethodCall、RegisterNodes/UnregisterNodes、Query 等未列入第 3 节的服务。
- 多订阅并发隔离的队列调优；监控项分桶当前为线性查找，不承诺索引级性能优化。
- 为 JavaScript / Wasm / Wasm-GC 提供 socket I/O；这三个后端只验证纯协议核心。
- **UA-TCP 桩证据的边界**：桩不是互操作对端，依赖桩的 §4.3 入站严格序、§4.6 通知序号两行永久记 Partial，不再作为待补项；这两项的真实互操作证据缺口不列为待补，也不得写成真实链路。
- **生成接口文件（`pkg.generated.mbti`）的处理**：仓库保留 6 个由 `moon check` / `moon info` 生成的 `pkg.generated.mbti`（`clientcore`、`securechannel`、`services`、`uabinary`、`uatcp`、`examples/handshake`），作为跨包 API 契约固定下来；文件头 `// Generated using moon info, DON'T EDIT IT` 本身不带 moonc 版本串，本轮生成工具链为 `moon 0.1.20261126 (ccd306a 2026-11-26)`。删掉不入库会让每次 `moon check` 重新生成、放大评审 diff 并掩盖意外的公开 API 变更；改动公开 API 请改源文件后重新生成，不手工编辑。这是工程约定记录，不改变上面的永久非目标。

## 附：互操作证据与环境探测

### 已有的真实链路证据（asyncua 1.1.8，None，`127.0.0.1:4840`）

| 证据 | 编排脚本 / 示例 | 断言要点 |
|---|---|---|
| 浏览 / 分页 / 读取 / 回写 / 回读 / 关闭 | `examples/live_read` + `scripts/run_test_server.py` | 会话激活、分页浏览、定位 `ns=2;s=Demo.Temperature`、Good、Value 23.5、Wrote 25.75、Read back 25.75、Session closed |
| Read 响应元数据（源/服务时间戳 + 诊断数组） | `examples/live_read` + `scripts/run_test_server.py` | 写携带源时间戳的 DataValue 后以 `TimestampsToReturn::Both` 回读：源时间戳与写入值逐 tick 相等，服务时间戳落在本次运行窗口，诊断数组长度为 0；2026-12-11 本机 PASS，日志 `docs/evidence/2026-12-11-read-metadata-ack/01-live_read.log` |
| Variant 非数值标量（真实链路） | `examples/live_read` + `scripts/run_test_server.py` | 受控服务器在 `Demo` 下为 NodeId、StatusCode、LocalizedText、QualifiedName 各发一个标量节点；客户端在一次 ReadResponse 内解码四条，逐条比对解码值与服务器发布值（`ns=2;s=Demo.Temperature`、`0x80340000`、`Text="温度" Locale="zh-CN"`、`Name="Temperature" NamespaceIndex=2`），四行 `PASS`；2026-12-14 本机 PASS，日志 `docs/evidence/2026-12-14-scalar-coverage/01-live_read.log`（同一探针更早的一份输出在 `docs/evidence/2026-12-13-scalar-coverage/`） |
| Publish 序列号确认（发送） | `examples/live_subscription` + `scripts/run_test_server.py`（`OPCUA_ACK_TRACE=1`） | 收到序号 1 的 DataChange 后，下一次 Publish 携带 1 条确认；asyncua 服务器日志独立记录 `publish request with acks [SubscriptionAcknowledgement(SubscriptionId=78, SequenceNumber=1)]`；2026-12-11 本机 PASS，日志 `docs/evidence/2026-12-11-read-metadata-ack/02-live_subscription.log` 与 `03-server-ack.log` |
| 掉线重连与会话重建 | `scripts/run_reconnect_harness.py` + `examples/live_reconnect` | 服务器被杀掉再拉起，退避重连重建通道/会话，稳态读 23.5 |
| 超时请求入队与重放归属 | `scripts/run_requeue_harness.py` + `examples/live_requeue` | 旧句柄→新句柄、归属标签命中、deadline 重新武装、回放值 23.5 |
| 订阅创建 / 监控项 / DataChange / 删除生命周期 | `scripts/run_subscription_lifecycle_harness.py` + `examples/live_subscription_lifecycle` | 订阅 id、监控项 id、DataChange 23.5、删除 Good、删除后 2000 ms 预算内零通知 |
| KeepAlive 空闲超时→重建订阅→恢复通知 | `scripts/run_liveness_harness.py` + `examples/live_liveness` | 空闲窗口到期触发重连，重建订阅与监控项后收到恢复通知；harness 已串入 `live-interop` CI job 并在 GitHub ubuntu runner 实跑通过（2026-12-15 取证最新 run `#85 @ a9de4ac`；更早 run `48332788552` 为历史）；2026-12-08 本机等价复跑 PASS（12290 ms，原始输出见 `docs/evidence/2026-12-08-live-interop-local/06-liveness.log`）保留为历史 |
| 纯静默 Publish 与 KeepAlive 耗尽/取消 | `scripts/run_silent_publish_harness.py` + `examples/live_silent_publish` | 受控 asyncua 1.1.8 `OPCUA_SILENT_PUBLISH=1` 收到 Publish 后不应答并保持 TCP 打开；真实时钟断言 socket 接收超时→Publish deadline 到期→KeepAlive 空闲窗口→退避重试→耗尽终态与取消终态（`docs/evidence/2026-12-15-silent-publish-liveness/`） |
| Republish 错误码区分（Bad_MessageNotAvailable / Bad_SubscriptionIdInvalid） | `examples/live_republish` + `scripts/run_republish_harness.py`（`OPCUA_REPUBLISH_ERRORS=1`） | 受控 asyncua 1.1.8 真实栈：已投递/未发送序号返回 `Bad_MessageNotAvailable`（0x807b0000），未知订阅 id 返回 `Bad_SubscriptionIdInvalid`（0x80280000），两者非空消息且互不混淆，服务端日志同时记录两个夹具状态码（`docs/evidence/2026-12-19-republish-errors/`） |
| §6.7 重连恢复（ActivateSession 重绑 / TransferSubscriptions / Republish 循环） | `examples/live_recover_67` + `scripts/run_recover_67_harness.py`（`OPCUA_RECOVERY_FIXTURE=1`） | 受控 asyncua 1.1.8 真实栈：两次真实断链（未读 Publish 留下待重传序号）。A 路径：新连接 ActivateSession 重绑成功（`PHASE2_REACTIVATED_SESSION status=00000000`）→ Republish 取回 79.5 → `Bad_MessageNotAvailable`（0x807b0000）→ Publish 续传 80.5。B 路径：会话过期后 ActivateSession 回 `ServiceFault Bad_SessionIdInvalid`（0x80250000）→ 新建会话 → TransferSubscriptions 迁移（`available=[1,3,4]`，未知 id 0x80280000）→ Republish 取回 81.5 → Publish 续传 82.5 → 删除订阅/关会话（`docs/evidence/2026-12-30-recover-67/`）；0.11.1 Phase 4：同会话自迁 `Bad_NothingToDo`（0x800f0000）、不可迁移订阅 `Bad_SubscriptionIdInvalid`（0x80280000）→ CreateSubscription → CreateMonitoredItems → Publish 收到 83.5、`sendInitialValues=true` 无排队值重复 84.5（seq 3）/有排队值发 85.5（seq 4），服务端日志记录拒绝/回退创建/PublishResult/sendInitialValues（`docs/evidence/2026-12-31-recover-67-branches/`） |
| TranslateBrowsePathsToNodeIds（§5.8.4，TypeId 554/557） | `examples/live_translate_browse_paths` + `scripts/run_translate_harness.py` | 受控 asyncua 1.1.8 真实栈（`PagedViewService` 委托 stock `ViewService`）：一条 TypeId 554 请求三条 BrowsePath——`Objects --Organizes--> Demo --HasComponent--> Temperature` 解析为 `ns=2;s=Demo.Temperature`（remainingPathIndex=0xFFFFFFFF）；`NoSuchNode` 回 `Bad_NoMatch`（0x806f0000）；未知起始节点回 `Bad_NodeIdInvalid`（0x80330000）；服务端日志三条解析（`docs/evidence/2026-12-31-translate-browse-paths/`） |
| 通知队列溢出与重排队列溢出转 FailBack | `examples/live_queue_overflow` + `scripts/run_queue_overflow_harness.py` | 受控 asyncua 1.1.8 真实栈：`queueSize=1` 在 800 ms 发布间隔内连写 4 次只保留最新值 30.4、Status Good 且 Overflow 位 0、通知序号 1→2 delta=+1、tracker Accepted；两次 150 ms socket 超时在 `Requeue` 容量 1 下第二次溢出转 FailBack（`failed_back=1`、返回 `clientcore: requeue queue full`），已入队条目标签/body 不变，迟到 keep-alive 消费后通道可用（`docs/evidence/2026-12-18-queue-overflow/`）；0.10.12 扩展示例 Phase 3 与 `OPCUA_QUEUE_OVERFLOW=1`：同订阅 handle=1（queueSize=1）与 handle=2（queueSize=2、discardOldest=true）各连写 4 次，服务端日志记录 mid=112 净丢弃 3 次全 bit 0、mid=113 丢弃 2 次全 bit 1，客户端打印 `value=40.4 overflow_bit=0 dropped=3` 与 `value=40.3/40.4 overflow_bit=1 dropped=2`，150 ms 真实读超时进入 FailBack（`failed_back=1`），消费迟到响应后再写 41.5 恢复（`overflow_bit=0`）；`docs/evidence/2026-12-19-queue-overflow/`；0.10.13 扩展示例 Phase 4：同一次 4 写连发对比 `discardOldest=true`（保留 50.3/50.4 且带 bit 7）与 `discardOldest=false`（保留 50.1 并用 50.4 带 bit 7 替换队尾），再写 51.5 三个监控项恢复（`docs/evidence/2026-12-19-discard-oldest/`） |
| 传输层边界 | `scripts/run_socket_edge_harness.py` + `examples/live_socket_edge` | 连接 deadline 超时、握手期对端关闭、半帧截断（本地桩，不协商安全策略、不回复 OPN） |
| 第二实现 node-opcua 交叉验证 | `examples/live_crosscheck` + `scripts/node-opcua/run_node_opcua_server.mjs`（npm `node-opcua@2.191.0`） | Browse `Objects/Demo/Temperature`、Good、基线读取、Write 25.75、回读 25.75、CloseSession；客户端输出 `Cross-check PASS`；0.10.9 起同一示例也跑通 `[crosscheck-sub]` 批量 Read 与订阅闭环 |
| open62541 订阅链路与多节点批量 Read | `examples/live_crosscheck` + `scripts/open62541/demo_server.c`（真实 open62541 v1.3.19，端口 4842） | CreateSubscription → CreateMonitoredItems（`Demo.Temperature`，50 ms/QueueSize 1）→ 写 26.25 触发 DataChange（client_handle=1 value=26.25）→ DeleteMonitoredItems → DeleteSubscriptions 全部 Good；同一 ReadRequest 批量读 Demo.Temperature/Demo.Pressure/Demo.Humidity = 25.75/101.3/45.0；`[crosscheck-sub]` 逐行 PASS（`docs/evidence/2026-12-18-open62541-subscription/`） |
| 真实链路坏 StatusCode | `examples/live_badcode` + `scripts/run_read_write_badcode_harness.py` | 读不存在节点 `ns=2;s=Does.Not.Exist` → BadNodeIdUnknown `0x80340000`，之后会话复用仍 Good；写只读变量 `Demo.Pressure` → BadUserAccessDenied `0x801F0000`，逐节点结果保序；删未知 subscription id 999999 → BadSubscriptionIdInvalid `0x80280000`，坏码保留在结果数组 |
| 多块 SecureConversation 拆分（请求方向） | `examples/live_chunk` + `scripts/run_chunking_harness.py` | 写 `ns=2;s=Demo.Greeting` 400 字节 ASCII String，显式 24 字节覆盖阈值下出站拆 20 块（19 `C` + 1 `F`），同 RequestId、序号连续；asyncua 重组落值后回读逐字节一致。本机协商阈值实测 65511 服务字节（默认回落帧 65535 − 24 头开销）；走协商默认阈值时 400 字节正文单块即可容纳，不再拆块。2026-12-08 本机 PASS，日志 `docs/evidence/2026-12-08-chunking-local/01-live_chunk.log` |
| 多块 SecureConversation 重组（响应方向） | `examples/live_inbound_chunk` + `scripts/run_inbound_chunking_harness.py` | HEL 本端声明的 `ReceiveBufferSize` 是对端出站块上限的来源（服务端据此拆响应）；Read `ns=2;s=Demo.LargeText` 2500 字节 String，双缓冲档对照：300 拆 10 块（9 `C` + 1 `F`），帧字节 300×9 + 102，序号 6–15；1024 拆 3 块（2 `C` + 1 `F`），帧字节 1024/1024/586，序号 4–6；客户端按序聚合、校验 RequestId 一致与序号连续，两档重组解码值均逐字节一致。本端出站协商阈值实测 65511 服务字节。2026-12-08 本机 PASS，日志 `docs/evidence/2026-12-08-chunking-local/02-live_inbound_chunk.log`。`A` 中止块：asyncua 与 node-opcua 2.191.0 两个主流独立实现本机探测均不主动发送，接收侧解析/清空能力仅单测覆盖，真实 A 块链路触发源仍缺；探测记录见 `docs/evidence/2026-12-08-chunking-local/03-nodeopcua-abort-probe.log` |

CI：`protocol-matrix` 在 Ubuntu 与 Windows 跑格式、零警告检查、构建与四后端测试；
`live-interop` 在 Ubuntu 串行跑 `live_read`、BuiltInType 逐族、重连、重放、订阅生命周期、坏码、
KeepAlive 存活、纯静默 Publish 耗尽/取消、通知队列溢出与重排队列溢出转 FailBack、队列溢出 InfoBits 与 FailBack 恢复（step `Queue overflow InfoBits and FailBack recovery`，含 0.10.13 `discardOldest=false` Phase 4）、分桶队列/FailBack、Republish 重取与两个错误码区分（step `Republish retransmission against asyncua`）、§6.7 重连恢复（step `Re-establishing connections §6.7 (ActivateSession re-assign, TransferSubscriptions, Republish loop)`，0.11.0/0.11.1 Phase 4 回退分支）、TranslateBrowsePathsToNodeIds（step `TranslateBrowsePathsToNodeIds against asyncua`，0.12.0）、出站拆分与入站重组多块分块以及
UA-TCP 桩负向场景（复用 `127.0.0.1:4840`，串行执行避开端口冲突）；`open62541` job 的 cross-check step 另逐行 grep 7 条 `[crosscheck-sub]` 断言。
**该 job 已在 GitHub runner 实跑通过**：2026-12-15 取证 run `#85 @ a9de4ac` 五个作业全 success；
2026-12-09 核实 run `48332788552` @ `d33f941` 的 `live OPC UA …` job 全部 17 个 step success，
八条链路 step 逐条 success；更早 run `48314408182` @ `15c9860`、run `48312027320` @ `bd109cf` 同样 success（历史记录）。

### GitHub runner 实跑记录（2026-12-15 更新；历史行保留）

| run | 提交 | live-interop job | 说明 |
|---|---|---|---|
| `#85` | `a9de4ac`（`v0.7.9` 发布提交） | success（五作业全绿） | 2026-12-15 取证：`protocol matrix`（ubuntu/windows）、`release metadata`、`live OPC UA …`、`open62541 third-implementation cross-check` 均 success |
| `#86` | `a2d88a7`（`v0.8.0` 发布提交） | success（五作业全绿） | 2026-12-16 核实（GitHub API run id `49502298057`）：0.8.0 发布提交同样五个作业 success；GitHub Release `v0.8.0` 已创建 |
| `48775457973` | `74101e2`（`v0.5.0` 标签提交） | success（17/17 step） | 与上一行同一工作流，含 `release metadata` 作业，即 `scripts/check-release.ps1` 在该提交上实跑通过 |
| `48774662326` | `47cb104`（0.5.0 功能提交） | success（17/17 step） | 五个作业均 success：`protocol matrix`（ubuntu/windows）、`release metadata`、`open62541 third-implementation cross-check`、`live OPC UA …`；2026-12-11 经 GitHub API 核实 conclusion=success |
| `48332788552` | `d33f941` | success（17/17 step） | 八条链路 step 逐条 success：live_read、重连、重放、订阅生命周期、坏码、出站多块拆分、入站多块重组、KeepAlive 存活 |
| `48314408182` | `15c9860` | success | 同上一组链路 |
| `48312027320` | `bd109cf`（v0.4.0 发布提交） | success | 同上一组链路 |

### 本机等价复跑记录（2026-12-08，历史记录）

六条链路于 2026-12-08 在本机按 CI 等价命令串行复跑，原始输出与墙钟耗时存于
`docs/evidence/2026-12-08-live-interop-local/`：`live_read` 1371 ms、重连 12896 ms、
重放 11673 ms、订阅生命周期 5820 ms、坏码 4146 ms、KeepAlive 存活 12290 ms，合计约
48196 ms，六条均 PASS。该记录是**本机等价复跑**，现已被上表的 runner 实跑覆盖，保留作对照。
重连耗尽 / 取消路径与纯静默（链路保持打开但服务器不应答 Publish）已由 2026-12-15 的
`examples/live_silent_publish` + `scripts/run_silent_publish_harness.py` 在受控 asyncua 夹具上以真实时钟复现
（`docs/evidence/2026-12-15-silent-publish-liveness/`）。

### 第二实现状态

- **node-opcua 2.191.0**：本机 Node `v22.23.2`、npm `10.9.8`，已安装并执行。复现命令：
  `cd scripts/node-opcua && npm install node-opcua@2.191.0 --no-audit --no-fund && node run_node_opcua_server.mjs`
  （服务器默认 `opc.tcp://127.0.0.1:4841`，`OPCUA_PORT`/`OPCUA_HOST` 可覆盖）；`node_modules/` 已在 `.gitignore`，不入库。
  MoonBit 客户端对该栈跑通 Browse → Read → Write → 回读 → CloseSession；其源码未被复制进本仓库。
- **open62541**：`v1.3.19`（MPL-2.0），端点 `opc.tcp://127.0.0.1:4842`，None 策略、匿名。
  **已在公开 CI 实跑通过**：GitHub Actions 作业 `open62541 third-implementation cross-check`
  在 ubuntu runner 上按 `scripts/open62541/build_and_run.sh` 从源码 amalgamation 构建，
  启动本仓自写的最小 oracle `scripts/open62541/demo_server.c`（节点集与 node-opcua oracle 对齐），
  客户端 `moon run examples/live_crosscheck --target native 127.0.0.1 4842` 跑通
  Browse → Read 23.5 → Write 25.75 → 回读 25.75 → CloseSession，五个断言全部命中。
  首次全绿 run `48308550400` @ `e4fe801`，日志作为 artifact `open62541-crosscheck-log` 上传。
  开发机此前无 cmake/MSVC `cl`，未跑脚本路径；2026-12-17 起本机用 VS 2022 BuildTools 的 `cl.exe`
  （MSVC 19.44.35229）+ 便携 CMake 3.31.6 在 ASCII 工作目录 `C:\o62541work` 从同 tag 源码构建
  amalgamation 并运行同一个 `demo_server.c`（仓库路径含非 ASCII 字符时 MSVC `link.exe` 写 PDB 报
  `LNK1201`），复现 BrowseNext 过期/非法游标安全失败，证据见
  `docs/evidence/2026-12-17-browse-next-stale-cp/`；公开 CI 路径仍可按 `scripts/open62541/build_and_run.sh` 复跑。
  `docker/Dockerfile` 走的是 open62541 自带示例服务器，节点集与断言不一致，仍属未执行的备用材料。
  其源码未被复制进本仓库。
- **asyncua**：`1.1.8`，作为受控互操作服务器之一；其源码未被复制进本仓库。
