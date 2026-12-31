# 发布与验证

标准基线、符合性终点、能力矩阵与永久非目标见 [CONFORMANCE.md](CONFORMANCE.md)；本文件只记录复现命令与交付边界。

## 安装

```sh
moon add Duckweed/moon-opcua-client@0.12.0
```

Mooncakes 命名空间为 `Duckweed`；GitHub 仓库位于 `Duckweed-yhb/moon-opcua-client`。

## 从源码复现

```sh
moon fmt --check
moon check --target native --deny-warn
moon check --target js --deny-warn
moon check --target wasm --deny-warn
moon check --target wasm-gc --deny-warn
moon test --target native
moon test --target js
moon test --target wasm
moon test --target wasm-gc
moon run examples/handshake --target native
python scripts/run_test_server.py
# 另一终端：
moon run examples/live_read --target native
moon run examples/live_subscription --target native
# 掉线重连编排（自动起停受控服务器）：
python scripts/run_reconnect_harness.py
# KeepAlive 空闲超时→重连重建订阅编排（自动起停受控服务器）：
python scripts/run_liveness_harness.py
# 纯静默 Publish 的 Publish deadline、KeepAlive 耗尽与取消编排（自动起停受控服务器）：
python scripts/run_silent_publish_harness.py
# DataChangeFilter 绝对/百分比死区抑制恢复编排（自动起停受控服务器）：
python scripts/run_deadband_harness.py
# 通知队列溢出与重排队列溢出转 FailBack 编排（自动起停受控服务器）：
python scripts/run_queue_overflow_harness.py
# 超时请求入队→重连后重放归属编排（自动起停受控服务器）：
python scripts/run_requeue_harness.py
# 订阅创建/监控项/DataChange/删除生命周期编排（自动起停受控服务器）：
python scripts/run_subscription_lifecycle_harness.py
# 真实链路三类坏 StatusCode 编排（自动起停受控服务器）：
python scripts/run_read_write_badcode_harness.py
# TranslateBrowsePathsToNodeIds 相对路径解析编排（自动起停受控服务器）：
python scripts/run_translate_harness.py
# socket 边界编排（本地桩服务端，自动起停）：
python scripts/run_socket_edge_harness.py
# 第二实现 node-opcua 交叉验证（另起终端）：
cd scripts/node-opcua && npm install node-opcua@2.191.0 --no-audit --no-fund && node run_node_opcua_server.mjs
# MoonBit 客户端跨实现闭环：
moon run examples/live_crosscheck --target native 127.0.0.1 4841
# 第三实现 open62541 v1.3.19（另起终端，或直接跑 scripts/open62541/build_and_run.sh）：
bash scripts/open62541/build_and_run.sh
# MoonBit 客户端在 open62541 上跑通 Browse/Read/Write/回读/批量 Read/订阅闭环：
moon run examples/live_crosscheck --target native 127.0.0.1 4842
```

Native 当前为 273/273，其余三个后端各为 269/269（2026-12-31 本机四后端复跑，失败 0）。`live_read` 已使用 asyncua 1.1.8
受控服务器验证真实 TCP、SecureChannel、Session、分页 Browse/BrowseNext、
节点读取、回写与再次读取校验、主动关闭；`live_subscription` 验证订阅创建、
监控项、Publish DataChange 通知解码与删除订阅闭环；`run_reconnect_harness.py`
验证服务器被杀掉再拉起后的退避重连与会话重建；`run_liveness_harness.py`
验证 KeepAlive 空闲超时后按退避重连、重建通道/会话/订阅/监控项并收到恢复后的
DataChange；`run_silent_publish_harness.py` 用受控 asyncua 1.1.8 的
`OPCUA_SILENT_PUBLISH=1` 夹具让服务器消耗 Publish 不应答并保持 TCP 打开，
在真实时钟上验证 Publish deadline、KeepAlive 空闲窗口、退避重试、重试预算耗尽与取消终态
（`docs/evidence/2026-12-15-silent-publish-liveness/`）；`run_deadband_harness.py`
用受控 asyncua 1.1.8 的 `OPCUA_DEADBAND_TRACE=1` 与 `OPCUA_PERCENT_DEADBAND=1`（真实栈；
绝对死区加判定日志，百分比死区由夹具按 OPC 10000-8 §7.2 实现判定；不是 UA-TCP 桩）
验证 DataChangeFilter 绝对死区 2.0（`docs/evidence/2026-12-16-deadband-filter/`）与
百分比死区 10.0（`docs/evidence/2026-12-17-datachange-deadband/`）的抑制与恢复；`run_queue_overflow_harness.py` 在受控 asyncua 1.1.8 真实栈（不是 UA-TCP 桩；Phase 1/2 不启用夹具，Phase 3 启用 `OPCUA_QUEUE_OVERFLOW=1` 受控夹具）上验证通知队列溢出（queueSize=1 在 800 ms 发布间隔内连写 4 次只收到最新值 30.4、Status Good 且 Overflow 位 0、序号 delta=+1、tracker Accepted）与有界重排队列溢出转 FailBack（Requeue 容量 1 下两次 150 ms socket 超时，第二次溢出移出 outstanding、failed_back=1、返回 `clientcore: requeue queue full`，已入队条目归属与顺序不变，迟到 keep-alive 消费后通道可用；`docs/evidence/2026-12-18-queue-overflow/`），0.10.12 Phase 3 进一步验证 queueSize=2 的 InfoBits bit 7 置位、丢弃计数 3/2、150 ms 真实读超时进入 FailBack、服务端消费一次后再写 41.5 两监控项恢复（`overflow_bit=0`；queueSize=1 下 Overflow 位置位按 §7.38 不可构造、未写成已覆盖；`docs/evidence/2026-12-19-queue-overflow/`），0.10.13 Phase 4 在同一次 4 写连发下对比 `discardOldest=true`（保留 50.3/50.4 且带 bit 7）与 `discardOldest=false`（保留 50.1、队尾替换为带 bit 7 的 50.4），再写 51.5 三监控项恢复（`docs/evidence/2026-12-19-discard-oldest/`；stock asyncua 忽略 DiscardOldest，由同一受控夹具按 §5.13.1.5 实现）；`run_recover_67_harness.py` 在受控 asyncua 1.1.8 真实栈上启用 `OPCUA_RECOVERY_FIXTURE=1`（断链保留会话与订阅、新连接 ActivateSession 重绑、TransferSubscriptions 迁移真实订阅；不是 UA-TCP 桩）走 OPC 10000-4 §6.7 两段恢复：新连接 ActivateSession 重绑 → Republish 循环取回 79.5 → Publish 续传 80.5；会话过期 ActivateSession 返回 `ServiceFault Bad_SessionIdInvalid`（0x80250000）→ 新建会话 → TransferSubscriptions（`available=[1,3,4]`，未知 id 0x80280000）→ Republish 取回 81.5 → Publish 续传 82.5 → 删除订阅、关闭会话（`docs/evidence/2026-12-30-recover-67/`）；0.11.1 Phase 4 在同一受控夹具上追加 `OPCUA_RECOVERY_SEND_INITIAL_VALUES=1` 与 `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0`，验证同会话自迁 `Bad_NothingToDo`（0x800f0000）、不可迁移订阅 `Bad_SubscriptionIdInvalid`（0x80280000）后回退 CreateSubscription → CreateMonitoredItems → Publish 收到 83.5、`sendInitialValues=true` 无排队值重复 84.5（seq 3）/有排队值发 85.5（seq 4），服务端日志记录拒绝/回退创建/PublishResult/sendInitialValues（`docs/evidence/2026-12-31-recover-67-branches/`）；0.12.0 `run_translate_harness.py` 在受控 asyncua 1.1.8 真实栈（`PagedViewService` 委托 stock `ViewService.translate_browsepaths_to_nodeids`，不是 UA-TCP 桩）上跑 `examples/live_translate_browse_paths`：一条 TypeId 554 请求三条 BrowsePath，`Objects --Organizes--> Demo --HasComponent--> Temperature` 解析为 `ns=2;s=Demo.Temperature`（remaining=4294967295），`NoSuchNode` 回 `Bad_NoMatch` 0x806f0000，未知起始节点回 `Bad_NodeIdInvalid` 0x80330000，服务端日志三条解析（`docs/evidence/2026-12-31-translate-browse-paths/`）；
`run_requeue_harness.py`
验证在途探测在断开链路上失败并入重排队列，
重连重建后分配新句柄与请求头、用原始 body 重编码、重新武装 deadline，响应按
归属标签命中并取回原本超时的读取结果；`run_read_write_badcode_harness.py`
验证三类真实坏码（BadNodeIdUnknown 0x80340000、BadUserAccessDenied 0x801F0000、
BadSubscriptionIdInvalid 0x80280000）且坏码保留、拒绝后会话可复用；
`run_socket_edge_harness.py` 用本地桩复现握手期对端关闭、半帧截断与非路由地址连接超时。

桩服务端只演示传输层关闭/截断与连接 deadline 路径；真实服务器会先协商安全
策略并回复 OPN，TLS/安全策略失败模式不在该 harness 覆盖范围。

第二独立实现交叉验证：node-opcua 2.191.0 本机已安装并执行，`live_crosscheck` 对该栈
跑通 Browse/Read/Write/回读/CloseSession。asyncua 1.1.8 受控服务器链路在本机可复现。

第三独立实现交叉验证：open62541 `v1.3.19`（MPL-2.0）已在公开 CI 实跑通过。GitHub Actions
作业 `open62541 third-implementation cross-check` 在 ubuntu runner 上按
`scripts/open62541/build_and_run.sh` 从源码 amalgamation 构建，启动本仓自写的最小 oracle
`scripts/open62541/demo_server.c`（端点 4842，节点集与 node-opcua oracle 对齐），
`live_crosscheck` 跑通同一组断言。首次全绿 run `48308550400`，合并回 main 后
run `48309399844` 五作业全 success，日志上传为 artifact `open62541-crosscheck-log`。
开发机此前无 cmake/MSVC `cl`，未跑本脚本路径；2026-12-17 起本机用 VS 2022 BuildTools 的 `cl.exe` 与便携 CMake 3.31.6 在 ASCII 工作目录从同 tag 源码构建 amalgamation 并启动同一个 `demo_server.c`（证据 `docs/evidence/2026-12-17-browse-next-stale-cp/`）；2026-12-18 起同一 oracle 新增 `Demo.Pressure`/`Demo.Humidity` 只读节点，`examples/live_crosscheck` 在该真实服务器上跑通 CreateSubscription → CreateMonitoredItems → 写值触发 DataChange → DeleteMonitoredItems → DeleteSubscriptions 订阅闭环与同一 `ReadRequest` 批量读取 3 个 NodeId（证据 `docs/evidence/2026-12-18-open62541-subscription/`）；`docker/` 那条路径用 open62541 自带示例
服务器、节点集与断言不匹配，仍属未执行的备用材料。
详见 CONFORMANCE.md 附录「第二实现状态」与 `scripts/open62541/README.md`。

仓库当前版本为 `0.12.0`（即最新发布版），已于 2026-12-31 发布到 Mooncakes。`0.12.0` 把封闭服务集合从 15 项扩为 16 项，新增 OPC 10000-4 §5.8.4 `TranslateBrowsePathsToNodeIds`（TypeId 554/557）：`services/translate_browse_paths.mbt` 新增请求/响应结构与 TypeId 554 请求编码/解码、TypeId 557 响应解码（逐结果 StatusCode/Targets 与诊断数组保留）及响应夹具编码器；请求构造器按 §5.8.4/§7.30 校验至少 1 条 browse path、relativePath elements 非空、targetName 非 null、命名空间 UInt16 与 100000 上限，null `referenceTypeId` 合法；新增 6 项白盒，四后端测试数 native 273、js/wasm/wasm-gc 各 269；`scripts/run_test_server.py` 的 `PagedViewService` 补委托 stock `ViewService.translate_browsepaths_to_nodeids`（`OPCUA_TRANSLATE_TRACE=1` 仅日志），不是 UA-TCP 桩；`examples/live_translate_browse_paths` + `scripts/run_translate_harness.py` 在受控 asyncua 1.1.8 上解析成功路径并复现 `Bad_NoMatch` 0x806f0000 / `Bad_NodeIdInvalid` 0x80330000，证据 `docs/evidence/2026-12-31-translate-browse-paths/`，CI step `TranslateBrowsePathsToNodeIds against asyncua`；边界：仅 asyncua 一栈，`Bad_NodeIdUnknown`/`Bad_BrowseNameInvalid` 与远端目标仅白盒夹具，未验证 node-opcua/open62541。`0.11.3` 仅做文档修正（修正 `docs/ACCEPTANCE.md` 残留的 `0.11.1` 字样与 `CHANGELOG.md` 空行，同步版本锚点；不改库源码、公开 API、示例、脚本、夹具、测试、证据或任何断言）。`0.11.2` 仅做文档口径修正（不改库源码、公开 API、示例、脚本、夹具、测试、证据或任何断言）：删除 CONFORMANCE §4.5 TransferSubscriptions 行边界列残留的 0.11.0 旧句（`sendInitialValues=true` 只记录不重发当前值、同会话自迁 `Bad_NothingToDo` 未断言），与 0.11.1 Phase 4 已构造并断言的口径统一；修正 §4.5/§4.6 两行表格多出的列与 DataChangeFilter 行未转义的 `|Δ|`；同步版本常量与 `docs/ACCEPTANCE.md` 的申报书引用说明。`0.11.1` 在 0.11.0 的 §6.7 恢复链路上补齐 §5.14.7 / §6.7 回退与边界分支（不改协议实现与既有 Phase 1–3 断言）：受控夹具 `OPCUA_RECOVERY_FIXTURE=1` 新增 `OPCUA_RECOVERY_SEND_INITIAL_VALUES=1`（成功迁移且 `sendInitialValues=true` 时按 §5.14.7 Table 94，无排队值重复末值、有排队值保留队列发下一值）与 `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0`（另一会话持有、`PublishingInterval=777.0` 的订阅跨会话迁移返回 `Bad_SubscriptionIdInvalid` 0x80280000），并记录拒绝/回退创建/`PublishResult`/`sendInitialValues` 日志；`examples/live_recover_67` Phase 4 断言同会话自迁 `Bad_NothingToDo`（0x800F0000）、不可迁移回退 CreateSubscription → CreateMonitoredItems → 写 83.5 → Publish 收到 83.5、`sendInitialValues=true` 无排队值重复 84.5（seq 3）/有排队值发 85.5（seq 4）；CI step 断言 16→27 条；库源码、公开 API 与白盒测试数不变（native 267、其余 263）；证据 `docs/evidence/2026-12-31-recover-67-branches/`。边界：stock asyncua 无 TransferSubscriptions，状态码/重发由受控夹具补齐；不可迁移订阅以 `PublishingInterval=777.0` 约定标记；`sendInitialValues=false` 未单独构造；仅 asyncua 一栈。`0.11.0` 响应 12 月黑客松报名初审第五次驳回：把 `Republish` 与 `TransferSubscriptions` 写入 CONFORMANCE §3 终态封闭服务集合，补齐 OPC 10000-4 §6.7 Re-establishing connections——`services/subscription.mbt` 新增 TransferSubscriptions（TypeId 841/844，含 `TransferResult` 与响应夹具编码器）、`clientcore/session.mbt` 新增 `ClientSession::begin_reactivation`（原令牌重激活）、`scripts/run_test_server.py` 新增 `OPCUA_RECOVERY_FIXTURE=1`、新增 `examples/live_recover_67` + `scripts/run_recover_67_harness.py` 与 CI step，3 项白盒，四后端测试数 native 267、其余 263，证据 `docs/evidence/2026-12-30-recover-67/`；边界：`sendInitialValues=true` 只记录不重发、`Bad_NothingToDo` 与“迁移失败后新建订阅”分支未在示例构造、仅 asyncua 一栈。`0.10.13` 收口五项维护：入站序号被拒计数 API（`SequenceState::rejected_inbound_count` / `ClientHandshake::rejected_inbound_count`，UA-TCP 桩真实帧计数 2）；受控夹具 `OPCUA_REPUBLISH_ERRORS=1`（真实 asyncua 1.1.8 栈，不是 UA-TCP 桩）在真实 TypeId 835 响应上区分 `Bad_MessageNotAvailable`（0x807B0000）与 `Bad_SubscriptionIdInvalid`（0x80280000），`examples/live_republish` 断言两者不混淆，CONFORMANCE §4.5 Republish 行升 Supported；`examples/live_queue_overflow` Phase 4 对比 `discardOldest=true`（保留 50.3/50.4）与 `discardOldest=false`（保留 50.1、队尾替换为带 bit 7 的 50.4），再写 51.5 三监控项恢复；分块重组边界白盒（仅 C 无 F 拒绝、reset 丢弃半消息）；新增 4 项白盒，四后端 native 264 / 其余 260；证据 `docs/evidence/2026-12-19-republish-errors/`、`docs/evidence/2026-12-19-discard-oldest/`。`0.10.12` 把通知队列溢出的 Overflow InfoBits（bit 7）、丢弃计数、FailBack 与恢复推进到真实链路：受控夹具 `OPCUA_QUEUE_OVERFLOW=1`（真实 asyncua 1.1.8 栈，不是 UA-TCP 桩）在 monitored-item 真实入队路径上计数丢弃并按 OPC 10000-4 §5.13.1.5 / §7.21 Table 140 / §7.38 Table 177 给新的 DataValue 置 bit 7（`queueSize > 1` 才置位、`queueSize = 1` 保持 0）；`examples/live_queue_overflow` Phase 3 在同一订阅下连写 4 次打满 `queueSize=1` 与 `queueSize=2` 两个队列，打印 `value=40.4 overflow_bit=0 dropped=3` 与 `value=40.3/40.4 overflow_bit=1 dropped=2`，150 ms 真实 socket 读超时进入 FailBack（`failed_back=1`、pending=0），消费迟到 PublishResponse 后再写 41.5 两监控项各恢复收到 1 条 `overflow_bit=0` 的通知；新增 1 项白盒测试（PublishResponse 往返保留 DataValue Overflow InfoBits bit 7），四后端测试数 native 260 / 其余 256；证据 `docs/evidence/2026-12-19-queue-overflow/`。明确未覆盖：`queueSize=1` 下 Overflow bit 置位按 §7.38 不可构造且 stock asyncua 不置位（只验证 bit 必须为 0），`discardOldest=false` 替换队尾未实测，FailBack 是 Publish 超时策略而非队列溢出的因果；CONFORMANCE §4.5 Republish 行保持 Partial（`Bad_MessageNotAvailable` 在 asyncua 1.1.8 不可构造），§4.6 FailBack 行保持 Supported。`0.10.11` 新增订阅 Republish 服务（TypeId 832/835）：`NotificationMessage`、`RepublishRequest`/`RepublishResponse` 与请求编码/响应解码，抽取 Publish 与 Republish 共用的通知消息解析，`PublishResponse` 对外暴露 `publish_time`，2 项白盒测试，四后端测试数 native 259 / 其余 255；真实链路 `examples/live_republish` + `scripts/run_republish_harness.py` 在受控 asyncua 1.1.8 上写 `Demo.Temperature=77.5` 触发 DataChange、Publish 得序号 1 后 Republish 同序号/同 PublishTime/同条数且 Good，服务端日志 `re-publishing ack 1`；同 seq 复取与未发送序号在该服务器返回空消息且状态 Good，`Bad_MessageNotAvailable` 不可构造，CONFORMANCE §4.5 记 Partial；证据 `docs/evidence/2026-12-18-republish/`。`0.10.10` 仅修复 CI 断言脚本（`grep` 固定字符串匹配），规范符合性内容与 `0.10.9` 相同；`0.10.9` 在真实 open62541 v1.3.19 服务器上跑通订阅闭环 CreateSubscription → CreateMonitoredItems → 写值触发 DataChange → DeleteMonitoredItems → DeleteSubscriptions，并以同一 `ReadRequest` 批量读取 3 个节点（oracle 新增 `Demo.Pressure`/`Demo.Humidity`）；`services/subscription.mbt` 新增 DeleteMonitoredItems（TypeId 781/784）编解码与 2 项白盒测试，四后端测试数 native 257 / 其余 253；A 中止块在固定 open62541 源码中无出站路径、保持 Partial；证据 `docs/evidence/2026-12-18-open62541-subscription/`。`0.10.8` 已于 2026-12-18 发布到 Mooncakes，在未修改的受控 asyncua 1.1.8 真实栈上补齐通知队列溢出与有界重排队列溢出转 FailBack 的真实链路（`examples/live_queue_overflow` + `scripts/run_queue_overflow_harness.py`：queueSize=1 在 800 ms 发布间隔内连写 4 次只收到最新值 30.4、Status Good 且 Overflow 位 0、通知序号 delta=+1、tracker Accepted；Requeue 容量 1 下两次 150 ms socket 超时，第二次溢出转 FailBack（failed_back=1、返回 `clientcore: requeue queue full`）且已入队条目归属/顺序不变、迟到 keep-alive 消费后通道可用；证据 `docs/evidence/2026-12-18-queue-overflow/`），CONFORMANCE §4.6 该行升为 Supported，新增 1 项白盒测试，四后端测试数 native 255、其余 251。`0.10.7` 已于 2026-12-17 发布到 Mooncakes，在受控 asyncua 1.1.8 真实栈上补齐 DataChangeFilter 百分比死区真实链路：受控夹具 `OPCUA_PERCENT_DEADBAND=1` 按 OPC 10000-8 §7.2 实现 PercentDeadband 判定并读被监控节点 EURange Property，`examples/live_deadband` 在 `ns=2;s=Analog.PercentTemperature`（EURange 0.0..100.0，deadbandValue=10.0，阈值 10.0）上断言 |Δ|≤阈值 55.0/59.0/66.0/52.0 与 |Δ|==阈值 60.0/51.0 被抑制、|Δ|>阈值 61.0/48.0/95.0 恢复投递（证据 `docs/evidence/2026-12-17-datachange-deadband/`），CONFORMANCE §4.5 该行升为 Supported，测试数不变（native 254、其余 250）。`0.10.6` 在真实 open62541 v1.3.19 服务器上复现 BrowseNext 过期/非法 ContinuationPoint 安全失败：已释放游标与篡改游标均返回逐结果 `BadContinuationPointInvalid`（`0x804A0000`），空/超上限 `continuationPoints` 数组由 `BrowseNextRequest::new` 本地精确拒绝，会话游标池占满（`UA_MAXCONTINUATIONPOINTS = 5`）返回逐结果 `BadNoContinuationPoints`（`0x804B0000`），已收集的 21 条引用不丢且同一会话通道可继续 Browse（证据 `docs/evidence/2026-12-17-browse-next-stale-cp/`）；请求侧新增 100000 项数组与 65535 字节单游标上限与 1 项白盒测试，四后端测试数 native 253→254、其余 249→250；超时过期在 open62541 上不可构造（ContinuationPoint 无 TTL），仍由单测覆盖，CONFORMANCE §4.5 BrowseNext 行保留 Partial；同时吸收 `0.10.5` 之后两笔未发版文档提交（DiagnosticInfo §5.2.2.12 引用与 Variant 携带 DiagnosticInfo 的容错说明）。`0.10.4` 与 `0.10.5` 均为纯文档修订（日期与文档间口径统一，无代码变更），代码与 `0.10.3` 相同。`0.10.3` 把 Variant 递归嵌套上限从 8 层提高到 Part 6 §5.1.9 要求的 100 层（`MAX_VARIANT_NESTING = 100`，第 101 层显式拒绝），新增三条构造字节白盒测试（四后端测试数 native 253、其余 249）；该上限由本地单测验证，真实链路证据仍为两层嵌套。`0.10.2` 修正 0.10.0 的 BrowseNext 实测回归（CP 复用被判成协议错误、引用数写死为 20）：open62541 最小 oracle 的 `Paging` 对象有 21 个引用（20 个子节点 + 1 个 `HasTypeDefinition`），`examples/live_browse_next` 以 maxReferencesPerNode=5 走完 5 页并比对分页集合与单页全量；BrowsePaginator 保留 CP 超 65535 字节、空 CP 仍返回结果、无待续 CP 的安全失败精确错误，连续页返回同一 CP 字节视为合法；9 项白盒测试，四后端测试数 native 251、其余三后端 247。`0.9.0` 已于 2026-12-16 发布到 Mooncakes。`0.9.0` 在 `CreateMonitoredItems` 范围内新增 DataChangeFilter（MonitoringFilter 编码 id 724，绝对/百分比死区）：`DataChangeTrigger`、`DeadbandType`、`DataChangeFilter::new` 参数校验、`encode_data_change_filter` / `decode_data_change_filter` 与 `encode_create_monitored_items_request_with_data_change_filters`（旧编码入口与 `MonitoredItem` 签名不变）；16 项白盒测试（含非法参数/编码精确错误），四后端测试数 native 226→242、其余三后端 222→238；`examples/live_deadband` + `scripts/run_deadband_harness.py` 在受控 asyncua 1.1.8 夹具上验证绝对死区 2.0 的抑制与恢复（`docs/evidence/2026-12-16-deadband-filter/`）；百分比死区因 asyncua 1.1.8 未实现而仅由编解码/白盒覆盖，CONFORMANCE §4.5 记 Partial。`0.8.0` 已于 2026-12-15 发布到 Mooncakes。`0.8.0` 补齐 §4.6 `Publish deadline 与 KeepAlive 空闲窗口` / `KeepAlive 超时联动重连规划` 的纯静默与耗尽/取消链路：新增 `examples/live_silent_publish` 与 `scripts/run_silent_publish_harness.py`，受控 asyncua 1.1.8 以 `OPCUA_SILENT_PUBLISH=1` 收到 Publish 后不应答并保持 TCP 打开，客户端在真实时钟上验证 Publish deadline、退避、耗尽与取消终态（`docs/evidence/2026-12-15-silent-publish-liveness/`）；新增 20 项白盒测试（含 Publish 编解码与非法输入精确错误断言），四后端测试数 native 206→226、其余三后端 202→222；新增 `docs/ACCEPTANCE.md`、`.mbti` 入仓说明与数字对账；库源码与公开 API 与 `0.7.4` 相同。`0.7.9` 已于 2026-12-15 发布到 Mooncakes。`0.7.9` 只加单元测试与文档：把 0.7.8 由 UA-TCP 桩与常驻接收循环验证过的行为补进 `moon test`（`securechannel/sequence_test.mbt`、`clientcore/notification_tracker_test.mbt`、`clientcore/notification_queue_test.mbt`、`uatcp/chunk_assembler_test.mbt`），四后端测试数 native 191→206、其余三后端 187→202；库源码与公开 API 与 `0.7.4` 相同。`0.7.8` 补齐 §8 第 4 项余下四项证据：可编程 UA-TCP 桩（`scripts/ua_tcp_stub.py`）与 `examples/live_stub_guard` 在真实帧上验证入站 SequenceNumber 乱序/重放、通知序号陈旧/跳跃、`C` 后接 `A` 中止块与 `Bad_SequenceNumberInvalid`（0x80880000）丢弃分支；`examples/live_subscription` 的通知队列改由 `resident_receive_loop` 常驻接收循环整批喂入并验证单批超限整批拒绝（证据目录 `docs/evidence/2026-12-15-*`）；库源码与公开 API 与 `0.7.4` 相同。`0.7.7` 把 BuiltInType 的最后
两族补上真实链路：`Null`（0）由 asyncua 1.1.8 受控服务器发出、读回 `null`（`examples/live_read_builtin_types`
现为 25 行，CI 逐行断言），`XmlElement`（16）由 node-opcua 2.191.0 oracle 发出、读回 `<Demo><v>7</v></Demo>`
（新增 `examples/live_read_xml_element`，证据 `docs/evidence/2026-12-15-null-xmlelement/`）；库源码与公开 API
与 `0.7.4` 相同。`0.7.6` 是文档校准版
（README/README_EN 的实测数字与复用边界：测试数 191/187、`uabinary` 编解码层 1699 行约占 17.5%、包结构中
NodeId 与 23–25 的本地实现说明；库源码与公开 API 与 `0.7.4` 相同。`0.7.5` 修掉 `CONTRIBUTION.md` 里把递归嵌套
Variant 记成永久非目标的旧口径）。`0.7.4` 在 `0.7.3` 的能力上补齐
BuiltInType 23/24/25（DataValue、Variant、DiagnosticInfo 作为 Variant 的值）、`element_type=24` 的异构
`Variant[]` 与递归嵌套 Variant（发布时上限 8 层，`0.10.3` 起提高到 100 层），`examples/live_read_builtin_types` 在同一受控服务器上多读
`Demo.BuiltinVariantArray` 与 `Demo.BuiltinVariantNested` 两节点并逐条比对（证据
`docs/evidence/2026-12-15-variant-array-nesting/live-builtin-types.log`）。`0.7.3` 在 `0.7.0` 的能力上新增
BuiltInType 标量 21 族的逐族读取与值比对（`examples/live_read_builtin_types`，CI 逐行断言）与发布结果确认区间实测（`examples/live_publish_results`），并修掉 live 读取
撞上分页上限 8 的夹具问题（节点挪到独立对象 `DemoBuiltin`，NodeId 未改）。上面的安装命令对应该版本，
可用 `moon view` 指定 `0.10.10` 核对索引与公开 API。`0.7.0` 相对 `0.6.1` 新增事件监控
（EventFilter 编码与真实事件通知链路）、四类非数值标量真实链路探针与 StatusChangeNotification 真实链路；
`0.6.1` 及更早的包不含这三项。

## 当前交付边界

- 已交付：Native TCP、CreateSessionResponse、匿名会话激活、分页 Browse/BrowseNext、
  Read、Write 最小闭环，以及协议和状态机核心；传输超时与中途关闭区分、释放游标
  响应校验；连接阶段超时、退避重连与会话重建；Subscription 创建/监控项/
  DeleteMonitoredItems/DataChange 通知/删除订阅闭环；CreateMonitoredItems 的 DataChangeFilter（MonitoringFilter id 724）绝对/百分比死区编解码与真实链路（百分比由受控 asyncua 夹具按 OPC 10000-8 §7.2 判定）；通知序列号去重/陈旧/跳跃判定、Publish deadline
  与 KeepAlive 空闲追踪；KeepAlive 超时联动重连规划（超时记失败、退避重试、
  预算耗尽/取消终态、恢复重置；纯静默与耗尽/取消已在受控 asyncua 夹具的真实时钟上复现，
  `docs/evidence/2026-12-15-silent-publish-liveness/`）；通知队列按监控项分桶与溢出策略；Publish 超时
  处置策略（Requeue 按序保留待重发条目并带归属标签，重连后由宿主回放；
  FailBack 返回明确失败；有界重排队列超上限时超额周期移出 outstanding、计为 FailBack 并报容量错误，已入队条目归属与顺序不变）；宿主侧重放
  闭环已接到真实重连路径：取出条目后分配新 RequestHandle、重建请求头、用旧
  body 重编码、重新武装 deadline，响应经 `entry_tag` 按新句柄归属命中；socket 握手
  关闭、半帧截断与连接超时边界用例，另有不依赖桩的 socket 级单测在真实 loopback 上覆盖
  接收超时、对端关闭与半帧截断。
- 数据访问类型（终态范围）：OPC UA BuiltInType 0–25 全部 26 个标量族，逐族都有真实链路证据（含 DataValue、Variant、
  DiagnosticInfo 作为 Variant 的值）；同质一维数组，含显式类型空数组；`element_type=24` 的异构 `Variant[]` 与递归嵌套
  Variant（深度上限 100 层，满足 Part 6 §5.1.9 的 100 层下限，第 101 层显式拒绝；该上限由本地构造字节的白盒测试验证，真实链路只覆盖两层嵌套）；
  行主序扁平值加维度的多维矩阵（维度乘积必须等于值个数，非法维度显式拒绝）；DataValue 对外
  暴露值、StatusCode、源/服务时间戳与皮秒；DiagnosticInfo 七字段全量解码，DiagnosticInfo 自身嵌套上限 8 层（独立限额；Part 6 v105 §5.2.2.12 要求至少 4 层、预期不超过 10 层，8 层在此范围内）。
  `Null` 走 asyncua、`XmlElement` 走 node-opcua，两族真实链路见 `docs/evidence/2026-12-15-null-xmlelement/`；0–25 不再有缺口。
- Read 响应元数据与通知确认：Read 响应携带诊断信息数组且结果携带两组时间戳，真实链路上写
  带源时间戳的值再回读逐 tick 相等（`docs/evidence/2026-12-11-read-metadata-ack/`）；Publish
  按接收序号携带 Acknowledgement，服务器日志独立记录该确认（同一证据目录）。
- 通道在途标志：重连重建路径在重新 connect 后、重建通道前调用 `channel.reset()`
  清掉卡住的 outstanding 标志；非重连场景失败后直接复用同一通道实例、不重置就
  再发请求，本库不会自动清标志，调用方需先 reset 重建或新建通道实例。触发条件、
  覆盖范围与可见影响见 README「通道 outstanding 标志观察」一节。
- 后续里程碑（历史清单见 CONFORMANCE.md 第 8 节；当前未结的范围内证据项见该文第 4 节 Partial 行与申报书）：
  第 8 节列出的历史条目已全部完成；当前未结的一项为 `A` 中止块真实对端触发（0.11.0 新增 §6.7 断线恢复与 TransferSubscriptions 行均为 Supported，边界见 CONFORMANCE §4.5/§4.6；Republish 的 `Bad_MessageNotAvailable` 与 `Bad_SubscriptionIdInvalid` 已由受控夹具 `OPCUA_REPUBLISH_ERRORS=1` 在真实 asyncua 栈上构造并区分，§4.5 该行升 Supported，见 `docs/evidence/2026-12-19-republish-errors/`）（BrowseNext 过期/非法游标已于 2026-12-17 在真实 open62541 上复现，仅余 open62541 无 TTL、不可构造的「超时过期」仍由单测覆盖；DataChangeFilter 百分比死区已于 2026-12-17 在受控 asyncua 1.1.8 真实栈上补齐真实链路，见 CONFORMANCE §4.5；通知队列溢出与有界重排队列溢出转 FailBack 已于 2026-12-18 在受控 asyncua 1.1.8 真实栈上补齐真实链路，见 CONFORMANCE §4.6 与 `docs/evidence/2026-12-18-queue-overflow/`；0.10.12 又在同一真实栈上补齐队列溢出 InfoBits（queueSize=2 置 bit 7、queueSize=1 保持 0）、丢弃计数与 FailBack 后恢复（`docs/evidence/2026-12-19-queue-overflow/`；queueSize=1 下 Overflow 位置位不可构造、未写成已覆盖）；0.10.13 补 `discardOldest=false` Phase 4（`docs/evidence/2026-12-19-discard-oldest/`）；open62541 订阅链路、DeleteMonitoredItems 与多节点批量 Read 已于 2026-12-18 在真实 open62541 v1.3.19 上补齐，见 CONFORMANCE §4.5 与 `docs/evidence/2026-12-18-open62541-subscription/`）；0.11.1 又在受控夹具上补齐 §6.7/§5.14.7 回退分支（同会话自迁 `Bad_NothingToDo` 0x800f0000、不可迁移订阅 `Bad_SubscriptionIdInvalid` 后 CreateSubscription → CreateMonitoredItems → Publish 新值、`sendInitialValues=true` 重复/保留队列两分支，`docs/evidence/2026-12-31-recover-67-branches/`）。Renew、六个服务的
  响应诊断数组、分桶队列与 FailBack 已于 0.6.0 补齐真实链路，Event 与 StatusChange 通知已于 0.7.0
  补齐真实链路，确认回执的确认区间已于 2026-12-14 在 node-opcua 2.191.0 上补齐，入站序号乱序/重放、
  通知序号陈旧/跳跃、`A` 中止块与 `Bad_SequenceNumberInvalid` 丢弃分支已于 2026-12-15 由可编程 UA-TCP 桩补齐，
  分桶队列已改由常驻接收循环喂入并覆盖单批超限整批拒绝（`docs/evidence/2026-12-15-*`）；
  `0.8.0` 再由受控 asyncua 夹具补齐纯静默 Publish 与 KeepAlive 耗尽/取消链路
  （`docs/evidence/2026-12-15-silent-publish-liveness/`）。
- 永久非目标（Out of scope，见第 9 节，本项目永久不做、不列为后续里程碑）：**加密/签名通道、
  证书链校验、用户名口令与 X.509 身份令牌**；端点发现 GetEndpoints/FindServers；
  HistoryRead、MethodCall 等未列入终点的服务；
  PubSub、Companion Spec、CTT 认证；服务器侧实现；非 native 后端的 socket I/O。
- 已知证据缺口：监控项分桶当前为线性查找，未做索引优化；DataChangeFilter 的 Absolute 死区已有受控 asyncua 真实链路（`docs/evidence/2026-12-16-deadband-filter/`），Percent 死区也已于 2026-12-17 在受控 asyncua 1.1.8 夹具（`OPCUA_PERCENT_DEADBAND=1`，按 OPC 10000-8 §7.2 实现判定）上补齐真实链路（`docs/evidence/2026-12-17-datachange-deadband/`）；open62541 订阅闭环与多节点批量 Read 已于 2026-12-18 补齐（`docs/evidence/2026-12-18-open62541-subscription/`）；队列溢出 InfoBits、丢弃计数与 FailBack 后恢复已于 2026-12-19 在受控 asyncua 1.1.8 真实栈上补齐（`docs/evidence/2026-12-19-queue-overflow/`；queueSize=1 下 Overflow 位置位不可构造）；`discardOldest=false` 丢弃策略与 Republish 两个错误码也已于 2026-12-19 在同一真实栈上补齐（`docs/evidence/2026-12-19-discard-oldest/`、`docs/evidence/2026-12-19-republish-errors/`）；§6.7 的 TransferSubscriptions 回退分支（`Bad_NothingToDo`、不可迁移 `Bad_SubscriptionIdInvalid` 后新建订阅、`sendInitialValues=true` 重复/保留队列）已于 2026-12-31 在受控 asyncua 1.1.8 真实栈上补齐（`docs/evidence/2026-12-31-recover-67-branches/`；`sendInitialValues=false` 未单独构造、不可迁移以 `PublishingInterval=777.0` 约定标记）；Event 与 StatusChange 两类通知均已补齐真实链路（`docs/evidence/2026-12-12-event-local/`、`docs/evidence/2026-12-14-statuschange-local/`，自 `0.7.0` 随版发布）；确认回执的确认区间已由 node-opcua 2.191.0 对端验证（Good 推进、`BadSequenceNumberUnknown` 不推进，`docs/evidence/2026-12-14-publish-results/`），`Bad_SequenceNumberInvalid`（`0x80880000`）丢弃分支已由 UA-TCP 桩在真实 PublishResponse 上验证（`docs/evidence/2026-12-15-ack-invalid-result/`），asyncua 1.1.8 的 Publish 响应 `results`
  仍为空；多块拆分与重组双向已实现，并在本机真实链路
  验证：请求方向 400 字节 String 拆 20 块（19 `C` + 1 `F`）回读逐字节一致，响应方向 Read 2500 字节
  String，300 缓冲拆 10 块、1024 缓冲拆 3 块，重组值逐字节一致（见 `docs/evidence/2026-12-08-chunking-local/`）；
  出站分块阈值已绑定通道协商缓冲（默认取协商缓冲，0/缺失回落默认帧 65535，显式覆盖入口保留）；重组序号回绕与发送侧规则对齐（0xFFFFFFFF→1）；`A` 中止块由 UA-TCP 桩在真实帧上验证（先 `C` 后 `A`，40 字节部分缓冲在 `Aborted` 时归零且通道仍可用，`docs/evidence/2026-12-15-abort-chunk/`），asyncua 1.1.8 与 node-opcua 2.191.0 本机探测均不主动发送，open62541 v1.3.19 源码核对亦无出站 A 路径（`docs/evidence/2026-12-18-open62541-subscription/04-abort-probe.log`）；
  `live-interop` job 已在 CI 配置中串入坏码、存活、纯静默 Publish 与多块拆分链路，
  并**已在 GitHub ubuntu runner 实跑通过**（2026-12-15 取证 run `#85 @ a9de4ac` 五个作业全 success；0.8.0 发布提交 `a2d88a7` 的 run `#86` 同样五个作业 success；
  2026-12-09 核实 run `48332788552` @ `d33f941` 的 17 个 step 全 success，八条链路逐条 success，
  更早 run `48314408182`、`48312027320` 同样通过，均为历史记录）；
  2026-12-08 本机等价复跑六条链路均 PASS，原始输出与耗时见
  `docs/evidence/2026-12-08-live-interop-local/`，保留为历史对照；open62541 第三套实现交叉验证
  **已在公开 CI 从源码构建并跑通**（run `48308550400` @ `e4fe801`），2026-12-17 起本机也用 VS 2022 BuildTools `cl.exe` + 便携 CMake 3.31.6 从同 tag 源码构建并运行（`docs/evidence/2026-12-17-browse-next-stale-cp/`），
  `docker/` 备用路径节点集不匹配、仍未执行。
- 编码器对越界 UInt32、非法 ByteString/字符串长度直接 abort，属调用方违约的
  前置条件，不是已处理的运行时错误路径，也不会静默截断。
- `SecurityPolicy None` 只用于协议开发与测试，不应被解释为生产安全部署方案。

[使用说明](README.md) · [英文说明](README_EN.md) · [符合性基线](CONFORMANCE.md) · [版本记录](CHANGELOG.md) · [来源说明](PROVENANCE.md)
