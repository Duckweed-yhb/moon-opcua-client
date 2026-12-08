# 多块 SecureConversation 本机链路记录（2026-12-08）

## 口径

- 本目录是发送侧多块拆分在**本机受控服务器**上的真实链路记录；服务器为本地
  asyncua 1.1.8（`SecurityPolicy None`、匿名，`opc.tcp://127.0.0.1:4840`）。
- 本记录**不构成** OPC Foundation 认证或 CTT 通过证据；项目未参加官方认证测试，
  不声称通过 CTT。
- 环境：Windows 本机，Python 3.13.16，asyncua 1.1.8（`scripts/requirements-interop.txt`
  锁定），MoonBit `moonc v1.0.0-rc1`，Native 目标。

## 链路与断言

| 项 | 取值 |
|---|---|
| 编排脚本 / 示例 | `scripts/run_chunking_harness.py` + `examples/live_chunk` + `scripts/run_test_server.py` |
| 写入节点 | `ns=2;s=Demo.Greeting`（String，可写） |
| 负载 | 400 字节 ASCII（`abcdefghij` 重复 40 次），UTF-8 字节数等于字符数 |
| 每块服务字节上限 | 24（示例内固定强制阈值，非通道协商值） |
| 出站分块 | 20 块：19 个中间块（`C`）+ 1 个终块（`F`），同一条请求共享同一 RequestId，SequenceNumber 逐块连续 |
| 服务端重组 | asyncua 服务端按 `C`/`F` 重组请求并落值 |
| 回读断言 | 回读 String 与写入负载逐字节相等，长度 400 字节 |
| 结果 | PASS，墙钟 2966 ms（含服务器启动，2026-12-08 本机复测） |
| 原始输出 | `01-live_chunk.log` |

## 复跑命令

```bash
python -m pip install -r scripts/requirements-interop.txt
python scripts/run_chunking_harness.py
```

harness 自行起停受控服务器；客户端由 `moon run examples/live_chunk --target native`
启动。

## 仍未覆盖（不升级矩阵状态）

- **入站多块响应**：本次服务端响应为单个 `F` 终块，客户端重组侧跨块聚合
  （`uatcp/chunk_assembler.mbt`）仍仅由单测覆盖，未在真实链路上收到过多块响应。
- **`A` 中止块真实链路**：中止清空状态路径仅单测覆盖，未在真实链路上触发。
- **分块阈值来源**：本次按示例内固定小阈值强制拆块；尚未把分块阈值绑定到通道
  协商的 `ReceiveBufferSize` / `SendBufferSize`。
- `live-interop` job 在 GitHub runner 上的实跑尚未发生；本记录只证明本机受控链路可复现。
