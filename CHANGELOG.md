# Changelog

## [0.12.0] - 2026-12-31

### 扩展封闭服务集合：OPC 10000-4 §5.8.4 TranslateBrowsePathsToNodeIds（TypeId 554/557）

- 封闭服务集合从 15 项扩为 16 项：新增 `TranslateBrowsePathsToNodeIds`（TypeId 554/557），同步 `CONFORMANCE.md` §3/§4.5/§7/§8/§9、`README.md`/`README_EN.md` 服务集合、`DELIVERY.md`、`docs/ACCEPTANCE.md`、`docs/ROADMAP.md` 与 `CONTRIBUTION.md`。
- `services/translate_browse_paths.mbt`（新增）：`RelativePathElement`（`reference_type_id`、`is_inverse`、`include_subtypes`、`target_name`）、`RelativePath`、`BrowsePath`（`starting_node`、`relative_path`）、`BrowsePathTarget`（`target_id` ExpandedNodeId、`remaining_path_index` UInt32）、`BrowsePathResult`（`status_code`、`targets`）、`TranslateBrowsePathsToNodeIdsRequest`（`::new` 按 §5.8.4 Table 40/42 与 §7.30 校验：至少 1 条 browse path、relativePath elements 非空、每个 targetName 非 null 且命名空间索引在 UInt16、100000 上限；null `referenceTypeId` 合法表示包含全部 References）、`TranslateBrowsePathsToNodeIdsResponse`（`response_header`、`results`、`diagnostics`）；`encode_translate_browse_paths_to_node_ids_request`/`decode_translate_browse_paths_to_node_ids_request`（TypeId 554）、`decode_translate_browse_paths_to_node_ids_response`（TypeId 557，逐结果 StatusCode 与 Targets 原样保留、ExpandedNodeId/remainingPathIndex 解码、诊断数组解码）与 `encode_translate_browse_paths_to_node_ids_response`（确定性夹具编码器）；错误文本沿用既有精确风格（如 `services: TranslateBrowsePathsToNodeIds relative path must not be empty`、`services: TranslateBrowsePaths Boolean must be 0 or 1`、`services: null or oversized TranslateBrowsePaths results array`）；`services/pkg.generated.mbti` 由 `moon check` 自动更新。
- `services/translate_browse_paths_wbtest.mbt`（新增 6 项白盒）：请求 TypeId 554 编码与编解码往返；空 BrowsePaths/空 elements/null targetName/越界命名空间拒绝与 null ReferenceTypeId 接受；请求截断/空数组/畸形 Boolean 精确错误文本；响应编码往返与 `Bad_NodeIdUnknown`（0x80340000）/`Bad_NoMatch`（0x806F0000）/`Bad_BrowseNameInvalid`（0x80600000）逐结果保真（含远端 ExpandedNodeId 字段与 DiagnosticInfo 往返）；响应错误 TypeId/截断/空数组/超限错误文本；Browse/BrowseNext TypeId 不回归。四后端测试数变为 native 273、js/wasm/wasm-gc 各 269。
- `scripts/run_test_server.py`（增量，默认行为不变）：受控 asyncua 1.1.8 栈的 `PagedViewService` 补 `translate_browsepaths_to_nodeids` 委托 stock `ViewService.translate_browsepaths_to_nodeids`（此前 wrapper 缺该方法把请求错回 `BadInternalError`；不是 UA-TCP 桩，解析逻辑仍是 asyncua 原生实现）；新增 `OPCUA_TRANSLATE_TRACE=1` 时打印 `translate fixture: starting=... elements=... status=... targets=[...]` 追踪日志。
- 新增 `examples/live_translate_browse_paths` + `scripts/run_translate_harness.py`：在受控 asyncua 1.1.8 真实栈上发送一条 TypeId 554 请求三条 BrowsePath——`Objects --Organizes--> Demo --HasComponent--> Temperature` 解析为 `ns=2;s=Demo.Temperature`（`remainingPathIndex=4294967295`）；`NoSuchNode` 返回逐结果 `Bad_NoMatch`（0x806f0000，targets=[]）；未知起始节点 `Missing.Start` 返回逐结果 `Bad_NodeIdInvalid`（0x80330000，asyncua 1.1.8 对该服务未知起始节点的实际返回码）；服务端日志记录三条解析结果。CI `live-interop` 新增 step `TranslateBrowsePathsToNodeIds against asyncua` 逐行 grep 六条标记。
- 证据 `docs/evidence/2026-12-31-translate-browse-paths/`（`01-harness.log`、`02-server.log`、`README.md`）：按 OPC 10000-4 §5.8.4/§7.30 记录规范依据、实现/白盒、真实链路与边界。
- 文档与版本常量：`moon.mod` 0.12.0；`CHANGELOG.md` 新增本段；`README.md`/`README_EN.md`/`DELIVERY.md` 安装锚点与最新发布段、服务集合 16 项、测试数与 CI 列表；`CONFORMANCE.md` 版本头 0.12.0、§3 封闭服务集合 16 项、§4.5 新增 TranslateBrowsePathsToNodeIds 行、§7 限额、§8 说明、§9 移除该项、附录证据表与 CI 说明；`docs/ACCEPTANCE.md` 0.12.0 / 182 提交 / 273/269 测试与口径；`docs/ROADMAP.md` 新行与发布行 0.12.0；`CONTRIBUTION.md` 测试数与服务覆盖；`scripts/verify_acceptance.ps1` 常量（182 提交 / `v0.12.0` / 0.12.0 / 273 / 269×3）。
- 边界：仅 asyncua 1.1.8 一栈验证该服务；`Bad_NodeIdUnknown`（0x80340000）/`Bad_BrowseNameInvalid`（0x80600000）逐结果保真与远端目标（namespace URI/server index、`remainingPathIndex != 0xFFFFFFFF`）/`Uncertain_ReferenceOutOfServer` 仅白盒夹具覆盖，未在真实对端构造；空 browsePaths/空 elements/缺失 targetName 由客户端本地精确拒绝；未修改既有测试/证据/断言，未验证 node-opcua/open62541 的该服务；申报书/参赛材料按用户口径不更新。

## [0.11.3] - 2026-12-31

### 文档修正（不改库源码 / 公开 API / 示例 / 脚本 / 夹具 / 测试 / 证据 / 断言）

- 修正 `docs/ACCEPTANCE.md` 残留的「0.11.1 的门禁与发布自检结果」为当前版本口径。
- 补回 `CHANGELOG.md` 的 `[0.11.2]` 段与 `[0.11.1]` 标题之间缺失的空行。
- 版本锚点同步 0.11.3：`moon.mod`、`README.md` / `README_EN.md`、`DELIVERY.md`、`CONFORMANCE.md`、`docs/ROADMAP.md`、`docs/ACCEPTANCE.md`（180→181 提交 / tag `v0.11.3`）、`scripts/verify_acceptance.ps1` 常量。
- 复核：库源码、公开 API、示例、夹具、测试（native 267 / js·wasm·wasm-gc 各 263）与证据均未改动；CI 断言未改动；申报书/参赛材料不改动。

## [0.11.2] - 2026-12-31

### 文档口径修正（不改库源码 / 公开 API / 示例 / 脚本 / 夹具 / 测试 / 证据 / 断言）

- CONFORMANCE.md §4.5 TransferSubscriptions 行：删除 0.11.0 遗留的 `sendInitialValues=true` 只记录不重发、Bad_NothingToDo 未断言旧句（与 0.11.1 Phase 4 已构造并断言自相矛盾）；将 0.11.1 Phase 4 证据文本并入证据列；修正 §4.5/§4.6 两行因误插多出一列（由 8 个 `|` 恢复为 6 列 7 个 `|`）。
- CONFORMANCE.md §4.5 DataChangeFilter 行：转义单元格内 `|Δ|` 为 `\|Δ\|`（修复该行被未转义管道拆成 13 列的历史格式问题）。
- 版本常量同步 0.11.2：`moon.mod`、`README.md` / `README_EN.md` 安装锚点与最新发布段（0.11.1 段改为 `moon view` 指定 0.11.1）、`DELIVERY.md`、`docs/ROADMAP.md`、`docs/ACCEPTANCE.md`（180 提交 / tag `v0.11.2` / 申报书引用说明更新为 2026-12-31 已同步 0.11.1 口径）、`scripts/verify_acceptance.ps1`。
- 复核：库源码、公开 API、示例、夹具、测试（native 267 / js·wasm·wasm-gc 各 263）与证据均未改动；CI 断言未改动。

## [0.11.1] - 2026-12-31

### §6.7 / §5.14.7 回退分支真实链路（TransferSubscriptions 边界）

- `scripts/run_test_server.py`（`OPCUA_RECOVERY_FIXTURE=1` 受控夹具，真实 asyncua 1.1.8 栈与真实 `InternalSubscription`/`MonitoredItemData` 状态，不是 UA-TCP 桩）：新增 `OPCUA_RECOVERY_SEND_INITIAL_VALUES=1` 与 `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0` 两个受控开关。前者按 OPC 10000-4 §5.14.7 Table 94 在成功迁移且 `sendInitialValues=true` 时对 Reporting 数据监控项实现「无排队值则把最后已发值放入待发队列（下一次 Publish 重复该值）；有排队值则保留队列（下一次 Publish 发队列下一值）」，并输出 `recovery fixture: sendInitialValues subscription=... initial_values=... queued_preserved=...`；后者把一个真实存在但属另一会话的订阅（`RevisedPublishingInterval=777.0`）在跨会话迁移时拒绝为逐结果 `Bad_SubscriptionIdInvalid`（0x80280000）并输出 `recovery fixture: TransferSubscriptions refusal ...`；同时在恢复夹具下为 `CreateSubscription`、`CreateMonitoredItems`、`PublishResult` 增加观测日志，服务端日志可核对回退创建与新值。既有 Phase 1–3 行为与断言不变。
- `examples/live_recover_67`：新增 Phase 4（既有 Phase 1–3 断言未改动）：同会话自迁 `TransferSubscriptions` 断言 `Bad_NothingToDo`（0x800F0000，§5.14.7.4 Table 96「returned if the Subscription is already owned by the Session used to call TransferSubscription」）；存在但不可迁移的跨会话订阅返回 `Bad_SubscriptionIdInvalid`（0x80280000）后按 §6.7「If TransferSubscriptions fails, the Client needs to create a new Subscription」执行 CreateSubscription → CreateMonitoredItems → 写入 83.5 → Publish 收到新值（初值 82.5 为 seq 1，新值 83.5 为 seq 2）；`sendInitialValues=true` 无排队值时重复最后已发值 84.5（seq 3），有排队值时发送排队中的下一值 85.5（seq 4）；打印 `PHASE4_*` 断言标记。
- `scripts/run_recover_67_harness.py`：服务端环境新增两个夹具开关；解析并断言 Phase 4 全部客户端标记，并核对服务端日志中的 `status=800f0000` 自迁、`TransferSubscriptions refusal` 与 `status=80280000`、回退 `CreateSubscription`/`CreateMonitoredItems`/`PublishResult items=[(1, 83.5)]`、两条 `sendInitialValues` 记录（`initial_values=[(1, 84.5)] queued_preserved=[]` 与 `initial_values=[] queued_preserved=[...]`）以及 `PublishResult` seq=3 84.5 / seq=4 85.5；失败非零退出。
- CI：`Re-establishing connections §6.7 (ActivateSession re-assign, TransferSubscriptions, Republish loop)` step 断言由 16 条增至 27 条（追加 11 条 `PHASE4_*` 标记前缀）。
- 证据：新增 `docs/evidence/2026-12-31-recover-67-branches/{01-harness.log,02-server.log,README.md}`，记录 Phase 1–4 完整输出与服务端夹具日志；说明夹具边界（stock asyncua 无 TransferSubscriptions，状态码/重发由受控夹具补齐；不可迁移订阅以 PublishingInterval=777.0 约定标记；`sendInitialValues=false` 未单独构造；仅 asyncua 1.1.8 一栈）。
- 库源码、公开 API、白盒测试与四后端测试数未变（native 267、js/wasm/wasm-gc 各 263）；文档同步：CONFORMANCE 版本头 0.11.1、新增叙述段、§4.5 TransferSubscriptions 行与 §4.6 断线恢复行边界/证据更新、§8 与附录、CI 说明；README / README_EN / DELIVERY / CONTRIBUTION / ROADMAP / docs/ACCEPTANCE 与 `scripts/verify_acceptance.ps1` 常量（179 提交 / `v0.11.1` / 0.11.1；测试数不变）；`moon.mod` 0.11.1。

## [0.11.0] - 2026-12-30

### 重连恢复（OPC 10000-4 §6.7）：TransferSubscriptions（TypeId 841/844）与 ActivateSession 会话重绑

- 背景：12 月黑客松报名初审第五次驳回要求 `moon-opcua-client` 的终态不能排除订阅断线恢复的标准行为——封闭服务集合缺 `Republish`（0.10.11 起已实现）与 `TransferSubscriptions`，且原恢复示例 `live_reconnect`/`live_liveness` 是重建 SecureChannel、Session、订阅与监控项，不是 Part 4 §6.7 规定的恢复流程。本版补齐标准服务与 §6.7 两段流程，并把两者写进终态范围（§3 服务集合）。
- `services/subscription.mbt`：新增 `TransferResult`（`status_code`、`available_sequence_numbers`）、`TransferSubscriptionsRequest`（`request_header`、`subscription_ids`、`send_initial_values`）与 `TransferSubscriptionsResponse`（响应头、`results`、`diagnostics`）；`TransferSubscriptionsRequest::new` 要求至少一个订阅 id 且全部非负；`encode_transfer_subscriptions_request`（TypeId 841）、`decode_transfer_subscriptions_response`（TypeId 844，逐结果状态码原样保留）、响应夹具编码器 `encode_transfer_subscriptions_response`；新增 2 项白盒测试（请求 TypeId 841 与参数校验、响应往返含 `Bad_SubscriptionIdInvalid` 0x80280000 与 available 列表）。
- `clientcore/session.mbt`：新增 `ClientSession::begin_reactivation(request_handle, timeout_hint, policy_id, timestamp~=0L)`——在 `Active` 相位保留现有会话令牌与鉴权上下文，转入 `ActivatePending` 并记录预期响应句柄，用于 §6.7“新 SecureChannel 上以原会话令牌调 ActivateSession”；被拒后调用方按 `reset()` → 新建会话处理。新增 1 项白盒测试（重激活成功、被拒后 `fail_activation` 复位、`reset()` 后再建会话）。
- `scripts/run_test_server.py`：新增受控夹具 `OPCUA_RECOVERY_FIXTURE=1`（仍是真实 asyncua 1.1.8 栈与真实 `InternalSession`/`InternalSubscription`/`_not_acknowledged_results`，不是 UA-TCP 桩）：① 覆盖 `UaProcessor.close`，连接断开时不删除会话与订阅，只记录失联时间；② 拦截 `ActivateSession`：新连接携带旧会话令牌时把该会话重绑到新连接并重绑其实时订阅的 Publish 回调（`recovery fixture: ActivateSession re-assigns ...`）；失联超过 `OPCUA_RECOVERY_SESSION_TIMEOUT_MS`（默认 2000）或已关闭的会话视为过期，交给 asyncua 原生路径返回 `ServiceFault Bad_SessionIdInvalid`（0x80250000）；③ 处理 `TransferSubscriptionsRequest`（TypeId 861→844）：未知订阅回 `Bad_SubscriptionIdInvalid`（0x80280000），同一会话的订阅回 `Bad_NothingToDo`，否则把真实订阅的 `session_id` 改为调用方会话并重绑回调、返回 `availableSequenceNumbers = list(_not_acknowledged_results.keys())`，打印 `recovery fixture: TransferSubscriptions ...`。`sendInitialValues` 只记录日志，不按键值重发当前值（asyncua 无该路径，属明确边界）。
- 新增真实链路 `examples/live_recover_67` + `scripts/run_recover_67_harness.py`（CI `live-interop` 新增 step `Re-establishing connections §6.7 (ActivateSession re-assign, TransferSubscriptions, Republish loop)`，逐行 grep 16 条断言）：Phase 1 建会话、订阅、监控项、写 78.5 → Publish 得序号 1；再写 79.5 并发出 Publish 但不读应答后 `close()` 断开 TCP（序号 2 留在服务端重传队列，`PHASE1_LINK_LOST pending_sequence=2`）。Phase 2 新连接 + 新 SecureChannel 以原令牌 `ActivateSession` 返回 Good（`PHASE2_REACTIVATED_SESSION status=00000000`，未重建会话与订阅）；`Republish` 从下一期望序号 2 循环取回 79.5（`REPUBLISH_LOOP sequence=2 value=79.5 status=00000000`），下一序号返回 `Bad_MessageNotAvailable`（0x807b0000，`REPUBLISH_LOOP_STOP after_sequence=3`）；写 80.5 后同一订阅 Publish 收到序号 3（`PHASE2_PUBLISH_RESUMED sequence=3 value=80.5`）。再写 81.5 + 未读 Publish + 断链（`pending_sequence=4`），等待 2600 ms 超过会话过期窗。Phase 3 新连接上 `ActivateSession` 被拒为 `ServiceFault Bad_SessionIdInvalid`（`PHASE3_ACTIVATE_REJECTED status=80250000`）——§6.7 规定只有 ActivateSession 失败才新建会话；`session.reset()` 后 CreateSession+ActivateSession（`PHASE3_NEW_SESSION_CREATED`）；`TransferSubscriptions([sub_id], true)` 返回 `status=00000000 available=[1,3,4] holds_pending=true`（asyncua 未确认重传队列键集合：客户端未携带 Acknowledgement，故含此前已投递的 1、3 与待取回的 4）；未知 id `sub_id+9000` 返回 `Bad_SubscriptionIdInvalid`（`TRANSFER_UNKNOWN_SUBSCRIPTION status=80280000`）；在新会话上 `Republish` 取回序号 4 的 81.5、下一序号回 0x807b0000（`REPUBLISH_LOOP_PHASE3 sequence=4` / `..._STOP after_sequence=5`）；写 82.5 后 Publish 收到序号 5（`PHASE3_PUBLISH_RESUMED sequence=5 value=82.5`），即被迁移的订阅与监控项继续投递；`DeleteSubscriptions` 与 `CloseSession` 正常（`SUBSCRIPTION_DELETED`、`recover 6.7: PASS`）。服务端日志同时记录两次断链保留、会话重绑、过期拒绝、两次 Republish 重传与两条 TransferSubscriptions（可用序号与 80280000）。
- 测试计数：新增 3 项白盒，四后端 native 267 / js 263 / wasm 263 / wasm-gc 263（2026-12-30 本机实测，失败 0）。
- 文档：`CONFORMANCE.md` 版本头 0.11.0、新增叙述段、§3 封闭服务集合加入 `Republish` 与 `TransferSubscriptions`、§4.4/§4.5/§4.6 对应行更新与新增 TransferSubscriptions 行、§8 说明与附录、CI 说明；`docs/evidence/2026-12-30-recover-67/{01-harness.log,02-server.log,README.md}`；README / README_EN / DELIVERY / CONTRIBUTION / ROADMAP / ACCEPTANCE 与 `scripts/verify_acceptance.ps1` 常量同步；`moon.mod` 0.11.0。
- 边界：`sendInitialValues=true` 只按 asyncua 真实重传队列返回 availableSequenceNumbers，未重发当前值（夹具记录不做）；stock asyncua 1.1.8 断链会关闭会话、`activate_session` 拒绝已激活会话、`transfer_subscriptions` 为 `NotImplementedError`，这些标准行为由受控夹具补齐，不声称 stock asyncua 原生具备；未验证 node-opcua 与 open62541 的 TransferSubscriptions；§6.7 的“ActivateSession 成功但 TransferSubscriptions 仍失败 → 新建订阅”分支未单独构造（未知 id 只验证了 80280000 返回码，未走新建订阅）；旧示例 `live_reconnect`/`live_liveness` 保留为“重建会话”的对照路径，不再作为 §6.7 恢复证据。

## [0.10.13] - 2026-12-19

### 维护清单五项收口：错误码区分、入站序号计数与 discardOldest=false

- ② 入站序号严格序：`securechannel/sequence.mbt` 新增 `SequenceState::rejected_inbound_count`（被拒的重复/倒退/跳号/越界入站序号在不推进基线的情况下计数，`reset()` 清零），`clientcore/handshake.mbt` 暴露 `ClientHandshake::rejected_inbound_count`；新增 1 项白盒测试。`examples/live_stub_guard inbound-sequence` + `scripts/run_ua_stub_harness.py` 在真实 UA-TCP 桩帧上断言 `Sequence guard: rejected inbound count=2 PASS`（基线/接受帧不增加计数），CI `Negative-path UA-TCP stub scenarios` step 追加该行 grep。回绕规则仍为非零 UInt32（0xFFFFFFFF→1），既有白盒与重组测试保持。
- ③ Republish 错误码区分：`scripts/run_test_server.py` 新增受控夹具 `OPCUA_REPUBLISH_ERRORS=1`（真实 asyncua 1.1.8 栈，不是 UA-TCP 桩）：保留 asyncua 真实订阅与 `_not_acknowledged_results` 重传队列（仍持有的序号走原生 `republish` 并 `pop`），仅在订阅 id 未知或序号已不可取时在真实 TypeId 835 响应上按 OPC 10000-4 §5.14.6 置 `Bad_MessageNotAvailable`（0x807B0000）或 `Bad_SubscriptionIdInvalid`（0x80280000）并打印 `republish-errors fixture:` 日志。`examples/live_republish` 断言重复取已投递序号与取未发送序号 901 均为 0x807b0000、未知订阅 id 为 0x80280000、两者不相等且 NotificationMessage 为空；`scripts/run_republish_harness.py` 解析状态码并核对服务端日志两个夹具码；新增 1 项白盒测试（解码器保留两个坏码且互不混淆）；CONFORMANCE §4.5 Republish 行升为 Supported，证据 `docs/evidence/2026-12-19-republish-errors/`。
- ④ 分块重组边界：`securechannel/conversation_wbtest.mbt` 新增“仅 C 续块而无 F 终块被拒（不把半消息交给上层）且 A 中止块不可重组”白盒；`uatcp/chunk_assembler_test.mbt` 新增“reset 丢弃挂起半消息、下一消息仅含自身字节”白盒；通知序号断裂继续由 `NotificationTracker::record` 的 `SkippedAhead`/`Stale` 与 UA-TCP 桩断言覆盖（未改既有期望）。
- ⑤ `discardOldest=false` 真实链路：`examples/live_queue_overflow` 新增 Phase 4：同一订阅新增 handle=3（`queueSize=2`、`discardOldest=false`），同一 4 写连发（50.1–50.4）下 handle=2（`discardOldest=true`）保留 50.3/50.4（均带 bit 7），handle=3 保留最旧 50.1（bit 0）并以带 bit 7 的 50.4 替换队尾；再写 51.5 后 handle=1/2/3 各收到 1 条 `overflow_bit=0` 通知；`scripts/run_queue_overflow_harness.py` 与 CI step 增加 Phase 4 断言并核对服务端日志 `discard_oldest=False` 的 `mid=114 dropped=1/2 overflow_bit=1 value=50.3/50.4`，证据 `docs/evidence/2026-12-19-discard-oldest/`。
- ① BrowseNext：既有实现已覆盖（open62541 真实 oracle 5 页分页、分页/全量集合按 NodeId+ReferenceType 键控一致、已释放/篡改游标返回 `BadContinuationPointInvalid` 0x804A0000、会话游标池耗尽返回 `BadNoContinuationPoints` 0x804B0000、请求侧 CP 数组/单游标上限、CP 超 65535 字节/空 CP/无待续 CP 精确错误），本轮未改代码，§4.5 该行仍按 Partial 记录（open62541 无 CP TTL，超时过期仅单测）。
- 测试计数：新增 4 项白盒，四后端 native 264 / js 260 / wasm 260 / wasm-gc 260（2026-12-19 本机实测）。
- 文档：CONFORMANCE 版本头 0.10.13、新增叙述段、§4.2/§4.3/§4.5/§4.6/§8/附录与 CI 说明同步；docs/ACCEPTANCE.md「通知队列溢出口径」补 `discardOldest=false` 取证说明并更新提交数/版本/测试数；docs/ROADMAP.md 对应行与发布行；README / README_EN / DELIVERY / CONTRIBUTION 锚点、版本段与测试数；`moon.mod` 0.10.13；`scripts/verify_acceptance.ps1` 常量（177 提交 / `v0.10.13` / 0.10.13 / 264 / 260×3）。

## [0.10.12] - 2026-12-19

### 通知队列溢出 InfoBits、FailBack 与恢复真实链路

- `scripts/run_test_server.py`：新增 `OPCUA_QUEUE_OVERFLOW=1` 受控夹具（仍是真实 asyncua 1.1.8 栈，不是 UA-TCP 桩）：在真实 monitored-item enqueue 路径前检查真实队列是否已满、累计每条监控项丢弃数（来自真实 `pop(0)`）、按 OPC 10000-4 §5.13.1.5 / §7.21 Table 140 / §7.38 Table 177 给新的 DataValue StatusCode 置 InfoBits bit 7（0x80）——`queueSize > 1` 才置位、`queueSize = 1` 保持 0；`discardOldest=false` 时替换队尾；每次溢出打印 `queue-overflow fixture: ...` 日志。
- `examples/live_queue_overflow`：新增 Phase 3（原有 Phase 1/2 与输出未改）：handle=2 的监控项（`queueSize=2`、`discardOldest=true`、采样 50 ms）与已有 handle=1（`queueSize=1`）在一次 800 ms 发布间隔内各连写 40.1/40.2/40.3/40.4（10 ms 间隔）；随后 150 ms 真实 socket 读超时使 `PendingPublishRegistry`（FailBack、容量 1）进入 `FailedBack`（`failed_back=1`、pending=0、requeue_pending=0、requeued=0）；消费迟到的 PublishResponse（服务端消费一次）后收到 handle=1 的 1 条 40.4（`overflow_bit=0`、`dropped=3`）与 handle=2 的 2 条 40.3/40.4（`overflow_bit=1`、`dropped=2`）；再写 41.5 后两个监控项各收到 1 条 `value=41.5`、`overflow_bit=0` 的恢复通知。逐条打印 `[queue-overflow]` 断言行。
- `scripts/run_queue_overflow_harness.py`：启动服务器时设 `OPCUA_QUEUE_OVERFLOW=1`，`EXPECTED_CLIENT_LINES` 增加 Phase 3 全部静态行，并正则断言 `overflow_bit=1`、`dropped > 0`、FailBack 进入与恢复行，同时核对服务端日志含 `queue-overflow fixture:`、`overflow_bit=1`、`queue_size=1 ... overflow_bit=0` 与 `dropped=3`；失败抛 `RuntimeError` 以非零退出。
- 白盒：`services/subscription_wbtest.mbt` 新增 1 项 `PublishResponse preserves DataValue Overflow InfoBits bit 7`（DataValue StatusCode 0x80 经 PublishResponse 编解码往返保留 bit 7），四后端测试数 native 259→260、js/wasm/wasm-gc 各 255→256。
- CI：`live-interop` 新增 step `Queue overflow InfoBits and FailBack recovery`，运行 harness 并逐行 `grep -qF --` 断言 13 条 Phase 3 静态行。
- 证据：新增 `docs/evidence/2026-12-19-queue-overflow/{01-harness.log,02-server.log,README.md}`；明确未覆盖：**`queueSize=1` 下 Overflow bit 置位不可构造**（§7.38 禁止且 stock asyncua 1.1.8 不置位，仅验证 bit 必须为 0），`discardOldest=false` 替换队尾未实测，`FailBack` 是 Publish 超时策略而非队列溢出的因果，未构造被动丢帧。
- 文档：`CONFORMANCE.md` 版本头 0.10.12、新增叙述段、§4.6 FailBack 行补 0.10.12 证据与边界（保持 Supported，§4.5 Republish 行保持 Partial 并写明 `Bad_MessageNotAvailable` 在 asyncua 1.1.8 不可构造）、§8 未结项说明更新；README / README_EN / DELIVERY / ROADMAP / ACCEPTANCE 与 `scripts/verify_acceptance.ps1` 常量（176 提交 / `v0.10.12` / native 260、其余 256）同步；`moon.mod` 0.10.12。

## [0.10.11] - 2026-12-18

### Republish 服务（TypeId 832/835，OPC 10000-4 §5.14.6）

- `services/subscription.mbt`：新增 `NotificationMessage`（`sequence_number` / `publish_time` / `notifications` / 聚合 `notification`）、`RepublishRequest`（`new` 校验 subscription id 与 retransmit sequence number 非负）、`RepublishResponse`；`encode_republish_request`（TypeId 832）、`decode_republish_response`（TypeId 835，错误 TypeId 精确报 `services: expected RepublishResponse TypeId 835`，`Bad_MessageNotAvailable` 0x807B0000 等坏 ServiceResult 原样保留在 ResponseHeader）；把 Publish 与 Republish 共用的 NotificationMessage 解析抽成 `decode_notification_message`；`PublishResponse` 新增并对外暴露 `publish_time`。
- 白盒（`services/subscription_wbtest.mbt`，新增 2 项）：请求 TypeId 832 与参数负值精确错误（含 TypeId 高位字节断言）；响应往返（序号 / PublishTime / NotificationData 逐项相等）、坏码 0x807B0000 保留与错误 TypeId 833 拒绝。
- 真实链路：新增 `examples/live_republish` 与 `scripts/run_republish_harness.py`。受控 asyncua 1.1.8 上写 `Demo.Temperature=77.5` 触发真实 DataChange，Publish 得序号 1（`publish_time=134420657242709260`、`items=1`），`Republish(1)` 返回同序号、同 PublishTime、同条数且 ServiceResult Good；服务端日志 `re-publishing ack 1 in subscription`。同一 seq 再取与从未发送的 901 在该服务器上返回 ServiceResult Good + 空 NotificationMessage（`InternalSubscription.republish` 命中即 `pop`、未命中直接返回空消息），故 `Bad_MessageNotAvailable` 分支在真实栈不可构造，CONFORMANCE §4.5 该行记 Partial；证据 `docs/evidence/2026-12-18-republish/`。`scripts/run_test_server.py` 新增 `OPCUA_REPUBLISH_TRACE=1` 只把 `internal_subscription` / `subscription_service` 的日志级别抬到 INFO，不改协议行为。
- 文档：`CONFORMANCE.md` 版本头 0.10.11、§4.5 新增 Republish 行（Partial，写明上游 `republish` 的 pop 与空消息行为）、§8 未结项由一项改两项；README / README_EN / DELIVERY / ROADMAP / ACCEPTANCE 与 `scripts/verify_acceptance.ps1` 常量（175 提交 / `v0.10.11` / native 259、其余 255）同步。
- CI：`live-interop` 作业在队列溢出 step 之后新增 `Republish retransmission against asyncua`（逐行 `grep -qF --` 断言 `Republish match:`、`status=00000000 PASS`、两轮记录与 `republish harness: PASS`）。

## [0.10.10] - 2026-12-18

- 修复 CI：open62541 第三实现交叉验证作业的断言循环用的是 `grep -q ""`，其中 `[crosscheck-sub]` 被 grep 当成字符类，导致第一条断言恒不匹配、作业红（CI #106）。改为 `grep -qF --` 固定字符串匹配，其余断言与示例输出未改。
- 产品代码、白盒测试与 CONFORMANCE 符合性内容均无变更（native 257 / js / wasm / wasm-gc 各 253）。
- 版本顺延到 0.10.10：0.10.9 已发布且包内容不可重传，顺延后 `main`、tag、Mooncakes 与 GitHub Release 继续指向同一提交。
## [0.10.9] - 2026-12-18

### open62541 订阅链路与多节点批量 Read 真实服务器验证

- 在固定 open62541 v1.3.19 真实服务器（`scripts/open62541/demo_server.c`，MPL-2.0，本机 `C:\o62541work` 复用已构建 amalgamation 重建 `oracle.exe`）上把订阅链路跑通并留下证据（`examples/live_crosscheck`，证据 `docs/evidence/2026-12-18-open62541-subscription/`）：oracle 新增 `Demo.Pressure`（Double 101.3，只读）与 `Demo.Humidity`（Double 45.0，只读）节点，就绪行同时列出这两个节点；`examples/live_crosscheck` 在现有 Browse → Read 23.5 → Write 25.75 → 回读 25.75 之后，新增一个 `ReadRequest` 携带 3 个 NodeId 批量读取（`Demo.Temperature`/`Demo.Pressure`/`Demo.Humidity` = 25.75/101.3/45.0，结果按请求顺序配对且状态 Good），再在真实 UA-TCP 上跑通 `CreateSubscription`（publishing interval 100 ms）→ `CreateMonitoredItems`（`Demo.Temperature`，SamplingInterval 50 ms、QueueSize 1）→ 写值 `26.25` 触发 DataChange（`Publish` 收到 client_handle=1、Double 26.25，不是初始样本 25.75）→ `DeleteMonitoredItems`（新增 TypeId 781/784）→ `DeleteSubscriptions`，结果全部 Good；逐条打印 `[crosscheck-sub]` 断言行（7 行）。
- `services/subscription.mbt`：新增 `DeleteMonitoredItemsRequest`/`DeleteMonitoredItemsResponse` 模型、`DeleteMonitoredItemsRequest::new` 校验（至少一个 id、subscription id 与 monitored item id 非负）、`encode_delete_monitored_items_request`（TypeId 781）、`decode_delete_monitored_items_response`（TypeId 784）与响应 fixture 编码器 `encode_delete_monitored_items_response`；模块头 TypeIds 列表补 781/784；CONFORMANCE §3 服务集合加入 DeleteMonitoredItems。`services/subscription_wbtest.mbt` 新增 2 项白盒测试（请求编码 TypeId 781 与非法 id 校验；响应 TypeId 784 往返与坏状态码保留、错 TypeId 精确错误），四后端测试数 native 255→257、js/wasm/wasm-gc 各 251→253。
- `.github/workflows/ci.yml`：open62541 作业 `Cross-check Browse / Read / Write / read-back / close against open62541` step 的断言表追加 7 条 `[crosscheck-sub]` 逐行 grep（文本与 `03-live_crosscheck.log` 逐字一致；日志 artifact `open62541-crosscheck-log` 已包含该客户端日志）。
- A 中止块尝试：核对固定 open62541 v1.3.19 源码（`docs/evidence/2026-12-18-open62541-subscription/04-abort-probe.log`）：`UA_CHUNKTYPE_ABORT` 只出现在入站解析（`src/ua_securechannel.c:784` 与入站校验 `:854`），出站错误路径是 `UA_Connection_sendError`（`UA_MESSAGETYPE_ERR + UA_CHUNKTYPE_FINAL`，`src/ua_connection.c:42`）或 `sendServiceFault`（`UA_MESSAGETYPE_MSG` 终块，`src/server/ua_server_binary.c:43-60`），没有出站 `A` 块路径；无法由自然错误路径构造，未手工拼字节冒充对端，CONFORMANCE §4.2 该行保持 Partial。
- 文档同步：`CONFORMANCE.md` 版本头 `0.10.9`、新增 0.10.9 叙述段、§3 服务集合加入 DeleteMonitoredItems、§4.5 Read/CreateSubscription/CreateMonitoredItems/Publish/DeleteSubscriptions 行补 open62541 第三实现证据并新增 DeleteMonitoredItems 行、§4.2 注明 open62541 源码无出站 A 路径（保持 Partial）、§7/§8 与附录证据表同步；`docs/ROADMAP.md` open62541 行与发布行改 0.10.9（A 中止块行补源码核对）；`docs/ACCEPTANCE.md`（173 提交 / 0.10.9 / v0.10.9 / 测试数 257/253 与 open62541 口径）、`README.md`/`README_EN.md`/`DELIVERY.md`/`CONTRIBUTION.md` 版本锚点、服务集合、测试数与口径同步；`scripts/open62541/README.md` 同步；`moon.mod` 0.10.9；`scripts/verify_acceptance.ps1` 常量（提交数 173 / tag `v0.10.9` / 版本 `0.10.9` / 测试数 257/253/253/253）同步。

## [0.10.8] - 2026-12-18

### 通知队列溢出与重排队列溢出转 FailBack 真实链路

- 在受控 asyncua 1.1.8 真实栈（`scripts/run_test_server.py` 未修改）上补齐通知队列溢出与有界重排队列溢出转 FailBack 的真实链路（证据 `docs/evidence/2026-12-18-queue-overflow/`）。规范依据（OPC 10000-4 v1.05.07 原文核对）：§5.13.1.5「If the queue size is one, the queue becomes a buffer that always contains the newest Notification... The discard policy is ignored if the queue size is one.」；§7.21 Table 140 `queueSize` 0/1 修订为 1、大于 1 为 FIFO；§7.25.2 Table 161 与 §7.38 Table 176/177 规定 Overflow 位为 InfoBits bit 7 且仅在队列大小大于 1 时置位；另核对 §5.14.6.3 Table 93 `Bad_MessageNotAvailable` 属 Republish 返回码、§7.25.4 Table 163 StatusChangeNotification 属订阅级状态变化，均与 MonitoredItem 队列溢出无关，未写成溢出行为。
- 新增 `examples/live_queue_overflow`（真实 `CreateSubscription`/`CreateMonitoredItems`/`Publish`/`Write`/`DeleteSubscriptions` 闭环）与 `scripts/run_queue_overflow_harness.py`：Phase 1 以 800 ms 发布间隔与 `queueSize=1`、`discardOldest=true` 的监控项在一个发布间隔内连写 30.1/30.2/30.3/30.4，真实 asyncua 1.1.8（`internal_subscription.py::_enqueue_event` 对满队列 `pop(0)` 后再 append，不区分 discardOldest、不置 Overflow 位）只投递最新值 30.4，客户端断言 Status Good（0x0）、Overflow 位为 0（队列大小 1 时 §7.38 要求不得置位）、通知序号 1→2 `delta=+1`、`NotificationTracker::record` 判 `Accepted`（无 `SkippedAhead`/`Stale`）、分桶队列两批整批入队 `pending_count=2`/`dropped_oldest=0`、`FailBack` 探针计数 0；Phase 2 在同一真实链路两次以 150 ms socket 读超时（服务器按 800 ms 发布 tick 应答）触发 `PendingPublishRegistry`（`Requeue` 策略、容量 1）：第一次 `on_timeout` 返回 `Requeued`，第二次超上限后超额周期移出 outstanding、`failed_back_count()==1`、返回容量错误 `clientcore: requeue queue full`，已入队条目 handle、标签 `publish-a` 与 body 保持不变，两条迟到 keep-alive 被消费后同一通道完成 `DeleteSubscriptions`（Good）与关闭会话。逐条打印 `[queue-overflow]` 断言行。
- `clientcore/notification_queue.mbt`：`PendingPublishRegistry::on_timeout` 在 `Requeue` 策略且重排队列已满时，除返回 `clientcore: requeue queue full` 外，现将该超额周期从 outstanding 集合移除并计入 `failed_back_count()`（此前只返回错误、不清理 outstanding、不计数）；已入队条目顺序、标签与 body 不变。`clientcore/notification_queue_wbtest.mbt` 新增 1 项白盒测试 `requeue overflow fails back the excess cycle and keeps queued order`，四后端测试数 native 254→255、js/wasm/wasm-gc 各 250→251。
- `.github/workflows/ci.yml`：`live-interop` job 新增 step `Notification queue overflow and requeue FailBack`，运行 harness 并逐行 grep 9 条静态 `[queue-overflow]` 断言（动态序号行由 harness 正则断言）。
- 文档同步：`CONFORMANCE.md` 版本头 `0.10.8`、新增 0.10.8 叙述段、§4.6 `FailBack 丢弃与队列溢出转 FailBack` 行由 Partial 升为 **Supported** 并引用两份证据与夹具边界（asyncua 不置 Overflow 位、队列大于 1 的置位不可构造未写成已覆盖）、§8 未结项两项→一项（仅余 `A` 中止块真实对端触发）；`docs/ROADMAP.md` 该条目改为已完成、发布行改 0.10.8；`docs/ACCEPTANCE.md`（172 提交 / 0.10.8 / v0.10.8 / 测试数 255/251）、`README.md`/`README_EN.md`/`DELIVERY.md`/`CONTRIBUTION.md` 版本锚点与口径、`moon.mod` 0.10.8、`scripts/verify_acceptance.ps1` 常量（提交数 172 / tag `v0.10.8` / 版本 `0.10.8` / 测试数 255/251/251/251）同步。

## [0.10.7] - 2026-12-17

### DataChangeFilter 百分比死区真实链路

- 在受控 asyncua 1.1.8 真实栈上补齐 DataChangeFilter `DeadbandType=Percent` 的真实链路（证据 `docs/evidence/2026-12-17-datachange-deadband/`）。规范依据：OPC 10000-4（Part 4）v1.05 §7.22.2 表 142 把 `deadbandType=2` 定义为 Percent 并注明「PercentDeadband (This type is specified in OPC 10000-8)」；OPC 10000-8（Part 8）v1.05.07 §7.2 PercentDeadband 规定 `deadbandValue` 是 EURange 的百分比、阈值 `(deadbandValue/100.0)*((high-low) of EURange)`，伪代码 `DataChange if (absolute value of (last cached value - current value) > ...)`，Part 4 §7.22.2 定义 last cached value 为最近一次推入队列的值；Part 8 §7.3 表 61 规定越界或无 EURange 为 `Bad_DeadbandFilterInvalid`。
- `scripts/run_test_server.py`：新增 `OPCUA_PERCENT_DEADBAND=1` 夹具（asyncua 1.1.8 自身只实现 Absolute，Percent 仅打 warning 并恒上报）：在真实 monitored-item 路径上按 Part 8 §7.2 计算阈值并读取被监控变量的 EURange Property；新增节点 `ns=2;s=Analog.PercentTemperature`（Double 基线 50.0，可写）与 `EURange` Property（Range Low=0.0 High=100.0），不改动既有 Demo 节点。
- `examples/live_deadband`：新增百分比死区阶段（同一会话/订阅，既有绝对死区阶段不变），DataChangeFilter（Trigger=StatusValue、DeadbandType=Percent、DeadbandValue=10.0，阈值 10.0），写入并逐条断言 `[deadband]` 日志行：初始 50.0 上报；|Δ|≤阈值 55.0/59.0（Δ5.0/9.0）、66.0（Δ5.0）、52.0（Δ9.0，cached baseline 是最近推入的 61.0 而非上一样本 66.0）被抑制；|Δ|==阈值 60.0/51.0（Δ10.0）按伪代码严格 `>` 不产生通知；|Δ|>阈值 61.0（Δ11.0）、48.0（Δ13.0）、95.0（Δ47.0）恢复投递。`scripts/run_deadband_harness.py` 同时断言客户端 `[deadband]` 行与服务端 `percent deadband fixture:` 判定行。
- `.github/workflows/ci.yml`：`DataChangeFilter absolute deadband suppression and recovery` step 改为 `DataChangeFilter absolute and percent deadband suppression and recovery`，以 `tee` 保存日志并逐行 grep 12 条 `[deadband]` 断言（既有 harness 断言保留）。
- 文档：`CONFORMANCE.md` §4.5 DataChangeFilter 行由 Partial 升为 **Supported** 并引用两份证据、已知限制写明受控夹具边界（asyncua 1.1.8 原生不实现 Percent，夹具不是 UA-TCP 桩、不是新的互操作栈），§8 未结项三项→两项；`docs/ROADMAP.md` 该条目与发布行、`docs/ACCEPTANCE.md`（171 提交 / 0.10.7 / v0.10.7）、`README.md`/`README_EN.md`/`DELIVERY.md` 锚点与口径、`moon.mod` 0.10.7、`scripts/verify_acceptance.ps1` 常量（提交数 171 / tag `v0.10.7` / 版本 `0.10.7` / 测试数 254/250/250/250，库源码与公开 API 不变）同步。

## [0.10.6] - 2026-12-17

### BrowseNext 过期/非法游标真实服务器复现

- 在**真实 open62541 v1.3.19 服务器**上复现 BrowseNext 过期/非法 ContinuationPoint 的安全失败路径（`examples/live_browse_next` 扩展 4 个场景，证据 `docs/evidence/2026-12-17-browse-next-stale-cp/`）。本机用 VS 2022 BuildTools 的 `cl.exe`（MSVC 19.44.35229）与便携 CMake 3.31.6 在 ASCII 工作目录 `C:\o62541work` 从固定 tag `v1.3.19`（commit `00c485444eba6039f952a343dbd5cf4dd07800f5`）源码构建 amalgamation（CMake 选项与 `scripts/open62541/build_and_run.sh` 相同），启动本仓未改动的 `scripts/open62541/demo_server.c`（端口 4842，同一节点集），再用 `moon run examples/live_browse_next --target native 127.0.0.1 4842` 连接：
  - 场景 1 已释放游标：`Browse(Paging, maxRefs=5)` 取 CP → `BrowseNext(releaseContinuationPoints=true)` 释放 → 再用同一 CP 发 `BrowseNext(release=false)`，服务器逐结果返回 `BadContinuationPointInvalid`（`0x804A0000`）；`BrowsePaginator::next_continuation` 对已释放走查返回 `clientcore: continuation points were released; no continuation remains`。
  - 场景 2 篡改游标：把 16 字节 GUID 令牌首尾字节各 +1，服务器返回 `0x804A0000`；`accept_next` 以 `clientcore: BrowseNext result 0 failed with StatusCode 2152333312; the continuation point may be invalid or expired` 失败，该走查已收集的 5 条引用保留。
  - 场景 3 空 / 超上限 `continuationPoints` 数组：`BrowseNextRequest::new` 本地精确拒绝（空数组 `services: BrowseNext requires at least one continuation point`、100001 项数组 `services: BrowseNext accepts at most 100000 continuation points`、65536 字节单游标 `services: BrowseNext continuation point exceeds 65535 bytes`），未发任何字节。
  - 场景 4 会话游标池耗尽：open62541 `UA_MAXCONTINUATIONPOINTS = 5`，持有 5 个未释放分页 CP 后第 6 次 `Browse(maxRefs=5)` 返回逐结果 `BadNoContinuationPoints`（`0x804B0000`），`begin_browse` 以 `clientcore: Browse result failed with StatusCode 2152398848` 拒绝，随后释放 5 个游标均 Good。
  - 每个场景后都断言：已完成走查的 21 条引用与单页全量按 NodeId+ReferenceType 键控一致、同一会话通道可继续 Browse（21 条引用）。日志见 `docs/evidence/2026-12-17-browse-next-stale-cp/`（`01-open62541-build.log`、`02-open62541-server.log`、`03-live_browse_next.log`、`04-harness.log`、`README.md`）。
- 仍未复现（§4.5 BrowseNext 行保持 Partial 的原因）：open62541 v1.3.19 的 `ContinuationPoint` 结构（`src/server/ua_services_view.c:455`）无时间戳/TTL 字段，只在显式释放、分支取尽或 Session 销毁时移除，故「超时过期」在真实服务器上不可构造，仍由单测覆盖；asyncua 1.1.8 分页仍为受控工具强制。
- `services/browse.mbt`：`BrowseNextRequest::new` 新增请求侧上限——`continuationPoints` 数组最多 100000 项（`services: BrowseNext accepts at most 100000 continuation points`）、单个游标最多 65535 字节（`services: BrowseNext continuation point exceeds 65535 bytes`），与结果解码上限对称；`services/browse_wbtest.mbt` 新增 1 项白盒测试（含 65535 字节与 100000 项两条边界通过断言）。四后端测试数 native 253→254、js/wasm/wasm-gc 各 249→250。
- `.github/workflows/ci.yml`：`BrowseNext multi-page paging against open62541` step 的断言表加入 7 条 `[stale-cp]` 逐行 grep（既有断言与 step 名不变；本次提交前该 CI 运行尚未发生，本地运行记录见证据目录）。
- 文档同步：`CONFORMANCE.md` 版本头 `0.10.6`、新增 0.10.6 叙述段、§4.5 BrowseNext 行移除已复现子项的 Partial 依据并保留不可构造的超时过期与 asyncua 工具强制分页（写明原因），§8「当前未结」四项→三项；`docs/ROADMAP.md` 该条目已完成子项标注 2026-12-17 并保留未完成子项，发布行与 open62541 本机构建说明同步；`docs/ACCEPTANCE.md` 恢复「main == tag」口径（删除 0.10.5 之后未发版文档提交导致 tag 行 FAIL 的临时说明），提交数 170、测试数 254/250、版本与 BrowseNext 口径同步；`README.md`、`README_EN.md`、`DELIVERY.md`、`CONTRIBUTION.md`、`scripts/open62541/README.md` 的版本锚点 `0.10.5`→`0.10.6`、测试数与本机构建/BrowseNext 口径同步；`scripts/verify_acceptance.ps1` 常量（提交数 170、tag `v0.10.6`、版本 `0.10.6`、测试数 254/250/250/250）。
- 吸收 `0.10.5` 之后两笔未发版文档提交：① `87dc1ce` 补 DiagnosticInfo 嵌套限额的 Part 6 v105 §5.2.2.12 引用（解码器至少支持 4 层递归、预期不超过 10 层，8 层在此范围内）与 Variant 携带 DiagnosticInfo 的容错说明（§5.1.9 说明 Variant 不应携带 DiagnosticInfo，解码器对编码字节 25 按容错解码并保留）；② `4eded98` 关于未发版文档提交导致验收脚本 tag 行 FAIL 的说明——0.10.6 发布提交后 `main` 与 tag `v0.10.6` 一致，该临时说明已删除。

## [0.10.5] - 2026-12-17

- 纯文档修订，无代码变更，公开 API 与 `0.10.3` 相同。
- 统一各文档之间的口径（CONTRIBUTION、DELIVERY、CONFORMANCE、ROADMAP、ACCEPTANCE、README 中英）：`0.8.0` 发布日期统一为 2026-12-15；CONTRIBUTION 与 ACCEPTANCE 中的测试数、提交数更新为当前实测（native 253 / 其余 249，166 提交时修订）；CONFORMANCE 第 8 节改为「历史清单已完成，当前未结四项见第 4 节 Partial 行」，与申报书后续里程碑一致；ROADMAP 补 BrowseNext 过期游标真实复现条目、修正 Event/StatusChange 行状态与发布行版本；README_EN 的 BrowseNext 口径改为 21 引用 / 5 页、桩证据改称 stub-injected、0.7.6 历史行数改为 1699；DELIVERY 永久非目标补「服务器侧实现」。
## [0.10.4] - 2026-12-16

- 纯文档修订，无代码变更，公开 API 与 `0.10.3` 相同。
- 修正版本日期：`[0.8.0]`–`[0.10.3]` 的部分日期此前标得晚于对应 tag 提交时间及 GitHub Release 时间，现按实际日期回写（`0.8.0` 为 2026-12-15，`0.9.0`–`0.10.3` 为 2026-12-16）。
- 修正五处证据目录名的日期前缀（以首次提交时间为准）：`docs/evidence/2026-12-16-acceptance-rerun`、`2026-12-16-deadband-filter`、`2026-12-16-acceptance-script`、`2026-12-16-browse-next`、`2026-12-15-silent-publish-liveness`。README、README_EN、DELIVERY、ROADMAP、ACCEPTANCE 及各目录内 README 的引用同步。
- README / README_EN / DELIVERY / ROADMAP / ACCEPTANCE 中误写的发布 / 本机实测日期改为对应提交与实测的实际日期。

## [0.10.3] - 2026-12-16

- 响应报名初审第四次驳回（驳回理由：申报范围把 Variant 嵌套上限固定为 8 层，而 Part 6 §5.1.9 要求解码器至少支持 100 层）。规范原文：「ExtensionObjects and Variants allow unlimited nesting … Decoders shall support at least 100 nesting levels. Decoders shall report an error if the number of nesting levels exceeds what it supports.」
- `uabinary/variant.mbt`：`MAX_VARIANT_NESTING` 由 8 改为 100，错误文案随常量生成（第 101 层返回 `uabinary: Variant nesting exceeds 100 levels`）；解码与校验两条路径共用同一上限；`pkg.generated.mbti` 重新生成。
- 测试（`uabinary/variant_wbtest.mbt`）：原「9 层链被拒」改为三条——100 层链解码成功并逐层走回断言层数 100、校验通过；101 层链解码返回 `exceeds 100 levels`；101 层值校验返回同一错误。四后端测试数 native 251→253、其余三后端 247→249。
- 口径：该上限的验证方式是本地构造字节与白盒单测，**不是对端服务器**（asyncua 1.1.8 / node-opcua 2.191.0 / open62541 v1.3.19 均不提供 100 层嵌套节点），真实链路证据仍只覆盖两层嵌套；CONFORMANCE §5/§7、CONTRIBUTION 第 9 条、README 中英、DELIVERY、ROADMAP 同步为 100 层并写明验证方式。DiagnosticInfo 自身的 InnerDiagnosticInfo 链上限仍为 8（独立限额，Part 6 未对其提出 100 层要求），文档已把两者区分。
- 历史条目中的「深度上限 8 层」是 0.7.4–0.10.2 当时的真实值，保留不改。
## [0.10.2] - 2026-12-16

- 修复 CI #93 open62541 third-implementation cross-check 作业的 step BrowseNext multi-page paging against open62541：示例本身已改成 21 引用 / 5 页（0.10.1 的修正生效，日志实测 Paging full browse: references=21 PASS、page 1..4 references=5、page 5 references=1、Paging pages: 5、Paging references: 21、Paging continuation points distinct: 4 PASS、BrowseNext multi-page PASS），但 workflow 的 grep 断言表仍写死旧值 Paging full browse: references=20 PASS / Paging references: 20，首条报错即 ::error title=open62541 paging assertion missing::Paging full browse: references=20 PASS。
- .github/workflows/ci.yml 断言表改为 eferences=21 / Paging pages: 5 / Paging references: 21，并新增 Paging continuation points distinct: 4 PASS；未放宽任何断言，.mbt 未改动，四后端测试数仍 native 251 / js 247 / wasm 247 / wasm-gc 247。
- 文档与发布自检同步：moon.mod、README.md / README_EN.md / DELIVERY.md / CONFORMANCE.md 锚点、docs/ROADMAP.md、docs/ACCEPTANCE.md（164 提交 / 0.10.2）、scripts/verify_acceptance.ps1 常量。
## [0.10.1] - 2026-12-16

### 修复

- **`BrowsePaginator` 把「连续两页返回同一 ContinuationPoint 字节」判为协议错误**（CI run #90 @ `eccb92d`
  `live OPC UA read/write...` 作业 step `Read a node from a live OPC UA server` 首条错误
  `live read failed: clientcore: continuation point repeated from previous page`）：CP 是服务器侧的不透明
  句柄、不是页码，asyncua 的受控分页会在剩余数据未取完时复用同一句柄。0.10.1 不再把重复 CP 当错误，
  走查仍由 `max_pages` / `max_references` 两道上限兜底；保留 CP 超 65535 字节、空 CP 仍返回结果、
  无待续 CP 时 `accept_next` 的精确错误。
- **`examples/live_browse_next` 把引用数写死为 20**（同一 run 的 `open62541 third-implementation cross-check`
  作业 step `BrowseNext multi-page paging against open62541` 首条错误
  `live browse-next failed: browse-next: expected 20 full references, got 21`）：open62541 对 `Paging`
  对象的完整前向 Browse 返回 21 个引用 = 20 个子节点 + 1 个 `HasTypeDefinition`。示例改为 21 引用、
  5 页（maxReferencesPerNode=5），键控集合仍与单页全量结果比对；同时删掉示例里重复的 CP 去重断言。
- 白盒测试「重复 CP 被拒绝」改为「同一 CP 跨页被接受」，测试数不变（native 251 / js 247 / wasm 247 /
  wasm-gc 247）；`clientcore/pkg.generated.mbti` 随结构体去掉 `seen_points` 字段重新生成。

### 修改

- `CONFORMANCE.md` 文件头与 §4.5 BrowseNext 行按实测改为 21 引用 / 5 页，并写明重复 CP 合法；
  `README.md` / `README_EN.md` / `DELIVERY.md` / `docs/ROADMAP.md` / `docs/ACCEPTANCE.md` 版本锚点同步到
  `0.10.1`；`scripts/verify_acceptance.ps1` 常量更新为 161 提交、`0.10.1`、tag `v0.10.1`。
- 0.10.0 在注册表上仍可安装，但其 CI run #90 为失败；0.10.1 是同一功能的修正版。

## [0.10.0] - 2026-12-16

### 新增

- **BrowseNext 真实服务器多页实测**（`CONFORMANCE.md` §4.5 BrowseNext 行改记 Partial）：
  - `scripts/open62541/demo_server.c` 在 open62541 最小 oracle 中新增 `Paging` 对象
    （`ns=2;s=Paging`，4 组 × 5 变量 = 20 个引用），真实服务器原生分页。
  - 新增 `examples/live_browse_next`：以 requestedMaxReferencesPerNode=5 走完至少 4 页，
    断言页数、累计引用数 20、非末页 ContinuationPoint 非空且互不相同、末页 CP 为空、
    分页集合与单页全量（maxReferences=0）按 NodeId+ReferenceType 键控完全一致。
  - `clientcore/browse_pager.mbt` 新增 CP 超 65535 字节、空 CP 仍返回结果、CP 与上一页重复、
    无待续 CP 时 `accept_next` 的安全失败精确错误；新增 9 项白盒测试，四后端测试数
    native 242→251、其余三后端 238→247。
  - CI `open62541-crosscheck` job 新增 step `BrowseNext multi-page paging against open62541`，
    日志上传 artifact `open62541-crosscheck-log`。
- 证据目录 `docs/evidence/2026-12-16-browse-next/`；受控夹具/CI 日志不是 UA-TCP 桩证据，
  asyncua 分页为工具强制、过期游标仍仅单测与桩层覆盖，故 BrowseNext 行记 Partial。

### 修改

- `CONFORMANCE.md` 文件头版本与叙述同步到 `0.10.0`；§4.5 BrowseNext 行记 Partial 并写明缺口；
  `README.md` / `README_EN.md` / `DELIVERY.md` / `docs/ROADMAP.md` 版本锚点、测试数、
  `examples/live_browse_next` 说明同步。
- `scripts/verify_acceptance.ps1` 常量表更新为 160 提交、0.10.0、tag `v0.10.0`、
  native 251 / js 247 / wasm 247 / wasm-gc 247；tag 检查支持 `HEAD == tag` 与
  `HEAD 领先 tag 仅 docs/scripts` 两种形态。
- `docs/ACCEPTANCE.md` 更新到 0.10.0。

## [0.9.0] - 2026-12-16

### 新增

- **CreateMonitoredItems 的 DataChangeFilter（MonitoringFilter 二进制编码 id 724，绝对/百分比死区）**：
  - `services/subscription.mbt` 新增 `DataChangeTrigger`（Status / StatusValue / StatusValueTimestamp）、
    `DeadbandType`（NoDeadband / Absolute / Percent）、`DataChangeFilter` 与
    `DataChangeFilter::new`（校验有限、非负、Percent 0..100、NoDeadband 须为 0）、
    `encode_data_change_filter` / `decode_data_change_filter`（ExtensionObject TypeId 724，
    16 字节 body），以及
    `encode_create_monitored_items_request_with_data_change_filters`（按监控项位置携带过滤器，
    数量不匹配或与 EventFilter 同时出现显式拒绝）；既有
    `encode_create_monitored_items_request` 与 `MonitoredItem` 签名保持不变。
  - 16 项白盒测试（`services/subscription_wbtest.mbt`，含负值、越界百分比、NoDeadband 非零、
    非有限值、错误 TypeId/编码字节/长度、截断正文、未知枚举值等精确错误断言），四后端测试数
    native 226→242、其余三后端 222→238。
  - `examples/live_deadband` + `scripts/run_deadband_harness.py`：在受控 asyncua 1.1.8
    （`OPCUA_DEADBAND_TRACE=1` 仅添加服务端 `_is_deadband_exceeded` 判定日志，不是 UA-TCP 桩）
    上验证 DataChangeFilter 绝对死区 2.0：死区内写入 25.0/25.8/26.5 被抑制、死区外写入
    28.0/24.0 恢复投递，客户端 Publish 流与服务端判定日志逐条一致（`docs/evidence/2026-12-16-deadband-filter/`）。
  - asyncua 1.1.8 只实现 Absolute 死区，Percent 仅告警；Percent/NoDeadband 由编解码与白盒覆盖，
    CONFORMANCE §4.5 该行记 **Partial**。
  - CI `live-interop` 新增 step `DataChangeFilter absolute deadband suppression and recovery`
    （既有 step 名称与断言未改）。

### 修改

- `CONFORMANCE.md` 文件头版本与叙述同步到 `0.9.0`，§4.5 新增 CreateMonitoredItems DataChangeFilter
  行并记 Partial 与夹具限制；`README.md` / `README_EN.md` / `DELIVERY.md` / `docs/ROADMAP.md`
  的版本锚点、测试数（native 242 / 其余 238）、示例/harness 说明与发布版本同步。
- `services/pkg.generated.mbti` 由 `moon check` 重新生成，导出新增类型与函数；公开 API 为纯新增，
  不破坏既有调用。
- `docs/ACCEPTANCE.md` 及 `docs/evidence/2026-12-16-acceptance-rerun/` 为验收前 0.8.0
  （`bea145a`，156 提交）时点的复跑快照，本次发布不再改动。

## [0.8.0] - 2026-12-15

### 新增

- **纯静默 Publish 与 KeepAlive 耗尽/取消闭环**（§4.6 两行由 Partial 推进到 Supported）：
  - `scripts/run_test_server.py` 新增受控 asyncua 1.1.8 夹具开关 `OPCUA_SILENT_PUBLISH=1`：
    收到 PublishRequest 后只记录日志、不发送 PublishResponse，并保持 TCP 连接打开；这是
    真实 asyncua 栈上的故障注入夹具，不是 UA-TCP 桩。
  - `examples/live_silent_publish` + `scripts/run_silent_publish_harness.py`：在真实时钟和
    真实 socket 上依次验证 socket 接收超时 → armed Publish deadline 到期 → KeepAlive 空闲
    窗口到期 → `ReconnectScheduled(100)` / `ReconnectScheduled(200)` 退避 →
    `ReconnectExhausted(clientcore: keepalive idle timeout)` 终态 → 应用取消后的
    `ReconnectCancelled(clientcore: keepalive idle timeout)` 终态，终态下不再接受请求。
  - 证据目录 `docs/evidence/2026-12-15-silent-publish-liveness/`（服务端日志、客户端
    stdout 与退出码、harness 汇总行、README 说明夹具不是 UA-TCP 桩且静默为注入行为）。
  - 已串入 CI `live-interop` 新增 step `Pure-silent Publish deadline, exhaustion and cancel`
    （既有 step 名称与断言未改）。
- **20 项白盒测试**（`*_wbtest.mbt`，四后端测试数 native 206→226、其余三后端 202→222）：
  - `services/subscription_wbtest.mbt`（9 项）：PublishRequest TypeId 826 编码、确认列表顺序、
    timeout hint 字节、KeepAlive 空响应解码，以及截断 PublishTime / 截断布尔 / 截断
    ExtensionObject 正文 / 缺失编码字节 / 超限 results 数组的精确错误文本断言。
  - `clientcore/liveness_wbtest.mbt`（8 项）：纯静默空闲窗口边界、空 KeepAlive 刷新、通知刷新
    与负序号拒绝、耗尽终态、取消终态、恢复重置与刷新、退避封顶、连续通知保持连接。
  - `clientcore/notification_tracker_wbtest.mbt`（3 项）：Publish timeout hint 负数精确错误、
    重新 arm/clear deadline、负通知序号拒绝且水位不动。
- `docs/ACCEPTANCE.md`：按《MoonBit 黑客松大赛章程》原文逐条列出阶段三验收九条与申报材料
  八项自查（现状/证据/缺口），并记录 2026-12-15 取证口径（154 提交、run `#85 @ a9de4ac`）。

### 修改

- `CONFORMANCE.md` §4.6「Publish deadline 与 KeepAlive 空闲窗口」「KeepAlive 超时联动重连规划」
  改记 Supported 并链接 `docs/evidence/2026-12-15-silent-publish-liveness/`，写明受控夹具限制；
  §9 新增 `.mbti` 生成接口文件的工程约定记录（不改变既有永久非目标）；文件头版本与叙述同步到
  `0.8.0`；CI 实跑记录补 2026-12-15 取证的 run `#85 @ a9de4ac`，旧 run 标注为历史。
- `README.md` / `README_EN.md`：安装与包信息锚点改到 `0.8.0`，测试数改 226/222，CI 现状表述
  统一为 run `#85 @ a9de4ac`（2026-12-15 取证）；新增「为什么这些 `.mbti` 文件进仓」小节
  （6 个生成文件、跨包 API 契约、本轮工具链 `moon 0.1.20261126 (ccd306a 2026-11-26)`）；
  补充 `live_silent_publish` 示例与 harness 说明。
- `DELIVERY.md` / `docs/ROADMAP.md`：版本锚点、测试数、复现命令与里程碑同步到 `0.8.0`；
  ROADMAP 新增「纯静默 Publish 与 KeepAlive 耗尽/取消」已完成条目；数字对账统一采用
  2026-12-15 取证值（154 提交、run `#85 @ a9de4ac`）。
- 库源码与公开 API 与 `0.7.4` 相同；本版新增测试、示例、脚本、证据与文档。

## [0.7.9] - 2026-12-15

### 新增

- 单元测试：把 0.7.8 由 UA-TCP 桩与常驻接收循环验证过的行为补进 `moon test`（四后端测试数
  native 191→206、其余三后端 187→202）：
  - `securechannel/sequence_test.mbt`：入站严格序六种情形——基线建立、跳号被拒且基线不动、
    重放被拒且基线不动、期望值被接受、回绕（0xFFFFFFFF→1，0 非法）、新通道重置。
  - `clientcore/notification_tracker_test.mbt`：Accepted / Duplicate / Stale(水位) /
    SkippedAhead(计数) 四态，逐态断言枚举值与 `last_sequence` 是否移动。
  - `clientcore/notification_queue_test.mbt`：桶满只丢本桶最旧且不挤占他桶、单批超限整批拒绝且
    `pending_count` 不变、跨桶保序。
  - `uatcp/chunk_assembler_test.mbt`：`C` → `A`（`0x41`，`0x80050000`）中止后缓冲归零，
    下一消息在同通道可继续组装且不含被中止的字节。

### 修改

- `CONFORMANCE.md` §8 标题改为「后续里程碑（已全部完成）」并保留六条原文；§9 新增
  「UA-TCP 桩证据的边界」：依赖桩的 §4.2 `A` 中止块、§4.3 入站严格序、§4.6 通知序号三行
  永久记 Partial，不再作为待补项；文件头版本与叙述同步到 `0.7.9`。
- README / README_EN / DELIVERY / docs/ROADMAP 的版本锚点与测试数同步到 `0.7.9` / 206 / 202。
- 库源码与公开 API 与 `0.7.4` 相同；本版只加单元测试与文档。

## [0.7.8] - 2026-12-15

### 新增

- 可编程 UA-TCP 桩 `scripts/ua_tcp_stub.py`（Python 标准库，仅回环临时端口）：完成 HEL→ACK 与
  OPN(None)，之后把每个 MSG 帧交给场景回调，用来注入三套参考实现都不会发的帧。
- `examples/live_stub_guard`（四个模式）与 `scripts/run_ua_stub_harness.py`：在真实 UA-TCP 帧上验证
  入站 SequenceNumber 跳号/重放被拒且不推进基线（`inbound-sequence`）、通知序号接受/重复/陈旧/跳跃
  （`notification-sequence`）、`C` 后接 `A`（`0x41`）中止块释放部分缓冲且通道仍可用（`abort-chunk`）、
  `Bad_SequenceNumberInvalid`（`0x80880000`）丢弃待确认条目（`ack-invalid`）。
- 证据目录 `docs/evidence/2026-12-15-inbound-sequence-guard/`、`2026-12-15-notification-sequence/`、
  `2026-12-15-abort-chunk/`、`2026-12-15-ack-invalid-result/`、`2026-12-15-bucket-resident-loop/`；
  桩场景已串入 CI `live-interop` 的 `Negative-path UA-TCP stub scenarios` step（15 行逐行 grep）。
- `examples/live_subscription` 的通知队列喂入改成 `resident_receive_loop` 常驻接收循环：每批通知整批过
  `accept_batch`，新增第三个监控项（handle 3）后以 `max_notifications_per_publish=1` 在真实 Publish 上
  验证整批拒绝且 `pending_count` 未变；`scripts/run_subscription_bucket_harness.py` 同步断言新标记。

### 修改

- `CONFORMANCE.md` §8 第 4 项改为完成（四项缺口由 UA-TCP 桩与常驻接收循环补齐）；§4.2 的 `A` 中止块、
  §4.3 的入站严格序、§4.6 的通知序列号追踪更新证据并写明「证据来自桩、桩不是互操作对端，仍记 Partial」；
  §4.5 Publish 行与 §8 第 3 项补上 `Bad_SequenceNumberInvalid` 丢弃分支；§4.6 分桶队列行改记 Supported；
  文件头版本与叙述同步到 `0.7.8`。
- `README.md` / `README_EN.md` / `DELIVERY.md`：安装锚点与版本叙述改到 `0.7.8`；
  `docs/ROADMAP.md` 的四行（`A` 中止块、入站乱序/重放、通知陈旧/跳跃、分桶队列接入）改记已完成。
- 库源码与公开 API 与 `0.7.4` 相同；本版只加桩、示例、脚本、证据与文档。

## [0.7.7] - 2026-12-15

### 新增

- `examples/live_read_xml_element`：在 node-opcua 2.191.0 oracle 上读取 `ns=1;s=Demo.XmlElement`，
  比对 `XmlElement`（BuiltInType 16）的 XML 文本（`decoded=<Demo><v>7</v></Demo>`）。
  这是最后两族里唯一必须换对端的一族：asyncua 1.1.8 的 `variant_to_binary` 没有 XmlElement 分支。
- `scripts/node-opcua/run_node_opcua_server.mjs` 增加只读变量 `ns=1;s=Demo.XmlElement`
  （node-opcua 的 `Variant` 对 XmlElement 只接受字符串本体，传 `{ xml: ... }` 会在编码时抛 TypeError）。
- `docs/evidence/2026-12-15-null-xmlelement/`：两族的真实链路日志与复现步骤。

### 修改

- `scripts/run_test_server.py` 的 `builtin_variables` 增加 `Null`（`ua.Variant(None, ua.VariantType.Null)`，
  显式 `datatype = BaseDataType`），`examples/live_read_builtin_types` 增加对应行，行数 24 → 25；
  CI 的 `expected_lines` 与 `BuiltInType rows` 断言同步到 25 行。
- `CONFORMANCE.md` §5：BuiltInType 数据行改为「0–25 全部 26 族」，并把原「`Null` / `XmlElement` 两族 Partial」
  一行改为 `XmlElement` 的 Supported 行（含 node-opcua 证据与 asyncua 限制）；文件头版本与里程碑叙述同步。
- `README.md` / `README_EN.md` / `DELIVERY.md` / `docs/ROADMAP.md` / `CONTRIBUTION.md`：删掉「`Null` 与
  `XmlElement` 仍为 Partial」的表述，改为 26 族逐族有真实链路；`docs/ROADMAP.md` 顺手去掉重复的
  「Variant 标量与数组范围」行；CI 举例引用改为 run `49469377933` @ `294b775`。
- 库源码与公开 API 与 `0.7.4` 相同；本版只加示例、夹具与文档。

## [0.7.6] - 2026-12-15

### 修正

- `README.md` / `README_EN.md`：实测数字与复用边界改成本机实测值——自动测试从 184/180 改为 191/187，
  `uabinary` 编解码层从「459 行、约 5.4%」改为「1699 行（`variant.mbt` 1090、`diagnostic_info.mbt` 316、
  `node_id.mbt` 293）、约 17.5%」，并写明这一层里 NodeId、BuiltInType 23/24/25、异构 `Variant[]`、
  递归嵌套 Variant 与 DataValue 容器是本地实现，只有 0–22 标量/同质数组与 StatusCode 委托 MoonUA。
- `README.md` / `README_EN.md`：包结构里的 `uabinary/` 一行、生态复用段落、`live-interop` 的 CI 引用
  （run `49459529644` @ `63d6c76`）与「当前协议范围」段落的里程碑补注（0.7.3 标量全族、0.7.4 Variant 23–25）
  同步到当前事实；「当前实现」清单里的 `Native 185 项 / 各 181 项` 改为 `191 / 187`，`live-interop`
  的链路数由六条改为八条（补上出站多块拆分与入站多块重组）。
- 库源码与公开 API 与 `0.7.4` 相同，本版只校订文档。

## [0.7.5] - 2026-12-15

### 修正

- `CONTRIBUTION.md` 第 9 条：删掉「递归嵌套数组才是永久非目标」的旧口径，改为「`element_type=24` 的异构
  Variant 数组与递归嵌套 Variant（深度上限 8 层）都在终态内」，并同步 BuiltInType 0–25 的数据范围、
  24 个节点的真实链路与 `docs/evidence/2026-12-15-variant-array-nesting/` 证据；`moon test --target all`
  的实测数字从 185/181 改为 191/187。
- 新增 `docs/evidence/2026-12-15-variant-array-nesting/README.md`：记录两个节点的断言、线上字节
  （`0x98 03 …` 与两层 `0x98 01 … 0x98 02 …`）、asyncua 拍平标量嵌套 Variant 的限制与复现命令。
- 库源码与公开 API 与 `0.7.4` 相同，本版只校订文档。

## [0.7.4] - 2026-12-15

### 新增

- BuiltInType 23/24/25 作为 Variant 的值：`uabinary/variant.mbt` 新增 `Variant::DataValue`
  （23）、`Variant::Nested`（24）、`Variant::DiagnosticInfo`（25）三个分支与
  `VariantNested` 包装结构（打破递归），`is_supported_variant_type` 上限由 22 提到 25；
  由于依赖 `oilleelssq-wq/moonua@0.3.0` 没有这三个分支（`VariantValue` 无 Variant 变体、
  `read_variant_scalar` 对未知类型抛 `UnsupportedType`），这三类值改由本项目本地编解码。
- 异构 `Variant[]`：`element_type=24` 的数组允许元素各自不同类型，构造入口
  `variant_array_variant(values)`；解码时该类型数组的元素不再被额外包一层 `Nested`，元素本身
  可以再是 Variant 数组，形成真正的递归嵌套。
- 递归嵌套深度上限：公开常量 `MAX_VARIANT_NESTING = 8`，第 9 层解码/校验返回
  `uabinary: Variant nesting exceeds 8 levels`，不做静默截断。
- DataValue 容器改为本地编解码：值里可以装嵌套 Variant，保留原有的保留位与皮秒校验报错文案。
- 真实链路：`scripts/run_test_server.py` 增 `Demo.BuiltinVariantArray`（三元素异构 `Variant[]`）与
  `Demo.BuiltinVariantNested`（元素本身是 `Variant[]` 的两层嵌套）两个节点，
  `examples/live_read_builtin_types` 期望表加两行并在同一次 Read 内比对；真实 asyncua 1.1.8
  上线字节为 `0x98 03 …`（数组|24）与 `0x98 01 … 0x98 02 …`（两层 24），日志
  `docs/evidence/2026-12-15-variant-array-nesting/`；CI `live-interop` 断言同步改为 24 行。
- 测试：`uabinary` 新增 6 条用例（嵌套 Variant 标量字节、异构 `Variant[]`、两层嵌套数组、
  9 层链被拒、DataValue 内嵌嵌套 Variant、DiagnosticInfo 装在 Variant 里）；native 191、其余三后端 187。

### 修正

- `CONFORMANCE.md` 第 3/5/7/9 节：数据范围由「BuiltInType 0–22」改为「0–25 含 23/24/25 作为 Variant
  值、异构 `Variant[]` 与递归嵌套 Variant（上限 8 层）」，删除第 9 节「递归 Variant、嵌套数组及
  BuiltInType 23–25 永久不做」条目，第 5 节「矩阵与嵌套数组的区分」改写为「矩阵与嵌套 Variant 的区分」
  并说明二者都在终态内，第 7 节新增 Variant 嵌套深度限额行。
- `README.md` / `README_EN.md` / `DELIVERY.md` / `docs/ROADMAP.md`：能力表、数据访问类型、测试数与
  版本叙述同步到 `0.7.4`。
- `PROVENANCE.md`：编解码归属改为如实描述——0–22 标量与同质数组仍委托 MoonUA，23/24/25、
  `element_type=24` 数组、递归嵌套与 DataValue 容器为本地实现。

## [0.7.3] - 2026-12-14

### 新增

- BuiltInType 标量全族真实链路：`scripts/run_test_server.py` 为 21 个标量族各建一个节点
  （布尔、有/无符号各宽度整数、Float、Double、String、DateTime、Guid、ByteString、NodeId、
  ExpandedNodeId 的「带 NamespaceUri」与「纯索引」两种形态、StatusCode、QualifiedName、
  LocalizedText、ExtensionObject），新增 `examples/live_read_builtin_types` 在一次 Read 内解码
  并逐条比对服务器发布值，日志 `docs/evidence/2026-12-14-builtin-type-coverage/`；已串入 CI
  `live-interop`，22 行 PASS 逐行 `grep` 断言。
- `scripts/preflight_asyncua_xmlelement.py`：记录 asyncua 1.1.8 无法编码 XmlElement 变体
  （`variant_to_binary` 抛 TypeError），这份预检是第 5 节把该族留在 Partial 的依据。
- 确认回执的确认区间真实链路：node-opcua 2.191.0 oracle 增加固定 NodeId `ns=1;s=Demo.AckProbe`
  的只读变量，新增 `examples/live_publish_results`——同一个订阅下 Publish 三次，Good 把
  `acknowledged_through` 推进到序号 1 且 pending 归零，`BadSequenceNumberUnknown`（`0x807A0000`）
  不推进且条目保持 pending；日志 `docs/evidence/2026-12-14-publish-results/`。

### 修正

- `CONFORMANCE.md` 第 5 节：Variant 行按实测重写——除 `Null`、`XmlElement` 外的标量族改记
  Supported，证据列点名 `docs/evidence/2026-12-14-builtin-type-coverage/`；这两族留在 Partial
  并写明受控服务器构造不出的原因。`ExpandedNodeId` 行同样按实测改记 Supported。
- 第 3 节通知载荷行、第 4.5 节 Publish 行、第 8 节第 3、4 项按 A2 的实测更新：确认区间不再记作
  缺口，只保留 `Bad_SequenceNumberInvalid` 分支的单测说明。
- `CONTRIBUTION.md` 与 `docs/ROADMAP.md` 里「其余 BuiltInType 标量只有单测」的表述同步改为
  「已覆盖的族 + 仍缺的两族」。

## [0.7.2] - 2026-12-14

文档校订版本。库源码与公开 API 与 `0.7.0` 一致。

### 修正

- README / README_EN / DELIVERY：`0.7.1` 只替换了安装锚点，正文仍写着「`0.6.1` 已于 2026-12-13 发布」与
  「`main` 已领先 `0.6.1`，随下一版本发布」，与已发布的 `0.7.0` 对撞。本次按 `0.7.0` 已发布的事实重写这两段，
  并写明 `0.6.1` 及更早的包不含事件监控、四类非数值标量探针与 StatusChangeNotification 真实链路。
- 证据目录：`docs/evidence/2026-12-11-read-metadata-ack/README.md` 与
  `docs/evidence/2026-12-12-event-local/README.md` 里「两个通知体只有单测」的表述补上历史注记并指向
  `docs/evidence/2026-12-14-statuschange-local/`，避免被读成当前状态。

## [0.7.1] - 2026-12-14

文档校订版本。库源码与公开 API 与 `0.7.0` 完全一致，无破坏性变更；重发只为让注册表包内的安装命令
与当前版本一致。

### 修正

- README / README_EN / DELIVERY：`Duckweed/moon-opcua-client@0.6.1` 的安装锚点与「仓库当前版本为 `0.6.1`」
  声明在 `0.7.0` 发版时漏改，本次对齐到 `0.7.1`。`scripts/check-release.ps1` 在 CI 的 release metadata
  作业拦下了这处不一致（run `#72`，`a250596`）。

## [0.7.0] - 2026-12-14

### 新增

- Event 通知的真实链路：`services/subscription.mbt` 的 `MonitoredItem` 增加 `attribute_id` 与
  `event_filter`，可按属性 12（EventNotifier）监控并用 EventFilter 选字段（select clause 为
  内联 `SimpleAttributeOperand` 结构，WhereClause 为内联空 ContentFilter）；`examples/live_subscription`
  在 Server 对象上建事件监控项并解码真实 EventNotificationList，断言 Severity/SourceName/Message
  （`docs/evidence/2026-12-12-event-local/`），`scripts/run_subscription_bucket_harness.py`
  同步断言并已串入 CI。受控服务器新增事件发生器（每 300 ms 一次）。
- Variant 非数值标量的真实链路：受控服务器新增 NodeId、StatusCode、LocalizedText、QualifiedName
  四个标量节点，`examples/live_read` 在一次 ReadResponse 内解码并逐条比对服务器发布值，
  CI 逐条 `grep` 断言（`docs/evidence/2026-12-14-scalar-coverage/`，同一探针更早一份输出在
  `docs/evidence/2026-12-13-scalar-coverage/`）。
- StatusChangeNotification 的真实链路：受控服务器在 `OPCUA_STATUSCHANGE=1` 下于订阅建立后每 0.8 s
  入队 `BadTimeout`，绕开 asyncua 1.1.8 `has_published_results` 漏检后由正常发布路径带出；
  `examples/live_subscription` 在真实 UA-TCP 链路上解出 `status=0x800B0000`（`2148139008`），
  并验证同一 Publish 响应可同时携带 Event / DataChange / StatusChange 多个 body
  （`docs/evidence/2026-12-14-statuschange-local/`），`scripts/run_subscription_bucket_harness.py`
  同步断言并已串入 CI。

### 修正

- 符合性口径对齐：`CONFORMANCE.md` 第 5 节不再写「拒绝 Null」——`Null` 是 BuiltInType 0，可编解码、
  目前只有单测；同时把 Variant 拆成 Supported（已有真实链路的那批类型）与 Partial（其余 BuiltInType）
  两行，使每行的证据面与声明面一致；第 8 节把 Event 与 StatusChange 都从「仍缺真实链路」清单移出
  （StatusChange 于 2026-12-14 补齐，见 §「新增」末条）；
  第 3 节补「终态指协议范围封闭，不指证据覆盖率 100%」的定义，第 5 节补矩阵与递归嵌套数组的区分。
- 版本口径：事件监控的条目原先记在 `## [0.6.0]`，但 `v0.6.0` 与 `v0.6.1` 的 `services/subscription.mbt`
  都不含 `event_filter`，故移入本节；README、README_EN、DELIVERY、ROADMAP 与申报书的
  「发布内容与 main 一致」表述同步改为「`main` 领先 `0.6.1`，随下一版本发布」。
- 测试数：README、README_EN、CONTRIBUTION 的 184/180 更正为本机实测的 185/181。

## [0.6.1] - 2026-12-13

文档校订版本。库源码与公开 API 与 `0.6.0` 完全一致，无破坏性变更；重发只为让注册表内的 README 与仓库当前状态一致。

### 修正

- README / README_EN：把 Renew 从「仅单测覆盖、无真实链路证据」改为实际状态（`channel=6 token 13 -> 14`，
  证据 `docs/evidence/2026-12-12-renew-local/`）；测试数 183/179 更正为 184/180；CI 记录更新为
  run `49091567944`（`e41aca3`，五作业全绿）。
- CONFORMANCE 第 8 节：把 Renew 与 FailBack 从「证据补齐」缺口清单移出并注明完成版本；剩余缺口改为
  Event/StatusChange、确认回执的确认区间、入站乱序/重放、通知陈旧/跳跃、分桶常驻接收循环、`A` 中止块触发源。
  （该清单是 `0.6.1` 当日的记录；Event 随后在 `main` 补齐真实链路，`[Unreleased]` 中已从缺口移除，
  StatusChangeNotification 单列并注明原因。）

## [0.6.0] - 2026-12-13

### 破坏性变更

- 六个服务响应结构新增 `diagnostics : Array[DiagnosticInfo]`：`WriteResponse`、`BrowseResponse`、
  `BrowseNextResponse`、`ActivateSessionResponse`、`CreateMonitoredItemsResponse`、
  `DeleteSubscriptionsResponse`。直接构造这些结构的调用方需补 `diagnostics` 字段（可传空数组）；
  只做解码与字段读取的调用方不受影响。

### 新增

- 分桶队列与 FailBack 的真实链路断言：`examples/live_subscription` 在同一订阅下建两个监控项
  （Temperature handle 1、Pressure handle 2），桶长 2 且不 drain，连续写 Temperature 直到其桶
  溢出——实测 `dropped_oldest=1` 且 Pressure 桶的条目仍在；随后发一条 Publish 并把 socket 接收
  超时设为 150 ms，超时后 `FailBack` 策略返回 `FailedBack`、`failed_back_count()==1`，迟到的
  keep-alive 响应被消费使通道继续可用。新增 `scripts/run_subscription_bucket_harness.py` 并串入
  CI `live-interop`，证据在 `docs/evidence/2026-12-12-bucket-failback/`。
- OpenSecureChannel Renew 落地：`services/open_secure_channel.mbt` 新增 `renew_none`；
  `clientcore/handshake.mbt` 新增 `renew_channel` / `accept_renew_response`，在 `ChannelOpen`
  阶段沿用现有通道 id 发 OPN(Renew)，校验入站序号与 RequestId、替换令牌，并用新增的
  `renewing` 标志与在途服务请求互斥；`examples/live_read` 在会话激活后先续期再继续浏览与读写，
  CI 的 `live-interop` 增加 `Secure channel renewed: channel=` 断言。本机真实链路实测
  `channel=6 token 13 -> 14`，续期后同一会话继续工作，证据在
  `docs/evidence/2026-12-12-renew-local/`。
- 六个服务的响应诊断数组改为解码并暴露：`WriteResponse`、`BrowseResponse`、`BrowseNextResponse`、
  `ActivateSessionResponse`、`CreateMonitoredItemsResponse`、`DeleteSubscriptionsResponse` 都新增
  `diagnostics : Array[DiagnosticInfo]`，不再对非空 DiagnosticInfo 数组报「未实现」。解码统一走
  新增的 `uabinary.decode_diagnostic_info_array`（单响应上限 4096 条），夹具编码走
  `uabinary.encode_diagnostic_info_array`，因此解码后的响应可以原样写回。至此 Read、Publish 与
  其余六个服务对诊断信息的处理一致。

### 变更

- 收口 `v0.5.0` 之后的版本分叉。`v0.5.0` 指向 `74101e2`；截至 `955462c`，main 在标签之后
  另有四个提交：`879c52c`（文档：把标签提交与功能提交分开记）、`0da8faa`
  （`scripts/check-release.ps1` 在 Windows PowerShell 5.1 下补 UTF-8 BOM 与
  `-Encoding UTF8`）、`bfbd0ec`（空提交，用于重新触发 CI）、`955462c`（CI 安装步骤加固）。
  `git diff --name-only v0.5.0 955462c` 只列出 `CONFORMANCE.md`、`README.md`、`README_EN.md`、
  `scripts/check-release.ps1`、`.github/workflows/ci.yml`，**没有任何 `.mbt` 文件**，库源码与
  公开 API 与已发布的 0.5.0 一致，0.5.0 的能力声明不受影响。因此这里不为文档与 CI 变更单独发
  补丁版本，这些条目随下一版本并入对应版本段。
- CI：三处 `hustcer/setup-moonbit` 由 `@v1` 固定到 `@v1.22`，并传入 `GITHUB_TOKEN`
  （该 action 通过 GitHub API 解析发行版，共享 runner IP 上未认证请求会被限流）；
  `protocol matrix` 的 Windows 腿改为直接下载官方 `binaries/latest/moonbit-windows-x86_64.zip`
  与 `cores/core-latest.tar.gz` 并装到 `~/.moon`，带三次退避重试，装完立刻 `moon version --all`；
  Windows 矩阵项钉在 `windows-2022`。改动后 run `48977443590` @ `ecce11c` 五个作业全绿
  （含 `protocol matrix (windows-2022)`）。
- 说明 `0.5.0` 与 main 的差异边界：`0.5.0` 的库源码与 `955462c` 一致；本节的诊断数组改动是
  真正的库变更（六个响应结构新增字段），因此 main 的库源码此后领先已发布的 `0.5.0`。这些改动
  已并入本版本 `0.6.0`，破坏性变更见本节上方。

## [0.5.0] - 2026-12-11

数据类型范围、Read 元数据与订阅确认版。回应十二月黑客松初审第三次驳回（项目终态永久排除
Variant 数组、矩阵与 Float 等标量，读合法节点值会报错）：终态数据类型范围明确为
BuiltInType 0–22 标量、同质一维数组（含显式类型空数组）与带维度校验的多维矩阵；本轮同时
补齐 Read 响应元数据、Event/StatusChange 通知解码与 Publish 序列号确认。

**破坏性变更**：`uabinary.DataValue` 新增 `source_timestamp` / `server_timestamp` /
`source_picoseconds` / `server_picoseconds` 四个字段；`DataChangeNotification` 新增
`diagnostics`；`ReadResponse` 新增 `diagnostics`；`PublishResponse` 新增 `notifications` 与
`diagnostics`。直接构造这五个结构的调用方需补字段，或用新增的 `uabinary.data_value(value, status)`
构造只带值与状态码的 DataValue。只做解码与读取的调用方不受影响。

### 新增

- Read 响应元数据对外暴露：`uabinary.DataValue` 暴露源/服务时间戳（UA DateTime ticks）与两组
  皮秒，`decode_data_value` 不再把时间戳消费后丢弃；`ReadResponse` 增加
  `diagnostics : Array[DiagnosticInfo]`，非空时解码而不是以「DiagnosticInfo 未实现」拒绝，
  单响应上限 4096 条。新增 `uabinary/diagnostic_info.mbt`：DiagnosticInfo 七个字段全量解码与
  编码，嵌套深度上限 8 层，保留编码位与超限显式拒绝。
- 订阅通知解码补全：`services/subscription.mbt` 按 DefaultBinary 编码 id 分派 NotificationData
  （DataChangeNotification 811、EventNotificationList 916、StatusChangeNotification 820），
  未知类型显式拒绝。`PublishResponse` 保留逐体顺序的 `notifications`，同时保留聚合的
  DataChange 视图；新增 `PublishResponse::events` / `status_change` / `sequence_number`。
  修正示例编码器此前把 DataChangeNotification 的数据类型 id 809 当成 ExtensionObject TypeId 的
  问题，改为 811。
- Publish 序列号确认闭环（发送侧）：新增 `clientcore/acknowledgement.mbt`。`AcknowledgementLedger`
  记录尚未确认的序号、按升序在下次 Publish 携带、断线后重发、服务器确认后不再投递，并对
  Good / Bad_SequenceNumberInvalid（0x80880000）/ 其他状态分别处理；服务器返回空 `results`
  时保留待确认状态，不假装已确认。
- Native socket 级单测：`transport/tcp_stub.c` 增加仅测试使用的 loopback 监听/接受辅助，
  `transport/transport_wbtest.mbt` 在真实 loopback 连接上覆盖接收超时、对端关闭、半帧截断
  三条失败路径，不再只依赖 Python 桩 harness。
- 真实链路证据：`examples/live_read` 先写入携带源时间戳的 DataValue 再以
  `TimestampsToReturn::Both` 回读，断言源时间戳逐 tick 相等、服务时间戳落在本次运行窗口、
  诊断数组长度为 0；`examples/live_subscription` 在收到 DataChange 后的下一次 Publish 携带确认。
  原始输出存于 `docs/evidence/2026-12-11-read-metadata-ack/`，其中服务器日志
  `03-server-ack.log` 独立记录 `publish request with acks [SubscriptionAcknowledgement(...)]`。
  `scripts/run_test_server.py` 新增 `OPCUA_ACK_TRACE=1` 开关（默认关闭）用于打开该服务器侧日志。
- 补齐 OPC UA Variant 数据访问范围：支持 BuiltInType 0–22 标量、同质一维数组（含显式类型空数
  组）及带维度校验的多维矩阵；拒绝嵌套或混合类型数组、非法维度和越界标量。四后端往返测试覆盖
  上述类型，受控 asyncua 服务器真实读取 Float[3] 与 Float[2,2]。

### 变更

- 四后端复跑计数（2026-12-11 本机）：Native 183/183，JavaScript/Wasm/Wasm-GC 各 179/179，失败 0。
- 范围口径统一：BuiltInType 0–22、同质一维数组、显式类型空数组、多维矩阵四项同时出现在
  `CONFORMANCE.md` §3 与 §5、`docs/ROADMAP.md`、`README.md`、`README_EN.md`、`DELIVERY.md` 六处，
  表述一致；代码与注释中不再保留「数组/矩阵被拒绝」一类说法。
- `CONFORMANCE.md` §4.2 的 Native TCP 行由 Partial 改判 Supported（socket 级单测落地后不再缺自动
  测试）；§5 的 DataValue 由 Partial 改判 Supported，新增 DiagnosticInfo 行；§4.5 Read 与 Publish
  行同步本轮能力与限制；§7 增确认台账窗口与 DiagnosticInfo 解码限额两行；§8 重写为剩余缺口
  （Event/StatusChange 真实链路、确认区间、Renew、乱序重放、FailBack、分桶接线、A 中止块、
  其余服务响应诊断数组）；§9 的递归 DiagnosticInfo 从永久非目标中移除，改为「已实现，深度上限 8 层」。
- `docs/ROADMAP.md`：Read 元数据、Native socket 级单测两行改判已完成；Event/StatusChange 与确认
  闭环一行拆分说明已完成部分与剩余缺口，状态为进行中；Renew、入站乱序、通知序号陈旧、FailBack
  四行补写「缺什么」；新增「其余服务响应的诊断数组」一行。
- 符合性口径收敛为「最终范围 + 范围内加深 + 永久非目标」三分法，回应十二月黑客松初审第二次驳回
  （申报书把证书链与加密写成后续里程碑，与本仓 `CONFORMANCE.md` §9、`docs/ROADMAP.md` 的永久非目标矛盾）：
  - `CONFORMANCE.md` §3 改为**最终符合性目标（项目终态）**，明确服务集合是封闭列表、安全配置终态即
    `None` + 匿名，并补入通知载荷、资源限制与失败行为、认证测试三个维度；§4.1 收紧 Planned /
    Out of scope 定义，规定同一能力不得同时出现在 §8 与 §9。
  - 端点发现（GetEndpoints / FindServers）保持永久非目标。Variant 数组与未列标量类型曾在
    2026-12-09 被判为永久非目标；该判断已被 2026-12-11 的实际实现取代：当前终态纳入
    BuiltInType 0–22、同质一维/空数组及多维矩阵，仅递归 Variant、嵌套数组和 BuiltInType 23–25
    保持永久非目标。
  - `docs/ROADMAP.md` 增范围纪律说明，两行状态改判永久非目标；`README.md`、`README_EN.md`、
    `DELIVERY.md` 的边界段同步，DELIVERY 里已完成的 RequestHandle 关联与 open62541 交叉验证不再列为
    Planned。
- 关闭「`live-interop` 未在 GitHub runner 实跑」这一长期缺口记录：2026-12-09 核实该 job 已在
  ubuntu runner 实跑通过——run `48332788552` @ `d33f941` 全部 17 个 step success，八条链路
  （读写、重连、重放、订阅生命周期、坏码、出站多块拆分、入站多块重组、KeepAlive 存活）逐条
  success；此前 run `48314408182` @ `15c9860` 与 run `48312027320` @ `bd109cf` 同样通过。
  `CONFORMANCE.md`（§4.6 两行、附录新增 runner 实跑记录表）、`docs/ROADMAP.md`（该行由阻塞改判
  已完成）、`README.md`、`README_EN.md`、`DELIVERY.md`、`CONTRIBUTION.md` 与
  `docs/evidence/2026-12-08-live-interop-local/README.md` 同步；本机复跑记录保留为历史对照。
- 清掉三处与当日事实矛盾的残留表述（2026-12-10 历史快照）：`DELIVERY.md` 与 `CONTRIBUTION.md` 的
  测试计数从 141/140 更新为当日本机复跑的 **native 156/156、js/wasm/wasm-gc 各 155/155**；
  `CONTRIBUTION.md`「删除后语义」与 `PROVENANCE.md` 中 open62541「本轮未执行、不构成互操作证据、
  留待第三套实现」的旧口径改为**已在公开 CI 从源码构建并跑通**（run `48308550400` @ `e4fe801`），
  本机未构建与 `docker/` 备用路径未执行的事实保留；`PROVENANCE.md` 互操作段由只列 asyncua 一套
  改为三套栈并列，`CONTRIBUTION.md` 亮点第 6 条同步为三套独立实现。
## [0.4.0] - 2026-12-09

第三套独立实现接入版。open62541 `v1.3.19` 在公开 CI 从源码构建并跑通交叉验证，
互操作证据至此覆盖 asyncua 1.1.8、node-opcua 2.191.0、open62541 三栈。
该路径暴露的四个客户端缺陷全部修复——它们在两栈互操作时从未触发。

**破坏性变更（从 0.3.0 升级必读）**：`ResponseHeader` 新增 `string_table : Array[String]`，
`CreateSessionResponse` 新增 `anonymous_policy_id : String?`。直接构造这两个结构的
调用方需补上新字段；只做解码与读取的调用方不受影响。

### 新增

- open62541 第三实现交叉验证接入 CI 并实跑通过。新增 `scripts/open62541/demo_server.c`（自写最小 oracle，节点集与 node-opcua oracle 对齐）与 `scripts/open62541/build_and_run.sh`（源码 amalgamation 构建，CI 与本机同一条路径），新增作业 `open62541 third-implementation cross-check`。首次全绿 run `48308550400` @ `e4fe801`，Browse → Read 23.5 → Write 25.75 → 回读 25.75 → CloseSession 五个断言逐条校验，日志上传为 artifact。至此互操作证据覆盖 asyncua 1.1.8、node-opcua 2.191.0、open62541 v1.3.19 三套独立实现。
- `services` 新增 `ua_datetime_from_unix_millis` 与 `unix_millis_from_ua_datetime`，纯函数、四后端可测；`transport` 新增 `wall_clock_ms`（Windows 用 FILETIME 减纪元偏移，POSIX 用 `CLOCK_REALTIME`），与单调的 `now_ms` 明确区分。
- `CreateSessionResponse` 新增 `anonymous_policy_id` 字段，解码时从 EndpointDescription 捕获服务器公布的匿名 UserTokenPolicy 名；`ClientSession` 新增 `anonymous_policy_id()` 与 `anonymous_policy_or(fallback)`。
- `ClientSession::begin_activation` / `active_request_header` / `begin_close` 新增可选标签参数 `timestamp~`（默认 0，仅适用于离线夹具），使无时钟的纯编排层也能由调用方注入真实 UA DateTime。既有调用保持兼容。

### 变更

- CI：run `48774662326` @ `47cb104` 五个作业全 success（`protocol matrix` ubuntu/windows、`release metadata`、`open62541 third-implementation cross-check`、`live OPC UA …` 17 步），2026-12-11 经 GitHub API 核实。
- 测试与实现分离：原先内联在 26 个实现文件里的 145 条 `test` 全部移入同包的白盒测试文件 `*_wbtest.mbt`，实现文件不再含测试块；只被测试调用的 13 个私有辅助函数（`test_chunk`、`test_sym_frame`、`browse_next_reference_wire`、`push_browse_string`、`connect_error`、`connect_timeout_error`、`fixture_reference`、`browse_response`、`browse_next_response`、`open_test_channel`、`make_liveness`、`fake_item`、`handles`）随之移入对应测试文件。断言与用例内容逐条保持不变。
- `ResponseHeader` 新增 `string_table : Array[String]` 字段，编解码对称。构造该结构的调用方需补上此字段。
- 服务响应的 TypeId 不匹配错误现在附带实际收到的 TypeId；若收到 ServiceFault（397），额外以十六进制报出 `service_result`，覆盖 CreateSession / ActivateSession / Browse / BrowseNext / CloseSession / OpenSecureChannel / Read / Write。相应有 6 条既有断言文案更新。
- `transport::now_ms` 统一为单调时钟。此前 Windows 返回 FILETIME 墙钟、POSIX 返回 `CLOCK_MONOTONIC`，同一函数在两种系统上语义不同；改用 `GetTickCount64` 后，deadline 与 KeepAlive 的差值不再受系统改时间影响。

### 修复

以下四条均由 open62541 第三实现暴露，asyncua 与 node-opcua 互操作时不会触发：

- ResponseHeader 拒绝非空 StringTable（`non-empty StringTable is not implemented`）。StringTable 只承载 locale 标识，不参与已实现服务的语义，现予保留，解码上限 4096。
- ResponseHeader 把 **null** StringTable（长度 -1）当成超大计数拒绝。open62541 正是这么编码的；现按仓内既有 `null_as_empty` 约定视为无 locale，上限检查后置。
- RequestHeader.timestamp 写死 0（即 1601 年），open62541 回 `Bad_InvalidTimestamp`（0x80230000）。11 个联网示例共 21 处直接构造点、以及 clientcore 内部 3 处，改为真实 UTC 时间戳。
- ActivateSession 的 policyId 写死 `"anonymous"`，open62541 回 `Bad_IdentityTokenInvalid`（0x80200000）。改为回传服务器公布的 PolicyId，取不到时才退回 `"anonymous"`。

另外两条同属健壮性、与 open62541 无直接关系：

- `create_session` / `read` / `write` / `subscription` 四处数组长度读取器统一接受 null 数组（-1）为空，超大计数仍拒绝，错误措辞改为 `oversized`。
- `BrowseDirection` 与 `PublishTimeoutPolicy` 由 `pub enum` 改为 `pub(all) enum`。此前两个枚举的变体在包外只读，调用方无法构造任何方向或超时策略：`BrowseDescription` 虽是 `pub(all) struct`，其 `browse_direction` 字段却无法由外部赋值；`FailBack` 策略同理无法选用。线格式编码本就覆盖 Forward/Inverse/Both 与两种策略，本次只放开构造可见性，不改任何编码与运行时行为。该问题由测试分离暴露：测试移入白盒文件后，库构建不再看到测试侧的构造，`--deny-warn` 直接报 `unused_constructor`。

### 工程

- 新增 `scripts/check-release.ps1` 并接入 CI `release metadata` 作业，补齐本仓此前缺失的发布一致性检查。校验 `moon.mod` 版本、CHANGELOG 最新正式版本段、中英 README 与 `DELIVERY.md` 的安装锚点及版本声明、`CONFORMANCE.md` 的符合性基线版本；按锚点匹配，不误伤上游 `oilleelssq-wq/moonua` 与 asyncua、npm 等第三方版本号。
- open62541 交叉验证步骤失败时输出 `::error` 注解，带上日志末三行，Checks API 可直接读到真因，不必展开网页日志；断言改为逐条循环，缺哪条报哪条。该步骤显式 `set +e`，因为 GitHub 的 `shell: bash` 自带 `-e`，否则注解分支走不到。
- 本轮四后端计数：Native 156/156，JavaScript/Wasm/Wasm-GC 各 155/155，失败 0。

## [0.3.0] - 2026-12-09

> 本节条目已随 `0.3.0` 发布到 Mooncakes；此前的 `0.2.0` 不含以下内容。

### 新增

- Session 生命周期补齐响应 `RequestHandle` 关联：新增 `begin_create_with_handle`，ActivateSession 与 CloseSession 自动记录预期句柄；错配或迟到响应进入 Failed 并返回明确错误，新增 Create/Activate 两条负向回归测试，兼容入口 `begin_create` 保持原行为。
- 所有真实链路示例的 CreateSession 均切换到 `begin_create_with_handle`，使公开 CI 的实际会话链路也执行响应句柄关联；补 CloseSession 错配与 UInt32 越界负向测试。
- 本轮四后端严格检查与测试通过：Native 145/145，JavaScript/Wasm/Wasm-GC 各 144/144。

- 标准符合性整改：根目录新增 `CONFORMANCE.md`，逐 Part 固定规范基线（Part 2/3 1.05.06、Part 4/6 1.05.07，访问日期 2026-12-08），固化目标符合性终点、能力矩阵、数据类型与编码范围、安全能力范围、资源限制与失败行为、后续里程碑与永久非目标；状态定义区分 Supported / Partial / Planned / Out of scope，Supported 须同时具备实现、自动测试与真实互操作证据。
- README 中英顶部补可验收目标声明与 `CONFORMANCE.md` 链接，明确 Native 为真实网络客户端、JavaScript/Wasm/Wasm-GC 仅编译验证纯协议核心且不提供 socket I/O；`DELIVERY.md`、`PROVENANCE.md`、`CONTRIBUTION.md` 同步基线链接与第二实现状态。
- 首轮整改无协议代码变更；四后端门禁现场复跑：`moon fmt --check` 无改动，四后端 `check --deny-warn` 通过。

### 第三轮：可复现材料与证据补记（2026-12-08）

- open62541 第三实现交叉验证的可复现材料落地：`docker/Dockerfile`、`docker/docker-compose.yml`、
  `scripts/open62541/run_open62541_server.ps1` 与 `scripts/open62541/README.md`；固定 open62541
  tag `v1.3.19`（MPL-2.0），端点 `opc.tcp://127.0.0.1:4842`，None 策略、匿名，避开 4840/4841。
  本机无 docker、cmake 与 MSVC `cl`，pip 无 open62541 包，**脚本就绪但本轮未执行**，不构成互操作证据；
  启动脚本前置检查工具链，缺失时明确报「未执行」而非静默失败。
- 六条 `live-interop` 链路按 CI 等价命令在本机串行复跑，原始输出与墙钟耗时存入
  `docs/evidence/2026-12-08-live-interop-local/`：live_read 1371 ms、重连 12896 ms、重放 11673 ms、
  订阅生命周期 5820 ms、坏码 4146 ms、KeepAlive 存活 12290 ms，合计约 48196 ms，六条均 PASS；
  `live-interop` job 仍未在 GitHub runner 实跑，runner 实跑缺口保留。
- CTT 口径统一：各文档明确「未参加 OPC Foundation 官方认证测试，不声称通过 CTT」；未新增认证主张。
- 本轮无协议代码与公共 API 变更，矩阵 Supported/Partial/Planned/Out of scope 结论不动；
  四后端计数保持 Native 127/127，JS/Wasm/Wasm-GC 各 126/126。

### 第四轮：发送侧多块 SecureConversation 拆分（2026-12-08）

- 发送侧多块拆分：`securechannel/conversation.mbt` 新增 `encode_symmetric_chunks`，
  `clientcore/handshake.mbt` 新增 `send_service_frames`，把大 MSG 按每块服务字节阈值拆为
  `C` 中间块 + `F` 终块；同一消息 RequestId 保持一致，SequenceNumber 逐块连续。既有
  `send_service` / `encode_symmetric_chunk` 单块路径签名与行为不变。
- 单测：续块序号连续、RequestId 一致、重组正文相等；多帧出站与响应归属关联；非法消息类型
  与零阈值拒绝。
- 真实链路：`examples/live_chunk` + `scripts/run_chunking_harness.py` 在受控 asyncua 1.1.8
  服务器写 `ns=2;s=Demo.Greeting` 400 字节 ASCII String，出站拆 20 块（19 `C` + 1 `F`），
  服务端重组落值后回读逐字节一致；本机 PASS，墙钟 2966 ms，原始输出见
  `docs/evidence/2026-12-08-chunking-local/`。harness 已串入 `live-interop` CI job。
- 矩阵该行保持 Partial：入站多块响应、`A` 中止块仍仅单测覆盖、未走真实链路；分块阈值当前为
  示例内固定小值，尚未绑定通道协商的 `ReceiveBufferSize`/`SendBufferSize`。
- 公共 API 为纯新增：`encode_symmetric_chunks`、`send_service_frames`、`string_variant`，
  既有签名未删未改；`pkg.generated.mbti` 已用 `moon info` 重新生成。
- 四后端门禁：`moon fmt --check` 通过；`moon check --deny-warn` 四后端通过；
  测试 Native 131/131，JS/Wasm/Wasm-GC 各 130/130（新增 4 条单测）。

### 第五轮：入站多块响应重组真实链路（2026-12-08）

- 入站重组：`securechannel/conversation.mbt` 新增 `reassemble_symmetric`，把一条响应的
  多个 `C` 中间块与 `F` 终块按到达顺序聚合；校验消息类型、通道令牌、RequestId 一致与
  SequenceNumber 逐块连续，拒绝 `A` 中止块、终块后再来块、缺终块与长度不一致。
  `clientcore/handshake.mbt` 新增 `accept_service_frames`，逐块喂入站序号跟踪后再把
  聚合正文与在途请求归属关联；既有 `accept_service_response` 单块路径签名与行为不变。
- 通道缓冲构造：`ClientHandshake::new_with_buffers` 显式声明 HEL 收发缓冲大小，`new`
  保持默认 65535；缓冲值校验在 UInt32 范围内。
- 单测：多块 `C,C,F` 聚合正文相等、单终块往返、RequestId 跨块变更拒绝、序号不连续拒绝；
  多帧响应归属关联（续块序号连续、RequestId 一致）。
- 真实链路：`examples/live_inbound_chunk` + `scripts/run_inbound_chunking_harness.py`
  在受控 asyncua 1.1.8 服务器以 HEL `ReceiveBufferSize=300` 读取只读 `Demo.LargeText`
  620 字节 ASCII String；服务端拆 3 块（2 `C` + 1 `F`），帧字节 300/300/154，序号
  6/7/8 连续；客户端重组解码值与节点值逐字节一致，本机 PASS，原始输出见
  `docs/evidence/2026-12-08-chunking-local/02-live_inbound_chunk.log`。harness 已串入
  `live-interop` CI job。
- 矩阵该行保持 Partial：`A` 中止块真实链路未触发（受控 asyncua 不支持传输中途主动发
  Abort）；出站分块阈值仍为示例内固定小值，未绑定通道协商缓冲；重组序号连续性按 +1
  校验，未覆盖 UInt32 回绕；入站仅在小缓冲 300 下验证一种 3 块响应。
- 公共 API 为纯新增：`reassemble_symmetric`、`accept_service_frames`、
  `new_with_buffers`，既有签名未删未改；`pkg.generated.mbti` 已用 `moon info` 重新生成，
  diff 为纯新增行。
- 四后端门禁：`moon fmt --check` 通过；`moon check --deny-warn` 四后端通过；
  测试 Native 136/136，JS/Wasm/Wasm-GC 各 135/135（新增 5 条单测）。

### 第六轮：出站分块阈值绑定协商缓冲（2026-12-08）

- 阈值绑定协商缓冲：`ClientHandshake::negotiated_payload_limit` 取 ACK 中对端接收容量
  （`send_buffer_size`）与本端 HEL 声明的发送缓冲的较小值；任一缓冲为 0 视为不限并忽略，
  都未给出正值时回落默认帧 `DEFAULT_CHUNK_FRAME_SIZE = 65535`，扣除 24 字节对称头开销
  （8 公共头 + 8 对称安全头 + 8 序号头）得到每块服务字节上限 65511。
  新增 `send_service_frames_negotiated` 走协商默认路径；既有
  `send_service_frames(body, max_payload)` 显式覆盖入口保留，供示例与测试强制固定阈值。
- 缓冲方向理顺：HEL 本端声明的 `ReceiveBufferSize` 是对端出站块上限的来源；本端出站阈值
  取自 ACK 对端接收容量，两个方向不混用。
- 单测：对端声明 300 → 服务字节上限 276，600 字节正文拆 3 块且每帧不超过 300；
  对端声明 0 → 回落 65511；ACK 尚未消费时报错；显式覆盖路径既有测试继续通过。
- 真实链路复测：出站 `run_chunking_harness.py` PASS，本机协商阈值实测 65511，显式 24 字节
  覆盖下 400 字节正文拆 20 块（19 `C` + 1 `F`），回读 400 字节逐字节一致；
  入站 `run_inbound_chunking_harness.py` PASS，3 块帧字节 300/300/154，序号 6/7/8，
  重组 620 字节一致，本端出站协商阈值实测 65511。前后对比：绑定协商值后显式覆盖链路块数
  不变（20 块）；若走协商默认阈值，400 字节正文单块即可容纳，不再拆块。
- 矩阵该行仍保持 Partial：阈值绑定缺口关闭；仍缺 `A` 中止块真实链路、重组序号 UInt32
  回绕、入站更大消息多段续块边界压测。
- 公共 API 为纯新增：`negotiated_payload_limit`、`send_service_frames_negotiated`、
  `DEFAULT_CHUNK_FRAME_SIZE`，既有签名未删未改；`pkg.generated.mbti` 已用 `moon info`
  重新生成，diff 为纯新增行。
- 四后端门禁：`moon fmt --check` 通过；`moon check --deny-warn` 四后端通过；
  测试 Native 139/139，JS/Wasm/Wasm-GC 各 138/138（新增 3 条单测）。

### 第七轮：重组序号回绕对齐与更大消息多档续块（2026-12-08）

- 序号回绕对齐：重组器连续性校验由裸 `+1` 改用与发送侧 `allocate_sequence` 同一的
  非零计数器规则（`next_u32_nonzero`）：序号从 1 起，`0xFFFFFFFF` 回绕到 1，跳过 0。
  规范备注：Part 6 中 `LegacySequenceNumbers=FALSE` 剖面为 0 起、回绕到 0，本实现
  未覆盖该剖面；当前 None 策略通道内发送侧与重组侧规则一致。
- 单测：`0xFFFFFFFE`、`0xFFFFFFFF`、`1` 三块跨回绕聚合通过，正文相等、末序号为 1；
  `0xFFFFFFFF` 后直接接 `2`（跳过回绕值 1）仍被拒绝。
- 更大消息多档续块：受控服务器 `Demo.LargeText` 加长到 2500 字节 ASCII；入站示例的
  `ReceiveBufferSize` 改为 CLI 参数，harness 跑 300 与 1024 两档对照。300 档拆 10 块
  （9 `C` + 1 `F`），帧字节 300×9 + 102，序号 6–15 连续；1024 档拆 3 块
  （2 `C` + 1 `F`），帧字节 1024/1024/586，序号 4–6 连续；两档重组解码值均与节点值
  逐字节一致，大缓冲档块数更少。重组按到达顺序逐块追加，峰值内存约等于整条消息大小。
- 矩阵该行仍保持 Partial：序号回绕与更大消息续块缺口关闭；仅剩 `A` 中止块真实链路
  （受控 asyncua 不支持传输中途主动发 Abort）。
- 公共 API 为纯新增：`next_u32_nonzero`，既有签名未删未改；`pkg.generated.mbti` 已用
  `moon info` 重新生成，diff 为纯新增行。
- 四后端门禁：`moon fmt --check` 通过；`moon check --deny-warn` 四后端通过；
  测试 Native 141/141，JS/Wasm/Wasm-GC 各 140/140（新增 2 条单测）。

### 第八轮：node-opcua 第二实现中止块触发探测（2026-12-08）

- 探测工具：`scripts/node-opcua/probe_abort_frames.mjs` 裸 UA-TCP 探针（手工编 HEL、解析
  回帧头/ERR 状态码与 Reason）；oracle 服务器脚本新增环境变量限额挂钩
  （`OPCUA_MAX_MESSAGE_SIZE` / `OPCUA_MAX_CHUNK_COUNT` / `OPCUA_RECEIVE_BUFFER_SIZE` /
  `OPCUA_SEND_BUFFER_SIZE`，经 `transportSettings.adjustTransportLimits` 注入；未设置时
  保持 node-opcua 默认限额，不影响既有 `live_crosscheck` 交叉验证）。
- 实测结论：默认限额未知令牌单块 MSG、夹紧 `maxMessageSize=300` 单块超限（整帧 424 字节）、
  `C`+`F` 双块续块三个场景，网线上均未出现分块类型 `0x41`（A，Abort）。大小守卫触发时回
  ERR `0x80800000 BadTcpMessageTooLarge`，Reason 原文
  `max message size exceeded: 300 : total message size 424 `；安全策略/令牌校验失败回
  ERR `0x80820000 BadTcpInternalError`；ERR 之后服务端断开连接。node-opcua 2.191.0
  不主动发送 UA-TCP `A` 中止块。
- 口径收紧：连同受控 asyncua 1.1.8 不支持传输中途主动发 Abort 的既有记录，两个主流独立
  实现均缺主动触发源；本仓接收侧已具备 A 块识别与部分缓冲释放能力（`uatcp/chunk_assembler.mbt`，
  单测覆盖），缺的是真实触发源而非解析能力。矩阵该行保持 Partial，状态归类不改。
- 本轮无协议代码与公共 API 变更；四后端门禁复跑：`moon fmt --check` 通过，
  `moon check --deny-warn` 四后端通过；测试 Native 141/141，JS/Wasm/Wasm-GC 各 140/140。

### 第二轮证据补全（2026-12-08）

- 第二独立实现交叉验证：`scripts/node-opcua/` 新增 node-opcua 2.191.0 本地 oracle 服务器脚本 `run_node_opcua_server.mjs` 与复现 `package.json`（`npm install node-opcua@2.191.0`，`node_modules/` 不入库）；`examples/live_crosscheck` 对该栈跑通 Browse → Read → Write 25.75 → 回读 25.75 → CloseSession，输出 `Cross-check PASS`。
- 真实链路坏 StatusCode：`examples/live_badcode` 与 `scripts/run_read_write_badcode_harness.py` 在受控 asyncua 1.1.8 服务器复现三类拒绝路径——读不存在节点 `ns=2;s=Does.Not.Exist` 返回 BadNodeIdUnknown `0x80340000` 且会话可继续复用；写只读变量 `Demo.Pressure` 返回 BadUserAccessDenied `0x801F0000`，逐节点结果保序；删未知 subscription id 999999 返回 BadSubscriptionIdInvalid `0x80280000`，坏码保留在结果数组。harness 只校验坏码严重位 `0x80000000` 置位，不硬编码精确码值。
- NodeId 编码扩展：`uabinary/node_id.mbt` 新增 Guid、ByteString 标识符变体的解码与请求头回显编码，覆盖服务端会话令牌（Guid sessionId、ByteString authenticationToken）；null ByteString nonce 与 null activate count 解码按既有先例容错为空数组/0。
- CI：`run_liveness_harness.py` 串入 `live-interop` job，与既有三条链路串行执行，复用 `127.0.0.1:4840` 避开端口冲突；job 尚未在 GitHub runner 实跑，本机按 CI 等价命令复跑 PASS。
- 多块 Secure Conversation：核查发送侧只有单终块（`F`）封装路径，不支持把大 MSG 拆成中间块（`C`）；该行保持 Partial，限制栏写明「发送侧不支持拆分，仅重组侧有实现」。响应 RequestHandle 关联校验仍为 Planned，本轮未做。

- 订阅生命周期端到端示例 `live_subscription_lifecycle`：一次连接内依次 CreateSubscription、CreateMonitoredItems（Temperature）、收初始 DataChange、DeleteSubscriptions，删除后再做有界静默观察；`run_subscription_lifecycle_harness.py` 在受控 asyncua 服务器上逐项断言订阅 id、监控项 id、DataChange 值、删除结果 Good，以及删除后窗口内零通知，并已串入 `live-interop` CI job。本机实跑：`Subscription created: id=78` / `Monitored item created: id=112` / `DataChange: client_handle=1 value=23.5` / `Subscription deleted: status=Good` / 观察 1 轮 0 通知，harness PASS。
- 文档新增自研与复用边界口径（README 与 README_EN）：按源码行数列出各层自研量与 `uabinary` 适配层占比，说明仅 Variant/DataValue/StatusCode 编解码复用 MoonUA，NodeId 四种编码形式与帧/序号/服务编排均为本地实现。
- 连接阶段非阻塞 connect 加 deadline，超时映射为明确错误；`ReconnectPolicy`/`ReconnectPlanner` 提供最大次数、指数退避与可取消决策，重连后重建 SecureChannel 与 Session；受控 asyncua 服务器被杀掉再拉起后由 `run_reconnect_harness.py` 复现重连链路。
- Subscription 最小闭环：CreateSubscription（787/790）、CreateMonitoredItems（751/754）、Publish（826/829）DataChange 通知解码、DeleteSubscriptions（847/850）；`PublishResponse::matches_subscription` 按订阅 id 校验归属，监控项结果数配对，坏状态码原样保留；`live_subscription` 在受控服务器上跑通数值变化通知。
- 通知序列号追踪：重复序号去重、低于已投递序号判陈旧、跳跃上报缺失区间；Publish deadline 绑定 Native socket 接收超时，超时返回明确错误；KeepAlive 空闲窗口判定，失活交回既有重连策略。
- 有界通知队列：单监控项队列满时丢弃最旧（对应 `discardOldest=true`）；单次 Publish 通知数超上限整批拒绝，不静默丢弃跨项事件。
- socket 边界探针与本地桩 harness：复现连接 deadline 超时、握手期对端关闭、半帧截断；桩只演示传输层关闭/截断路径，真实服务器 TLS/安全策略失败模式不在覆盖范围。
- KeepAlive 超时联动重连规划：`SubscriptionLiveness` 把空闲超时接到 `ReconnectPlanner`，超时记一次失败并按退避重试；重连期间再次超时继续计入预算，耗尽与取消为终态；链路恢复后重置预算并允许发请求。
- 通知队列按监控项分桶：桶满只丢弃本桶最旧，不挤占其他桶；`PendingPublishRegistry` 明确 Publish 超时处置，`Requeue` 把条目连同原始 body 与归属标签按顺序移入有界重排队列，重连后由宿主按序回放，`FailBack` 返回明确失败；拒绝负、重复与未知请求句柄，重排队列超上限时该条目转为 FailBack 并报容量错误。核心只保序、保 body、保标签，新句柄分配、请求头重建、重编码与 deadline 重新 arm 归宿主。
- KeepAlive 超时到重连的端到端示例 `live_liveness`：Publish 循环把活动时间接入 `SubscriptionLiveness`，空闲超时后按退避关闭链路并重新 connect，重建 SecureChannel、Session、订阅与监控项，监督器 recovered 后继续接收 DataChange；`run_liveness_harness.py` 在受控服务器掉线后断言重建订阅与恢复通知。重连耗尽与取消路径由受控时钟单测覆盖。
- 超时请求宿主侧重放闭环示例 `live_requeue`：旧通道上在途探测失败按 Requeue 策略连同原始 body 与归属标签入有序队列；断线后 `channel.reset()`/`session.reset()` 清理旧状态，重新 connect 并重建 SecureChannel/Session；`take_requeue` 取出条目后分配新 RequestHandle 与新请求头、用旧 body 重编码、重新武装 deadline，`entry_tag` 校验新句柄绑定的标签，响应归属命中后取回原本超时的读取结果；`run_requeue_harness.py` 在受控 asyncua 服务器掉线再拉起后断言新句柄与旧句柄不同、标签命中、deadline 重新计时、回放值与基线一致。注册表新增 `new_requeue` 工厂，避免跨包直接构造策略枚举。
- 文档明确：通道在途（outstanding）标志的触发条件、重连路径 `channel.reset()` 覆盖范围、非重连复用通道未覆盖路径与用户可见影响；失败/超时后标志未清理、下一个请求撞上时报 `clientcore: one service request is already outstanding`。
- 文档明确：越界 UInt32、非法 ByteString/字符串长度在编码器侧直接 abort，属调用方违约前置条件，非已处理错误路径，不做静默截断。

### 修复

- C 桩 `1_000_000L` 使用了 C 不支持的数字分隔符，MSVC 接受而 GCC 报 `invalid suffix`，导致 Ubuntu Build native 失败；改为 `1000000L`。CI ubuntu job 在 moon build 前新增 `gcc -fsyntax-only -Wall` 检查，提前暴露 C 方言差异。
- 会话令牌解码容错：OpenSecureChannel 响应 nonce、ActivateSession 响应计数为 null ByteString 时按空数组/0 处理，对齐既有 null 先例，避免 node-opcua 这类令牌编码触发解码 abort。

### 测试

- 四后端测试更新为 Native 127/127，JS/Wasm/Wasm-GC 各 126/126；新增 Guid/ByteString/null ByteString NodeId 解码断言用例，既有 mask 5 负向用例同步改为截断 ByteString 命名空间报错。
- asyncua 1.1.8 回归：`run_reconnect_harness.py` 掉线重连 PASS；`run_liveness_harness.py` 空闲超时→重连重建订阅→恢复通知 PASS；`run_requeue_harness.py` 超时入队→重连重建→新句柄重放→标签归属命中→回放值 23.5 PASS；`run_subscription_lifecycle_harness.py` 生命周期 PASS；`run_read_write_badcode_harness.py` 三类坏码 PASS；`live_read` 浏览/读取/回写/关闭回归 PASS。
- node-opcua 2.191.0 交叉验证本机实跑 PASS（Browse/Read/Write/回读/CloseSession）。open62541 本机无 docker、cmake 与 MSVC `cl`，pip 无 open62541 包，本轮未执行，留待第三套实现交叉验证。

## [0.2.0] - 2026-12-07

### 新增

- BrowseNextResponse（TypeId 536）解码，带结果数、引用数和 continuation point 字节上限；解码器覆盖截断、错误类型 ID、非法数组长度与资源上限。
- 传输无关的分页 Browse 编排器 `BrowsePaginator`：保留原结果索引关联游标，支持正常续传与显式释放，限制最大页数与累计引用数，无效/过期游标安全失败且不丢弃已收集引用；释放响应服务级与逐结果状态码非零即判失败。
- WriteRequest（TypeId 673）/WriteResponse（TypeId 676）编解码，`WriteRequest::pair_response` 校验结果数量并配对逐节点 StatusCode。
- 受控 asyncua 服务器内置分页浏览场景；`live_read` 真实链路走通 Browse→BrowseNext→Read→Write→Read back→CloseSession。
- Native 套接字 10 秒收发超时，超时错误单独映射；分帧器区分对端中途关闭与正常关闭，拒绝低于最小帧长和未知消息类型的头部。

### 既有基础

- 新增带严格 continuation point 校验的 BrowseNextRequest（TypeId 533）编码，支持继续浏览或显式释放服务端游标。
- BrowseResponse 新增带原结果索引的 continuation point 提取，为 BrowseNext 请求关联打下边界清晰的基础。
- 新增 BrowseResponse、ReferenceDescription、ExpandedNodeId、QualifiedName 与 LocalizedText 解码。
- 增加 Windows/Linux Native TCP 传输、UA-TCP 完整帧读写与真实服务器握手示例。
- 完成 CreateSessionResponse 解码、会话状态机接入和通用 MSG 请求关联。
- 增加 asyncua 受控服务器与 `live_read`，真实完成 SecureChannel、匿名 Session 激活并读取 `ns=2;s=Demo.Temperature = 23.5`。
- 修复 FourByte NodeId 消费位置、Nullable String/ByteString 及带时间戳 DataValue 的兼容问题。

### 测试

- 四后端测试更新为 Native 87/87，其余 JS/Wasm/Wasm-GC 各 86/86；Ubuntu、Windows CI 覆盖格式、零警告检查、构建与测试，Ubuntu 受控服务器跑真实浏览、读取、回写与关闭。

`0.2.0` 已于 2026-12-07 发布到 Mooncakes，此前版本（`0.1.0`）不含本轮能力。

## [0.1.0] - 2026-12-05

- 实现 UA-TCP `HEL`、`ACK`、`ERR`、公共消息头、增量分帧与有界分块重组。
- 实现 `SecurityPolicy None` 下的 OpenSecureChannel 请求/响应、序列号、RequestId、通道令牌与续期模型。
- 实现匿名 CreateSession 请求、ActivateSession 请求/响应、CloseSession 请求/响应，以及 Browse/Read 请求和 ReadResponse/DataValue 解码。
- 实现不依赖 socket 的通道握手状态机与 `Create -> Activate -> Active -> Close` Session 生命周期编排。
- 复用 `oilleelssq-wq/moonua@0.3.0` 的基础二进制数据模型；依赖边界和 TwoByte NodeId 兼容处理记录于 `PROVENANCE.md`。
- Native、JavaScript、Wasm、Wasm-GC 四后端均为 54/54；Ubuntu、Windows CI 覆盖格式、零警告检查、构建、测试和确定性握手示例。
- 首次发布至 Mooncakes：`Duckweed/moon-opcua-client@0.1.0`。

