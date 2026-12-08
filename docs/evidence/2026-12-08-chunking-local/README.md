# 多块 SecureConversation 本机链路记录（2026-12-08）

## 口径

- 本目录是多块 SecureConversation 在**本机受控服务器**上的真实链路记录；服务器为本地
  asyncua 1.1.8（`SecurityPolicy None`、匿名，`opc.tcp://127.0.0.1:4840`）。
- 本记录**不构成** OPC Foundation 认证或 CTT 通过证据；项目未参加官方认证测试，
  不声称通过 CTT。
- 环境：Windows 本机，Python 3.13.16，asyncua 1.1.8（`scripts/requirements-interop.txt`
  锁定），MoonBit `moonc v1.0.0-rc1`，Native 目标。

## 出站方向：发送侧拆分（请求）

| 项 | 取值 |
|---|---|
| 编排脚本 / 示例 | `scripts/run_chunking_harness.py` + `examples/live_chunk` + `scripts/run_test_server.py` |
| 写入节点 | `ns=2;s=Demo.Greeting`（String，可写） |
| 负载 | 400 字节 ASCII（`abcdefghij` 重复 40 次），UTF-8 字节数等于字符数 |
| 协商出站阈值 | 本机 ACK 对端接收容量与本端发送缓冲取小后实测 65511 服务字节（默认回落帧 65535 − 24 头开销）；走协商默认时 400 字节正文单块即可容纳 |
| 每块服务字节上限 | 示例内显式覆盖为 24（强制拆块用，非通道协商值）；协商默认路径由 `send_service_frames_negotiated` 推导 |
| 出站分块 | 20 块：19 个中间块（`C`）+ 1 个终块（`F`），同一条请求共享同一 RequestId，SequenceNumber 逐块连续 |
| 服务端重组 | asyncua 服务端按 `C`/`F` 重组请求并落值 |
| 回读断言 | 回读 String 与写入负载逐字节相等，长度 400 字节 |
| 结果 | PASS（2026-12-08 本机复测） |
| 原始输出 | `01-live_chunk.log` |

## 入站方向：响应重组（响应）

| 项 | 取值 |
|---|---|
| 编排脚本 / 示例 | `scripts/run_inbound_chunking_harness.py` + `examples/live_inbound_chunk` + `scripts/run_test_server.py` |
| 读取节点 | `ns=2;s=Demo.LargeText`（只读 String） |
| 触发方式 | 客户端在 HEL 中声明 `ReceiveBufferSize`，服务端按该接收能力拆分出站响应；该字段是对端出站上限的来源，与本端出站阈值方向相反。harness 跑两档：300 与 1024 |
| 本端出站协商阈值 | 实测 65511 服务字节（本端出站请求为小报文，未受其约束） |
| 负载 | 2500 字节 ASCII（`abcdefghij` 重复 250 次） |
| 入站分块（300 档） | 10 块：9 个中间块（`C`）+ 1 个终块（`F`）；帧字节 300×9 + 102；SequenceNumber 6–15 逐块连续；同一条响应共享同一 RequestId |
| 入站分块（1024 档） | 3 块：2 个中间块（`C`）+ 1 个终块（`F`）；帧字节 1024、1024、586；SequenceNumber 4–6 逐块连续；缓冲加大后块数由 10 降到 3 |
| 客户端重组 | 按到达顺序逐块追加聚合跨块正文，校验类型/通道令牌/RequestId 一致、序号连续；实现为逐块追加，峰值内存约等于整条消息大小，不随块数额外膨胀 |
| 断言 | 两档重组后 String 均与节点值逐字节相等，长度 2500 字节；harness 另校验序号连续、`F` 恰为 1 个、大缓冲档块数更少 |
| 结果 | PASS（2026-12-08 本机复测） |
| 原始输出 | `02-live_inbound_chunk.log` |

## 中止块触发探测：node-opcua 第二实现（端口 4841 / 4844）

| 项 | 取值 |
|---|---|
| 探测脚本 | `scripts/node-opcua/probe_abort_frames.mjs`（裸 UA-TCP，手工编 HEL、解析回帧） |
| 服务器 | `scripts/node-opcua/run_node_opcua_server.mjs`，node-opcua `2.191.0`；限额夹紧由 `OPCUA_MAX_MESSAGE_SIZE` 等环境变量经 `transportSettings.adjustTransportLimits` 注入 |
| 场景 A（默认限额，未知令牌单块 MSG） | ACK 后回 ERR `0x80820000` `BadTcpInternalError`（invalid securityPolicy），断连；未见 A 块 |
| 场景 B（夹紧 `maxMessageSize=300`/`maxChunkCount=4`，单块超限整帧 424 字节） | ACK 回带 `maxMessageSize=300, maxChunkCount=4`；大小守卫触发后回 ERR `0x80800000` `BadTcpMessageTooLarge`，Reason 原文 `max message size exceeded: 300 : total message size 424 `；未见 A 块 |
| 场景 C（同限额，C+F 双块续块） | 首块安全头/策略校验阶段即被拒，回 ERR `0x80820000` `BadTcpInternalError`；未见 A 块 |
| 结论 | 三个场景网线上均未出现分块类型 `0x41`（A，Abort）；node-opcua 重组/校验失败回 ERR 帧后断连，不主动发 A 中止块。连同 asyncua 1.1.8 的既有记录，两个主流独立实现均缺主动触发 A 的对端源；本仓接收侧已能识别 A 块并清空部分缓冲（单测覆盖），缺的是真实触发源 |
| 原始输出 | `03-nodeopcua-abort-probe.log` |

## 复跑命令

```bash
python -m pip install -r scripts/requirements-interop.txt
python scripts/run_chunking_harness.py
python scripts/run_inbound_chunking_harness.py
```

node-opcua 中止块探测（先在 `scripts/node-opcua` 执行 `npm install node-opcua@2.191.0`）：

```bash
# 默认限额场景 A
node scripts/node-opcua/run_node_opcua_server.mjs &   # 4841
OPCUA_PORT=4841 PROBE_MODE=single node scripts/node-opcua/probe_abort_frames.mjs
# 夹紧限额场景 B/C（4844）
OPCUA_PORT=4844 OPCUA_MAX_MESSAGE_SIZE=300 OPCUA_MAX_CHUNK_COUNT=4 \
  node scripts/node-opcua/run_node_opcua_server.mjs &
OPCUA_PORT=4844 PROBE_MODE=oversize node scripts/node-opcua/probe_abort_frames.mjs
OPCUA_PORT=4844 PROBE_MODE=overflow node scripts/node-opcua/probe_abort_frames.mjs
```

harness 自行起停受控服务器；客户端由 `moon run examples/<example> --target native`
启动。

## 仍未覆盖（不升级矩阵状态）

- **`A` 中止块真实触发源仍缺**：本仓接收侧已识别 A 块并清空部分缓冲（单测覆盖）；
  受控 asyncua 1.1.8 不支持传输中途主动发 Abort，第二实现 node-opcua 2.191.0 经本机
  探测同样不主动发 A 块（重组/校验失败回 ERR 帧后断连，见 `03-nodeopcua-abort-probe.log`）。
  两个主流独立实现均缺主动触发源，本端解析与释放能力已具备，真实 A 块链路证据仍无。
- **分块阈值来源（已关闭）**：出站拆分默认阈值已绑定通道协商缓冲，取 ACK 对端接收容量
  与本端 HEL 发送缓冲的较小值，0/缺失回落默认帧 65535（服务字节 65511）；显式固定阈值
  覆盖入口保留供示例/测试强制拆块。
- **重组序号回绕（已关闭）**：重组器连续性校验与发送侧同为非零计数器规则（1 起、
  0xFFFFFFFF→1）；单测覆盖 0xFFFFFFFE、0xFFFFFFFF→1 跨回绕聚合通过，跳过回绕值的
  跳号仍被拒绝。非 LegacySequenceNumbers=FALSE 的「0 起、回 0」剖面未覆盖。
- **更大消息多段续块（已关闭）**：2500 字节消息在 300 档拆 10 块、1024 档拆 3 块，
  逐块追加聚合，重组值与节点值逐字节一致。
- `live-interop` job 在 GitHub runner 上的实跑尚未发生；本记录只证明本机受控链路可复现。
