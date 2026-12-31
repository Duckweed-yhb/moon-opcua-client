# 验收与申报材料自查

本文件按《MoonBit 黑客松大赛章程》逐条核对本仓库现状。九条验收要求原文取自章程
阶段三（`赛事规则与评审/章程/MoonBit 黑客松大赛章程.txt` 第 113–121 行），
申报材料八项内容原文取自同文件第 71–78 行，均原样照录、不改写。

取证基准：`moon-opcua-client` 0.11.2。2026-12-31 用仓库根脚本
`scripts/verify_acceptance.ps1` 一次复跑所有本机实测项；当前摘要见本文件第一至三节与 scripts/verify_acceptance.ps1，完整历史首跑日志见
`docs/evidence/2026-12-16-acceptance-script/verify_acceptance.log`。凡本文出现
「本机实测」取证值处，均以
`scripts/verify_acceptance.ps1 本轮复跑输出（docs/evidence/2026-12-16-acceptance-script/verify_acceptance.log 为保留的 0.10.0 首次运行记录）`
为准。2026-12-30 第五次报名初审驳回后，已按要求更新 `2026-12/参赛材料/moon-opcua-client-项目申报书.md` 的封闭服务集合（加入 Republish、TransferSubscriptions）与 §6.7 恢复流程描述；2026-12-31 再同步到 0.11.1 口径（179 提交、`0.11.1`、run `52775141419`、Phase 4 回退分支与证据目录）。

## 一、阶段三验收九条

| 验收条款（章程原文） | 现状 | 证据 | 复跑命令（仓库根）→ exit / 实际输出首行 | 缺口 |
|---|---|---|---|---|
| 1. 项目以 MoonBit 为主要实现语言； | 满足 | 库本体位于 `uatcp/`、`securechannel/`、`uabinary/`、`services/`、`clientcore/`、`transport/`，除 Native TCP FFI 的 `transport/tcp_stub.c` 外全部为 MoonBit 源码；`moon.mod` 模块名 `Duckweed/moon-opcua-client`；`scripts/*.py`、`scripts/open62541/demo_server.c` 与 `scripts/node-opcua/*.mjs` 仅作受控测试对端与互操作编排，不随库发布 | `moon check --target native --deny-warn` → exit 0；见 scripts/verify_acceptance.ps1（复跑方式见 scripts/verify_acceptance.ps1） | — |
| 2. GitHub 仓库公开可访问，提交记录清晰； | 满足 | 仓库 <https://github.com/Duckweed-yhb/moon-opcua-client> 公开；HEAD 实测 **180** 个连续有效提交；annotated tag `v0.11.2` 指向 0.11.2 发布提交，`main` 与 tag 一致（`git diff --name-only v0.11.2..HEAD` 为空）；`git status --porcelain` 为空 | `git rev-list --count HEAD` → exit 0 / `180`；tag 解引用见脚本表 | — |
| 3. 源代码结构清晰，能够完成声明的核心功能； | 满足 | 包分层见 `README.md`「包结构」与 `README_EN.md`「Layout」；能力矩阵与限制见 `CONFORMANCE.md` §3–§7；封闭服务集合含订阅服务与恢复服务（CreateSubscription/CreateMonitoredItems/DeleteMonitoredItems/Publish/Republish/DeleteSubscriptions/TransferSubscriptions）；三套独立实现（asyncua、node-opcua、open62541）交叉验证，BrowseNext 多页与过期/非法游标在真实 open62541 oracle 上实测（`docs/evidence/2026-12-17-browse-next-stale-cp/`），DataChangeFilter 绝对与百分比死区在受控 asyncua 1.1.8 真实栈上实测（`docs/evidence/2026-12-16-deadband-filter/`、`docs/evidence/2026-12-17-datachange-deadband/`），通知队列溢出与有界重排队列溢出转 FailBack 在受控 asyncua 1.1.8 真实栈上实测（`docs/evidence/2026-12-18-queue-overflow/`），队列溢出 InfoBits（bit 7）/丢弃计数/FailBack 后恢复在受控 asyncua 1.1.8 真实栈上实测（`docs/evidence/2026-12-19-queue-overflow/`），`discardOldest=false` 丢弃策略对比在受控 asyncua 1.1.8 真实栈上实测（`docs/evidence/2026-12-19-discard-oldest/`），Republish 两个错误码区分在受控 asyncua 1.1.8 真实栈上实测（`docs/evidence/2026-12-19-republish-errors/`），open62541 订阅闭环与多节点批量 Read 在真实 open62541 v1.3.19 oracle 上实测（`docs/evidence/2026-12-18-open62541-subscription/`），OPC 10000-4 §6.7 断线恢复（ActivateSession 会话重绑、TransferSubscriptions 迁移订阅、Republish 循环取回、Publish 续传）在受控 asyncua 1.1.8 真实栈上实测（`docs/evidence/2026-12-30-recover-67/`），0.11.1 又在同一真实栈上补齐 §5.14.7/§6.7 回退与边界分支（`docs/evidence/2026-12-31-recover-67-branches/`） | 四目标 check/test 见 scripts/verify_acceptance.ps1（复跑方式见 scripts/verify_acceptance.ps1） | §6.7 恢复由受控夹具 `OPCUA_RECOVERY_FIXTURE=1` 补齐 stock asyncua 缺少的断链保留会话、ActivateSession 重绑与 TransferSubscriptions；0.11.1 Phase 4 已构造同会话自迁 `Bad_NothingToDo`（0x800f0000）、不可迁移订阅 `Bad_SubscriptionIdInvalid`（0x80280000）后回退新建订阅与 Publish 新值、以及 `sendInitialValues=true` 的重复末值/保留排队值两分支（`docs/evidence/2026-12-31-recover-67-branches/`）；剩余边界：`sendInitialValues=false` 未单独构造、不可迁移订阅以 `PublishingInterval=777.0` 夹具约定标记、仅 asyncua 一栈（见 CONFORMANCE §4.6）；open62541 的 ContinuationPoint 无超时过期机制，超时过期路径仍仅单测覆盖（见 CONFORMANCE §4.5）；open62541 v1.3.19 无出站 A 中止块路径，`A` 块仍不可构造（见 CONFORMANCE §4.2）；`queueSize=1` 下 Overflow 位置位按 §7.38 不可构造（未写成已覆盖）；Republish 的 `Bad_MessageNotAvailable`/`Bad_SubscriptionIdInvalid` 由受控夹具 `OPCUA_REPUBLISH_ERRORS=1` 在真实栈上构造（stock asyncua 返回 Good+空消息，见 CONFORMANCE §4.5） |
| 4. 提供 README，说明项目目标、安装方式、使用方法和示例，并可复现； | 满足 | `README.md` / `README_EN.md`：安装锚点 `Duckweed/moon-opcua-client@0.11.2`、目标/用法/示例/复现步骤；`DELIVERY.md` 复现清单与版本声明 | `git ls-files README.md README_EN.md DELIVERY.md` → exit 0；锚点由 `scripts/check-release.ps1` 校验 | — |
| 5. 使用持续集成工具并且覆盖检查、构建、测试流程； | 满足 | `.github/workflows/ci.yml`：`protocol matrix`（Ubuntu/Windows fmt、四目标 check/build/test、handshake）、`release metadata`、`live-interop`、`open62541 third-implementation cross-check`（`BrowseNext multi-page paging against open62541` step 与 cross-check step 的 7 条 `[crosscheck-sub]` 订阅/批量 Read 逐行 grep，日志 artifact `open62541-crosscheck-log`） | 本地 `scripts/check-release.ps1` 与四目标命令见 scripts/verify_acceptance.ps1（复跑方式见 scripts/verify_acceptance.ps1）；最新已核实 run 见报告 | — |
| 6. 提供至少一个可运行示例或最小使用样例； | 满足 | `examples/handshake`、`examples/live_read`、`examples/live_subscription`、`examples/live_liveness`、`examples/live_silent_publish`、`examples/live_deadband`、`examples/live_queue_overflow`、`examples/live_recover_67`、`examples/live_browse_next`、`examples/live_crosscheck` 等 | `moon run examples/handshake --target native` → exit 0 / `=== moon-opcua-client · UA-TCP / SecureChannel handshake ===` | — |
| 7. 提供完整测试，覆盖核心功能路径； | 满足 | 四后端测试见 scripts/verify_acceptance.ps1（复跑方式见 scripts/verify_acceptance.ps1）：Native **267/267**，JavaScript、Wasm、Wasm-GC 各 **263/263**，失败 0；新增 2 项 TransferSubscriptions 白盒（请求 TypeId 841 与参数校验、响应往返与 `Bad_SubscriptionIdInvalid` 保留）与 1 项 `ClientSession::begin_reactivation` 重激活白盒；1 项 Republish 两个错误码独立保留白盒、2 项分块重组边界白盒（无 F 终块拒绝、reset 丢弃半消息）、1 项 PublishResponse 往返保留 DataValue Overflow InfoBits bit 7 白盒、BrowsePaginator 安全失败 9 项白盒（CP 超限、空 CP 仍返回结果、无待续 CP、CP 截断；连续页同一 CP 视为合法）与 1 项 BrowseNext 请求侧上限白盒（空数组、100001 项数组、65536 字节游标与两条边界）、1 项重排队列溢出转 FailBack 且保序保留已入队条目的白盒、2 项 DeleteMonitoredItems 请求校验/编码与响应往返/坏码保留白盒 | `moon test --target native` → exit 0 / `Total tests: 267, passed: 267, failed: 0.` | 夹具/桩故障注入路径按 CONFORMANCE 记 Partial |
| 8. 发布到 mooncakes.io； | 满足 | 0.11.2 已发布；`scripts/check-release.ps1` exit 0；GitHub Release `v0.11.2`（body 取自 CHANGELOG 0.11.2 段） | `moon search Duckweed/moon-opcua-client --limit 1` 版本行 `Duckweed/moon-opcua-client@0.11.2` 与 `moon.mod` 一致；见脚本表 | — |
| 9. 采用 OSI 认可的开源许可证；如参考或移植其他开源项目，应符合原项目许可证要求。 | 满足 | `LICENSE` MIT（SPDX `MIT`），`moon.mod` `license = "MIT"`；`PROVENANCE.md`：无第三方源码移植，依赖 moonua@0.3.0（Apache-2.0）；open62541 仅在 CI 构建作对端，未复制源码 | `git show HEAD:LICENSE` → exit 0 / `MIT License` | — |

## 二、申报材料八项内容自查

对照 `2026-12/参赛材料/moon-opcua-client-项目申报书.md`（2026-12-31 已同步到 0.11.1 口径；0.11.2 为纯文档修正，不再改动申报书）：

1. **项目名称**：已写（申报书第 3 行）。✅
2. **项目简介**：已写（第 10–14 行）。✅
3. **项目方向，通用性说明**：已写工具库方向（第 4、10–14 行）。✅
4. **至少 3 个完整的预期使用场景**：已写 3 条（第 16–20 行）。✅
5. **拟实现的核心功能**：已写（第 22–28 行），与 CONFORMANCE §3 封闭范围一致。✅
6. **是否为原创项目、移植项目或参考已有开源项目**：已写明原创、非移植（第 5、24 行）。✅
7. **如为移植项目，需说明参考项目名称、来源链接和许可证**：不适用（非移植）；已说明 moonua@0.3.0 Apache-2.0 复用边界。✅
8. **GitHub 仓库链接，含有不少于 10 个有效 commits**：链接见第 7 行；HEAD 实测 180 个连续有效提交，无空提交/重复提交（见 scripts/verify_acceptance.ps1 本轮输出）。✅

## 三、口径说明

- **统一实测口径**：提交数、测试数、发布版本与脚本检查以 `scripts/verify_acceptance.ps1`
  的一次真实运行为准，完整输出在 `docs/evidence/2026-12-16-acceptance-script/`。
- **提交数与 tag**：`git rev-list --count HEAD` 实测 **180**；annotated tag `v0.11.2`
  指向 0.11.2 发布提交，`main` 与 tag 一致，`git status --porcelain` 为空。
- **测试数**：Native **267/267**，JavaScript/Wasm/Wasm-GC 各 **263/263**，失败 0。
- **mooncakes**：版本行 `Duckweed/moon-opcua-client@0.11.2` 与 `moon.mod` 一致。
- **BrowseNext 口径**：open62541 最小 oracle 原生分页提供 21 个引用（20 个子节点 + 1 个 `HasTypeDefinition`）/ maxReferencesPerNode=5
  的五页实测；连续页返回同一 CP 字节按规范视为合法（不透明句柄）；2026-12-17 起在同一真实 open62541 v1.3.19 服务器上复现过期/非法游标安全失败：已释放游标与篡改游标返回逐结果 `BadContinuationPointInvalid`（`0x804A0000`），空/超上限 `continuationPoints` 数组本地精确拒绝，会话游标池占满返回逐结果 `BadNoContinuationPoints`（`0x804B0000`），已收集的 21 条引用不丢且同一会话通道可继续 Browse（`docs/evidence/2026-12-17-browse-next-stale-cp/`）；asyncua 分页仍为受控工具强制；open62541 的 ContinuationPoint 无 TTL，超时过期子路径在真实服务器上不可构造、仍仅单测覆盖，故 CONFORMANCE
  §4.5 BrowseNext 行记 **Partial**，不冒充全量互操作证据。
- **通知队列溢出口径**：2026-12-18 在受控 asyncua 1.1.8 真实栈（`scripts/run_test_server.py` 未修改）上以 `examples/live_queue_overflow` + `scripts/run_queue_overflow_harness.py` 补齐（`docs/evidence/2026-12-18-queue-overflow/`）：`queueSize=1` 的监控项在 800 ms 发布间隔内连写 4 次只收到最新值 30.4、Status Good 且 Overflow 位 0（§7.38 要求队列大小 1 不得置位）、通知序号 1→2 delta=+1、tracker Accepted、分桶队列 pending=2/dropped_oldest=0；`Requeue` 容量 1 下两次 150 ms socket 超时，第二次溢出转 FailBack（`failed_back=1`、返回 `clientcore: requeue queue full`）且已入队条目 handle/标签/body 不变、迟到 keep-alive 消费后通道可用。2026-12-19（0.10.12）在同一真实栈上以受控夹具 `OPCUA_QUEUE_OVERFLOW=1` 补齐 Overflow InfoBits（`docs/evidence/2026-12-19-queue-overflow/`）：夹具只在真实 monitored-item enqueue 路径上计数丢弃（来自真实 `pop(0)`）并按 OPC 10000-4 §5.13.1.5 / §7.21 Table 140 / §7.38 Table 177 给新的 DataValue 置 InfoBits bit 7（`queueSize > 1` 才置位、`queueSize = 1` 保持 0；不是 UA-TCP 桩）；同订阅下 handle=1（queueSize=1）与 handle=2（queueSize=2、discardOldest=true）各连写 4 次，客户端打印 `value=40.4 overflow_bit=0 dropped=3` 与 `value=40.3/40.4 overflow_bit=1 dropped=2`，150 ms 真实读超时进入 FailBack（`failed_back=1`、pending=0），消费迟到 PublishResponse 后再写 41.5 两监控项各恢复收到 1 条 `overflow_bit=0` 的通知。2026-12-19（0.10.13）同一夹具补 Phase 4 `discardOldest=false` 取证（`docs/evidence/2026-12-19-discard-oldest/`）：同一 4 写连发（50.1–50.4）下 handle=2（`discardOldest=true`）保留 50.3/50.4 且均带 bit 7，handle=3（`discardOldest=false`）保留最旧 50.1（bit 0）并以带 bit 7 的 50.4 替换队尾（`discardOldest=false policy: oldest_kept=50.1 replaced_last=50.4 overflow_bit=1 dropped=2 PASS`），服务端日志 `mid=114 queue_size=2 discard_oldest=False dropped=1/2 overflow_bit=1 value=50.3/50.4`；再写 51.5 后 handle=1/2/3 各收到 1 条 `overflow_bit=0` 通知。夹具边界：stock asyncua 1.1.8 不置 Overflow 位、不实现 `discardOldest=false`，**`queueSize=1` 下 Overflow 位置位按 §7.38 不可构造、未写成已覆盖**（只验证 bit 必须为 0）；`discardOldest=false` 保留最旧/替换队尾策略由同一受控夹具按 §5.13.1.5 在真实 asyncua 栈上实现（不是 UA-TCP 桩，不声称 stock asyncua 原生实现）；FailBack 是 Publish 超时策略而非队列溢出的因果。§4.6 该行保持 Supported，§8 当前未结一项为 `A` 中止块真实对端触发（Republish 两个错误码已由受控夹具 `OPCUA_REPUBLISH_ERRORS=1` 构造并区分，§4.5 该行升为 Supported）。
- **Republish 错误码口径**：2026-12-19（0.10.13）在受控 asyncua 1.1.8 真实栈上以夹具 `OPCUA_REPUBLISH_ERRORS=1`（不是 UA-TCP 桩；保留 asyncua 真实订阅与重传队列，只在真实 TypeId 835 响应上按 OPC 10000-4 §5.14.6 置状态码）构造 `Bad_MessageNotAvailable`（0x807B0000，重复取已 `pop` 的序号与未发送序号 901）与 `Bad_SubscriptionIdInvalid`（0x80280000，未知订阅 id），客户端断言两码不相等且 NotificationMessage 为空（`docs/evidence/2026-12-19-republish-errors/`）；stock asyncua 1.1.8 对两场景返回 Good+空消息（上游 TODO），§4.5 Republish 行升为 Supported 并写明夹具边界。
- **open62541 订阅与批量 Read 口径**：2026-12-18 在真实 open62541 v1.3.19 服务器（`scripts/open62541/demo_server.c` 新增 `Demo.Pressure`/`Demo.Humidity` 只读节点）上以 `examples/live_crosscheck` 跑通 CreateSubscription → CreateMonitoredItems → 写值 `26.25` 触发 DataChange → DeleteMonitoredItems（新增 TypeId 781/784 编解码）→ DeleteSubscriptions，并以同一 `ReadRequest` 批量读取 3 个 NodeId（25.75/101.3/45.0），逐行输出 `[crosscheck-sub]`（CI open62541 step 逐行 grep，证据 `docs/evidence/2026-12-18-open62541-subscription/`）；A 中止块核对固定 open62541 v1.3.19 源码只有入站 A 块解析、出站错误路径为 ERR+FINAL 或 MSG ServiceFault 终块，无出站 A 路径、不可构造，§4.2 保持 Partial（`04-abort-probe.log`），未手工拼字节。
- **§6.7 断线恢复口径**：2026-12-30（0.11.0）在受控 asyncua 1.1.8 真实栈上以夹具 `OPCUA_RECOVERY_FIXTURE=1`（不是 UA-TCP 桩；在真实 `InternalSession`/`InternalSubscription`/`_not_acknowledged_results` 上补齐 stock asyncua 缺少的断链保留会话与订阅、新连接 ActivateSession 重绑、TransferSubscriptions 迁移）跑通 `examples/live_recover_67` + `scripts/run_recover_67_harness.py`：断链后新连接 ActivateSession 返回 Good → Republish 循环取回 79.5 → `Bad_MessageNotAvailable`（0x807b0000）→ Publish 续传 80.5；会话过期（2600 ms > 2000 ms 过期窗）ActivateSession 返回 `ServiceFault Bad_SessionIdInvalid`（0x80250000）→ 新建会话 → TransferSubscriptions 返回 `status=00000000 available=[1,3,4]`（未知 id `sub_id+9000` 返回 `Bad_SubscriptionIdInvalid` 0x80280000）→ Republish 取回 81.5 → Publish 续传 82.5 → DeleteSubscriptions / CloseSession（`docs/evidence/2026-12-30-recover-67/`；CI step `Re-establishing connections §6.7 (ActivateSession re-assign, TransferSubscriptions, Republish loop)` 逐行 grep 16 条）。0.11.1（2026-12-31）在同一真实栈与夹具上补齐 §5.14.7/§6.7 回退与边界分支（`docs/evidence/2026-12-31-recover-67-branches/`）：同会话自迁 `TransferSubscriptions` 返回 `Bad_NothingToDo`（0x800f0000，§5.14.7 Table 96）；存在但不可迁移的跨会话订阅（夹具开关 `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0`）返回 `Bad_SubscriptionIdInvalid`（0x80280000）后按 §6.7 回退 CreateSubscription → CreateMonitoredItems → 写入 83.5 → Publish 收到 83.5（`PHASE4_FALLBACK_PUBLISH subscription=81 sequence=2 value=83.5`）；`sendInitialValues=true`（夹具开关 `OPCUA_RECOVERY_SEND_INITIAL_VALUES=1`，按 §5.14.7 Table 94）无排队值重复 84.5（seq 3）、有排队值保留队列发 85.5（seq 4）；服务端日志记录拒绝、回退创建、`PublishResult` 与 `sendInitialValues`（CI step 逐行 grep 27 条）。边界：stock asyncua 1.1.8 无 TransferSubscriptions，状态码与重发由受控夹具补齐；不可迁移订阅以 `PublishingInterval=777.0` 夹具约定标记；`sendInitialValues=false` 未单独构造；`availableSequenceNumbers` 取 asyncua 未确认重传队列键集合（含此前已投递的 1、3）；仅验证 asyncua 一栈；`live_reconnect`/`live_liveness` 保留为重建会话对照路径。
- **工程约定**：6 个 `pkg.generated.mbti` 由 `moon check` 生成，不手工编辑（CONFORMANCE §9）。

## 四、verify_acceptance.ps1 本轮完整输出

运行命令（仓库根）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify_acceptance.ps1
```

完整输出：

```text
（正文不再逐字粘贴运行输出：提交数会随仅文档的提交变化，逐字日志必然与当前 HEAD 失配。权威复跑方式是仓库根直接执行 `scripts/verify_acceptance.ps1`；`docs/evidence/2026-12-16-acceptance-script/verify_acceptance.log` 保留 0.10.0 首次运行记录，0.11.1 的门禁与发布自检结果见本文件第一至三节）。
```
