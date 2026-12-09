# ROADMAP.md — 后续工作路线

本表只记录候选方向、现状、验收标准、证据来源与状态；矩阵条目结论以
[CONFORMANCE.md](../CONFORMANCE.md) 第 4 节为准。状态只取：**已完成 / 进行中 / 未开始 /
阻塞 / 永久非目标**。矩阵结论与既有对外签名不动；新增能力限于内部编码层与纯新增导出。

**范围纪律**：「进行中 / 未开始 / 阻塞」只允许出现在 CONFORMANCE.md 第 3 节最终范围**之内**的
条目（补字段、补行为、补证据）；凡超出该范围的能力一律记「永久非目标」，不得同时出现在
CONFORMANCE.md 第 8 节后续里程碑里。申报材料的安全边界口径与本表一致。

| 条目 | 现状 | 验收标准 | 证据来源 | 状态 |
|---|---|---|---|---|
| open62541 第三实现交叉验证 | 已在公开 CI 实跑通过：ubuntu runner 按 `scripts/open62541/build_and_run.sh` 从源码构建 open62541 `v1.3.19`（MPL-2.0，amalgamation，需 `--recurse-submodules` 取 ua-nodeset），启动自写最小 oracle `demo_server.c`，端点 `opc.tcp://127.0.0.1:4842`，None 策略、匿名。该路径暴露并修复四个两栈互操作未触发的缺陷：非空 StringTable、null StringTable、RequestHeader 时间戳为 0、匿名 PolicyId 写死。开发机无 docker/cmake/MSVC `cl`，本机未构建；`docker/` 那条路径用自带示例服务器、节点集不匹配，仍未执行 | `examples/live_crosscheck 127.0.0.1 4842` 跑通 Browse → Read 23.5 → Write 25.75 → 回读 25.75 → CloseSession，输出 `Cross-check PASS`，五个断言在 CI 逐条校验 | CI run `48308550400` @ `e4fe801` 作业 `open62541 third-implementation cross-check`，artifact `open62541-crosscheck-log`；`scripts/open62541/README.md`；CONFORMANCE.md §8.3、附录「第二实现状态」 | 已完成 |
| 多块 Secure Conversation 拆分与重组 | 发送侧已实现按阈值把大 MSG 拆为 `C` 中间块 + `F` 终块（`encode_symmetric_chunks`、`send_service_frames`）；入站重组侧已实现跨块聚合（`reassemble_symmetric`、`accept_service_frames`），校验类型/通道令牌/RequestId 一致与序号连续。2026-12-08 本机真实链路：出站 400 字节 String 拆 20 块（19 `C` + 1 `F`），回读一致。出站分块阈值已绑定协商缓冲：默认取 ACK 对端接收容量并与本端 HEL 声明的发送缓冲取小，0/缺失回落默认帧 65535（扣 24 字节对称头开销，服务字节上限 65511），显式 `max_payload` 覆盖入口保留；本机两条链路协商阈值实测均为 65511。重组序号回绕已与发送侧对齐（非零计数器，0xFFFFFFFF→1），跨回绕聚合与跳号拒绝均有单测；更大消息 2500 字节在 300/1024 两档缓冲下分别拆 10 块与 3 块，重组逐字节一致。仍缺：`A` 中止块真实触发源——接收侧识别 A 块并清空部分缓冲已有单测；asyncua 1.1.8 不支持传输中途主动发 Abort，node-opcua 2.191.0 本机探测同样不主动发 A（重组/校验失败回 ERR 帧后断连），两个主流独立实现均缺主动触发源 | 大报文双向 `C`+`F` 拆分与重组；请求/响应方向多块真实链路已验证；待出现会主动发送 A 中止块的对端实现后补真实链路；分块类型/数量/长度一致性断言持续覆盖 | CONFORMANCE.md §4.2「Secure Conversation `C`/`F` 分块重组与 `A` 中止」；`securechannel/conversation.mbt`、`clientcore/handshake.mbt`、`uatcp/chunk_assembler.mbt`；`docs/evidence/2026-12-08-chunking-local/` | 进行中 |
| OpenSecureChannel Renew 真实链路 | Issue 路径在 `live_read` 验证；Renew 仅单测（nonce 保留、签名模式保留），无真实链路证据 | 真实链路上对既有 SecureChannel 发起 Renew，服务端返回新通道令牌，nonce/安全模式按规范保留，会话与在途请求不受影响 | CONFORMANCE.md §4.3「OpenSecureChannel Issue / Renew 与令牌响应」；`services/open_secure_channel.mbt` | 未开始 |
| 入站序号乱序 / 重放真实链路 | 入站严格序校验仅单测（基线建立、缺口报错、被拒值不推进基线）；无真实乱序/重放链路验证 | 受控桩或真实服务器注入重复序号、乱序序号或回退序号，客户端按规范拒绝并保持基线状态；拒绝路径在真实链路上可复现 | CONFORMANCE.md §4.3「入站 SequenceNumber 严格序校验」；`securechannel/sequence.mbt` | 未开始 |
| 通知序列号陈旧 / 跳跃区间 | 去重、陈旧判定、跳跃上报缺口仅单测；无真实陈旧/跳跃链路验证 | 订阅链路上注入重复/陈旧/跳跃通知序号，客户端去重、判陈旧并上报缺失区间，不重复投递已送达值 | CONFORMANCE.md §4.6「通知序列号追踪：去重、陈旧、跳跃区间」；`clientcore/notification_tracker.mbt` | 未开始 |
| FailBack 丢弃与队列溢出转 FailBack | FailBack 计数、队列超上限拒绝、溢出转 FailBack 仅单测；无真实链路证据 | 真实链路构造队列溢出，超额条目转 FailBack 并返回明确容量错误，已入队条目归属与顺序不被挤占 | CONFORMANCE.md §4.6「FailBack 丢弃与队列溢出转 FailBack」；`clientcore/notification_queue.mbt` | 未开始 |
| 分桶通知队列接入 live 示例 | 按监控项分桶、桶满丢最旧、单批超限整批拒绝仅单测；未接入任何真实示例链路 | 示例链路按多监控项分桶入队，桶满只丢本桶最旧，超单批上限整批拒绝；观察跨桶保序与不挤占行为 | CONFORMANCE.md §4.6「通知分桶队列」；`clientcore/notification_queue.mbt` | 未开始 |
| 响应 RequestHandle 关联校验 | Session 生命周期已对 CreateSession（严格入口）、ActivateSession、CloseSession 保存预期句柄；错配/迟到响应失败且不推进状态。兼容 `begin_create()` 因没有句柄输入不校验 | 核心 Session 建立/关闭响应逐句柄配对；后续将同一关联器扩展到全部服务调度入口 | CONFORMANCE.md §7；`clientcore/session.mbt` | 已完成 |
| Read 时间戳与诊断数组对外暴露 | DataValue 对外暴露值与 StatusCode；源/服务时间戳与皮秒字段被消费保线位但未暴露；诊断数组未对外给出 | Read 结果可读取源/服务时间戳与诊断信息数组；时间戳选择与诊断回传在真实链路核对；未暴露字段有明确边界说明 | CONFORMANCE.md §4.5「Read」、§5「DataValue」；`services/read.mbt` | 未开始 |
| Event / StatusChange 通知与 Ack 闭环 | 仅解码 DataChangeNotification；Event/StatusChange 通知未实现；通知重传与序列号确认（Acknowledgement）闭环缺失。三者均在最终范围内（§3「通知载荷」），属终点内待补 | 解码 Event/StatusChange 通知；Publish 携带序列号 Ack；断线重连后按确认区间续传，不重投已确认通知 | CONFORMANCE.md §3「通知载荷」、§4.5「Publish 与 DataChange 通知」、§8.2；`services/subscription.mbt` | 未开始 |
| 端点发现（GetEndpoints / FindServers） | 不在最终范围内：CONFORMANCE.md §3 的服务集合是封闭列表，端点由调用方直接给定；CreateSession 响应端点描述被解码器跳过 | 无（永久非目标）；不规划端点选择与服务发现前置服务 | CONFORMANCE.md §4.4「端点选择 / 发现服务」、§9 | 永久非目标 |
| 签名 / 加密通道与证书链校验 | 仅 `SecurityPolicy None` + 匿名；签名、加密（Sign / SignAndEncrypt）、证书链校验、用户名口令与 X.509 令牌均未实现，且不在最终范围内 | 无（永久非目标）；不在本仓库规划签名/加密通道、证书签发链校验或对端证书信任链。申报材料与本表同口径，不得写成后续里程碑 | CONFORMANCE.md §3、§6、§9 | 永久非目标 |
| 发布版本与源码分叉 | 2026-12-09 已发 `0.4.0`：原 `Unreleased` 条目并入 `## [0.4.0] - 2026-12-09`，`moon.mod`、README 中英安装命令、DELIVERY.md 与 CONFORMANCE.md 版本号同步，`scripts/check-release.ps1` 通过，注册表最新版与发布提交一致。同日早前已发 `0.3.0` | 后续每轮发版前重跑四后端测试并核对注册表版本号、源码内容与公开 API 一致；Unreleased 条目并入版本记录后再打 tag 与 publish | README「安装」、CHANGELOG.md、DELIVERY.md「仓库当前版本」 | 已完成 |
| Variant 标量与数组范围 | 标量仅 Null/Boolean/Int32/UInt32/Double/String；数组/矩阵与其余标量类型显式拒绝，不在最终范围内 | 无（永久非目标）；拒绝路径保留明确错误而非静默截断，不计划扩展类型范围 | CONFORMANCE.md §3、§5「Variant」、§9 | 永久非目标 |
| Native TCP socket 级单测 | 端点参数校验有单测；收发失败路径依赖本地桩 harness，无 socket 级单测 | 补真实 socket 层超时、对端关闭、半帧截断的自动化用例；桩覆盖范围与真实链路边界在矩阵中写明 | CONFORMANCE.md §4.2「Native TCP 完整帧收发与超时映射」；`transport/transport.mbt`、`scripts/run_socket_edge_harness.py` | 未开始 |
| `live-interop` GitHub runner 实跑 | **已在 runner 实跑通过**：CI 串八条链路（读写、重连、重放、订阅生命周期、坏码、KeepAlive 存活、发送侧多块拆分、入站多块重组），2026-12-09 核实 run `48332788552` @ `d33f941` 的该 job 全部 17 个 step success，其中 8 条链路 step 逐条 success；此前 run `48314408182` @ `15c9860` 与 run `48312027320` @ `bd109cf` 同样 success。2026-12-08 的本机等价复跑保留为历史记录，不再是唯一证据 | `live-interop` job 在 Ubuntu runner 上完整通过八条链路；runner 日志留存可查 | run `48332788552`、`48314408182`、`48312027320` 的 `live OPC UA …` job；`.github/workflows/ci.yml`；`docs/evidence/2026-12-08-live-interop-local/`（本机复跑历史） | 已完成 |
