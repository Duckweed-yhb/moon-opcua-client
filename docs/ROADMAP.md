# ROADMAP.md — 后续工作路线

本表只记录候选方向、现状、验收标准、证据来源与状态；矩阵条目结论以
[CONFORMANCE.md](../CONFORMANCE.md) 第 4 节为准。状态只取：**已完成 / 进行中 / 未开始 /
阻塞 / 永久非目标**。矩阵结论与既有对外签名不动；新增能力限于内部编码层与纯新增导出。

| 条目 | 现状 | 验收标准 | 证据来源 | 状态 |
|---|---|---|---|---|
| open62541 第三实现交叉验证 | 可复现 Dockerfile、compose 与启动脚本已就绪，固定 open62541 tag `v1.3.19`（MPL-2.0），端点 `opc.tcp://127.0.0.1:4842`，None 策略、匿名；本机缺 docker/cmake/MSVC `cl` 工具链，未执行，不构成互操作证据 | 镜像在具备工具链的环境构建启动；`examples/live_crosscheck 127.0.0.1 4842` 跑通 Browse → Read → Write 25.75 → 回读 25.75 → CloseSession，输出 `Cross-check PASS`；节点集与断言一致性在首次实跑时核对 | `docker/Dockerfile`、`docker/docker-compose.yml`、`scripts/open62541/README.md`；CONFORMANCE.md §8.4、附录「第二实现状态」 | 阻塞 |
| 多块 Secure Conversation 拆分与重组 | 发送侧已实现按阈值把大 MSG 拆为 `C` 中间块 + `F` 终块（`encode_symmetric_chunks`、`send_service_frames`）；入站重组侧已实现跨块聚合（`reassemble_symmetric`、`accept_service_frames`），校验类型/通道令牌/RequestId 一致与序号连续。2026-12-08 本机真实链路：出站 400 字节 String 拆 20 块（19 `C` + 1 `F`），回读一致；入站 Read 620 字节 String 响应拆 3 块（2 `C` + 1 `F`），帧字节 300/300/154，序号 6/7/8 连续，重组值逐字节一致。出站分块阈值已绑定协商缓冲：默认取 ACK 对端接收容量并与本端 HEL 声明的发送缓冲取小，0/缺失回落默认帧 65535（扣 24 字节对称头开销，服务字节上限 65511），显式 `max_payload` 覆盖入口保留；本机两条链路协商阈值实测均为 65511。仍缺：`A` 中止块真实链路、重组序号 UInt32 回绕、更大消息多段续块边界压测 | 大报文双向 `C`+`F` 拆分与重组；请求/响应方向多块真实链路已验证；待补 `A` 中止真实链路；分块类型/数量/长度一致性断言持续覆盖 | CONFORMANCE.md §4.2「Secure Conversation `C`/`F` 分块重组与 `A` 中止」；`securechannel/conversation.mbt`、`clientcore/handshake.mbt`、`uatcp/chunk_assembler.mbt`；`docs/evidence/2026-12-08-chunking-local/` | 进行中 |
| OpenSecureChannel Renew 真实链路 | Issue 路径在 `live_read` 验证；Renew 仅单测（nonce 保留、签名模式保留），无真实链路证据 | 真实链路上对既有 SecureChannel 发起 Renew，服务端返回新通道令牌，nonce/安全模式按规范保留，会话与在途请求不受影响 | CONFORMANCE.md §4.3「OpenSecureChannel Issue / Renew 与令牌响应」；`services/open_secure_channel.mbt` | 未开始 |
| 入站序号乱序 / 重放真实链路 | 入站严格序校验仅单测（基线建立、缺口报错、被拒值不推进基线）；无真实乱序/重放链路验证 | 受控桩或真实服务器注入重复序号、乱序序号或回退序号，客户端按规范拒绝并保持基线状态；拒绝路径在真实链路上可复现 | CONFORMANCE.md §4.3「入站 SequenceNumber 严格序校验」；`securechannel/sequence.mbt` | 未开始 |
| 通知序列号陈旧 / 跳跃区间 | 去重、陈旧判定、跳跃上报缺口仅单测；无真实陈旧/跳跃链路验证 | 订阅链路上注入重复/陈旧/跳跃通知序号，客户端去重、判陈旧并上报缺失区间，不重复投递已送达值 | CONFORMANCE.md §4.6「通知序列号追踪：去重、陈旧、跳跃区间」；`clientcore/notification_tracker.mbt` | 未开始 |
| FailBack 丢弃与队列溢出转 FailBack | FailBack 计数、队列超上限拒绝、溢出转 FailBack 仅单测；无真实链路证据 | 真实链路构造队列溢出，超额条目转 FailBack 并返回明确容量错误，已入队条目归属与顺序不被挤占 | CONFORMANCE.md §4.6「FailBack 丢弃与队列溢出转 FailBack」；`clientcore/notification_queue.mbt` | 未开始 |
| 分桶通知队列接入 live 示例 | 按监控项分桶、桶满丢最旧、单批超限整批拒绝仅单测；未接入任何真实示例链路 | 示例链路按多监控项分桶入队，桶满只丢本桶最旧，超单批上限整批拒绝；观察跨桶保序与不挤占行为 | CONFORMANCE.md §4.6「通知分桶队列」；`clientcore/notification_queue.mbt` | 未开始 |
| 响应 RequestHandle 关联校验 | 当前仅按通道在途标志限制单请求；未校验响应 `RequestHandle` 与在途请求句柄的关联 | 响应 `RequestHandle` 与在途请求逐句柄配对；错配/迟到响应被拒绝并记入错误，不误配到新请求 | CONFORMANCE.md §8.1；`services/request_header.mbt`、`clientcore/handshake.mbt` | 未开始 |
| Read 时间戳与诊断数组对外暴露 | DataValue 对外暴露值与 StatusCode；源/服务时间戳与皮秒字段被消费保线位但未暴露；诊断数组未对外给出 | Read 结果可读取源/服务时间戳与诊断信息数组；时间戳选择与诊断回传在真实链路核对；未暴露字段有明确边界说明 | CONFORMANCE.md §4.5「Read」、§5「DataValue」；`services/read.mbt` | 未开始 |
| Event / StatusChange 通知与 Ack 闭环 | 仅解码 DataChangeNotification；Event/StatusChange 通知未实现；通知重传与序列号确认（Acknowledgement）闭环缺失 | 解码 Event/StatusChange 通知；Publish 携带序列号 Ack；断线重连后按确认区间续传，不重投已确认通知 | CONFORMANCE.md §4.5「Publish 与 DataChange 通知」、§8.3；`services/subscription.mbt` | 未开始 |
| 端点发现（GetEndpoints / FindServers） | 当前子集不做端点选择与服务发现；CreateSession 响应端点描述被解码器跳过 | 调用 GetEndpoints（及需要时 FindServers）解析端点列表；端点选择前置服务在受控服务器上跑通；跳过字段的边界写明 | CONFORMANCE.md §4.4「端点选择 / 发现服务」、§8.5 | 未开始 |
| 签名 / 加密通道与证书链校验 | 仅 `SecurityPolicy None` + 匿名；签名、加密（Sign / SignAndEncrypt）、证书链校验、用户名口令与 X.509 令牌均未实现，也不进入当前终点 | 无（永久非目标）；不在本仓库规划签名/加密通道、证书签发链校验或对端证书信任链 | CONFORMANCE.md §6、§9 | 永久非目标 |
| 发布版本与源码分叉 | README 安装命令指向注册表 `Duckweed/moon-opcua-client@0.2.0`；CHANGELOG `Unreleased` 条目尚未发布，注册表版本与当前源码内容存在差异；是否发版由项目负责人决定 | 发版前核对注册表版本号、源码内容与公开 API 一致；Unreleased 条目并入版本记录；发版动作、版本号与 tag 按负责人决策执行，本轮不发版、不改版本号 | README「安装」、CHANGELOG.md `Unreleased`、DELIVERY.md「仓库当前版本」 | 阻塞 |
| Variant 标量与数组范围 | 标量仅 Null/Boolean/Int32/UInt32/Double/String；数组/矩阵与其余标量类型显式拒绝 | 按后续需要扩展标量类型或数组编码；拒绝路径保留明确错误而非静默截断；新增类型有对应编解码断言 | CONFORMANCE.md §5「Variant」；`uabinary/variant.mbt` | 未开始 |
| Native TCP socket 级单测 | 端点参数校验有单测；收发失败路径依赖本地桩 harness，无 socket 级单测 | 补真实 socket 层超时、对端关闭、半帧截断的自动化用例；桩覆盖范围与真实链路边界在矩阵中写明 | CONFORMANCE.md §4.2「Native TCP 完整帧收发与超时映射」；`transport/transport.mbt`、`scripts/run_socket_edge_harness.py` | 未开始 |
| `live-interop` GitHub runner 实跑 | CI 配置已串八条链路（读写、重连、重放、订阅生命周期、坏码、KeepAlive 存活、发送侧多块拆分、入站多块重组）；2026-12-08 本机按 CI 等价命令串行复跑前六条均 PASS，两条多块拆分为本机 harness PASS，但 job 尚未在 GitHub runner 实跑 | `live-interop` job 在 Ubuntu runner 上完整通过八条链路；runner 日志留存可查；本机复跑记录不替代 runner 实跑 | `.github/workflows/ci.yml`；`docs/evidence/2026-12-08-live-interop-local/`、`docs/evidence/2026-12-08-chunking-local/`；CONFORMANCE.md 附录「本机等价复跑记录」 | 阻塞 |
