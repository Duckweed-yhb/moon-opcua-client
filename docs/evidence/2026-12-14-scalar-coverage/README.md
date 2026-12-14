# 2026-12-14 非数值 Variant 标量：真实链路证据

本目录记录 `examples/live_read` 在受控 asyncua 服务器上读取四个**非数值**标量节点的原始输出。
目的只有一个：把 `CONFORMANCE.md` 第 5 节 Variant 行的「Supported」从「只有数组/矩阵的真链路」
补到「标量族也有真链路」，并且让每个节点在日志里同时打印**线上解出的值**与**服务器发布的值**。

## 环境与命令

| 项 | 值 |
|---|---|
| 采集时间 | 2026-12-14T13:15:25.928652+08:00（本机时区 +08:00） |
| 主机 | Windows（本机开发机），未在 CI runner 上跑 |
| MoonBit 工具链 | `moon 0.1.20261126 (ccd306a 2026-11-26)` |
| Python | 3.13.5 |
| 受控服务器 | `python scripts/run_test_server.py`，asyncua **1.1.8**，`SecurityPolicy None` / `MessageSecurityMode None` / 匿名 |
| 端点 | `opc.tcp://127.0.0.1:4840` |
| 客户端 | `moon run examples/live_read --target native 127.0.0.1 4840` |
| 原始日志 | [`01-live_read.log`](./01-live_read.log)（服务器就绪行 + 客户端完整 stdout + 两段 stderr + 退出码） |
| 客户端退出码 | 0 |

服务器侧四个节点的构造代码在 `scripts/run_test_server.py` 的 `scalar_variables` 列表里；四个节点都注册在
`urn:moonbit:moon-opcua-client:test` 命名空间（`ns=2`），类型分别是 `VariantType.NodeId`、
`VariantType.StatusCode`、`VariantType.LocalizedText`、`VariantType.QualifiedName`。

## 四个节点各自读回了什么

客户端一次 `Read` 请求带四个节点，逐个解码后先断言、断言通过才打印 PASS 行；任何一个不相等都会
`return Err(...)` 并以退出码 1 结束，不会留下 PASS 行。

| 节点 | BuiltInType | 服务器发布的值 | 从线上解出的值 | 断言核对 | 结果 |
|---|---|---|---|---|---|
| `ns=2;s=Demo.ScalarNodeId` | NodeId（17） | `ns=2;s=Demo.Temperature` | `decoded=ns=2;s=Demo.Temperature` | `namespace_index == 2` 且 `identifier == "Demo.Temperature"`（命名空间与标识符两项） | PASS |
| `ns=2;s=Demo.ScalarStatusCode` | StatusCode（19） | `0x80340000`（`BadNodeIdUnknown`，十进制 2150891520） | `decoded=2150891520` | 解出值 `== 0x8034_0000` | PASS |
| `ns=2;s=Demo.ScalarLocalizedText` | LocalizedText（21） | `Text="温度"`、`Locale="zh-CN"` | `decoded=Text="温度" Locale="zh-CN"` | `text == Some("温度")` 且 `locale == Some("zh-CN")`（两个字段分别核对） | PASS |
| `ns=2;s=Demo.ScalarQualifiedName` | QualifiedName（20） | `Name="Temperature"`、`NamespaceIndex=2` | `decoded=Name="Temperature" NamespaceIndex=2` | `name == "Temperature"` 且 `namespace_index == 2`（两个字段分别核对） | PASS |

日志中的四行原文：

```text
Variant scalar NodeId: decoded=ns=2;s=Demo.Temperature published=ns=2;s=Demo.Temperature PASS
Variant scalar StatusCode (0x80340000): decoded=2150891520 published=2150891520 PASS
Variant scalar LocalizedText: decoded=Text="温度" Locale="zh-CN" published=Text="温度" Locale="zh-CN" PASS
Variant scalar QualifiedName: decoded=Name="Temperature" NamespaceIndex=2 published=Name="Temperature" NamespaceIndex=2 PASS
```

同一次运行还带出第 5 节原有的数组/矩阵真链路两行（同一份日志，未改动）：

```text
Variant array: Float[3] PASS
Variant matrix: Float[2,2] PASS
```

## 这份证据能推到哪、不能推到哪

- 能推：BuiltInType 的 NodeId、StatusCode、LocalizedText、QualifiedName 四族标量，经过真实
  UA-TCP + SecureChannel + Session + `ReadResponse` 解码后与服务器发布值逐字段相等。
- 能推：`StatusCode` 的 32 位值在线上往返后不丢位（`0x80340000` 解出 2150891520 == 0x80340000）。
- **不能**推：其余 BuiltInType 族（Boolean、SByte/Byte/Int16/UInt16/Int32/UInt32/Int64/UInt64、DateTime、
  Guid、ByteString、XmlElement、ExpandedNodeId、ExtensionObject、DataValue、
  DiagnosticInfo）的**真链路**覆盖。它们的编解码由 `uabinary/variant_wbtest.mbt` 的往返单测覆盖，本日志
  只证明上述四族。同一份日志里另有 Double 标量（`Value: 23.5`）与 Float 数组/矩阵（`Float[3]`、`Float[2,2]`）
  三行，字符串标量的真实链路在 `docs/evidence/2026-12-08-chunking-local/01-live_chunk.log`（400 字节
  String 写入后回读逐字节一致），都不在本四族之内。
- **不能**推：这四个节点可写、或写回路径。它们都是只读变量，本次只做 `Read`。
- 已执行/未执行：这四个节点的 PASS 行已串入 CI `live-interop` 的 `live_read` step 作为 `grep` 断言
  （`.github/workflows/ci.yml`），但**本轮没有在 GitHub runner 上实跑**——本目录的证据只来自本机一次运行，
  runner 上的复跑待下一次推送后由 CI 记录，不在此冒充。
