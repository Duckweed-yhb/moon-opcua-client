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
| 触发方式 | 客户端在 HEL 中声明 `ReceiveBufferSize=300`，服务端按该接收能力拆分出站响应；该字段是对端出站上限的来源，与本端出站阈值方向相反 |
| 本端出站协商阈值 | 实测 65511 服务字节（本端出站请求为小报文，未受其约束） |
| 负载 | 620 字节 ASCII（`abcdefghij` 重复 62 次） |
| 入站分块 | 3 块：2 个中间块（`C`）+ 1 个终块（`F`）；帧字节 300、300、154；SequenceNumber 6、7、8 逐块连续；同一条响应共享同一 RequestId |
| 客户端重组 | 按到达顺序聚合跨块正文，校验类型/通道令牌/RequestId 一致、序号连续，解码完整响应 |
| 断言 | 重组后 String 与节点值逐字节相等，长度 620 字节；harness 另校验序号连续、`F` 恰为 1 个 |
| 结果 | PASS（2026-12-08 本机复测） |
| 原始输出 | `02-live_inbound_chunk.log` |

## 复跑命令

```bash
python -m pip install -r scripts/requirements-interop.txt
python scripts/run_chunking_harness.py
python scripts/run_inbound_chunking_harness.py
```

harness 自行起停受控服务器；客户端由 `moon run examples/<example> --target native`
启动。

## 仍未覆盖（不升级矩阵状态）

- **`A` 中止块真实链路**：中止清空状态路径仅单测覆盖，受控 asyncua 不支持在传输
  中途主动发 Abort 块，真实链路尚未触发。
- **分块阈值来源（已关闭）**：出站拆分默认阈值已绑定通道协商缓冲，取 ACK 对端接收容量
  与本端 HEL 发送缓冲的较小值，0/缺失回落默认帧 65535（服务字节 65511）；显式固定阈值
  覆盖入口保留供示例/测试强制拆块。
- **重组序号回绕**：入站重组器的序号连续性按 +1 校验，未覆盖 UInt32 回绕到 1 的
  边界（协议回绕路径由 `sequence.mbt` 单测单独覆盖）。
- **入站分块覆盖广度**：仅在小缓冲 300 下验证了一种 3 块响应；更大消息的多段
  续块边界尚未在真实链路上压测。
- `live-interop` job 在 GitHub runner 上的实跑尚未发生；本记录只证明本机受控链路可复现。
