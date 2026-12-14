# 2026-12-13 Variant 非数值标量的真实链路

受控服务器：asyncua 1.1.8，`scripts/run_test_server.py`，端点 `opc.tcp://127.0.0.1:4840`，
`SecurityPolicy None` + 匿名。客户端：Native 后端，`examples/live_read`（已串入 CI `live-interop`
的 `Read a node from a live OPC UA server` step）。

## 为什么补这条证据

`CONFORMANCE.md` 第 5 节把 Variant 的数值与字符串标量、NodeId/StatusCode/LocalizedText/
QualifiedName 标量、同质数组与多维矩阵判为 Supported，而 §4.1 的 Supported 要求实现、自动测试、
真实服务器互操作三者齐备。此前真实链路只读过 Double（`Demo.Temperature`）、String
（`Demo.Greeting`、`Demo.LargeText`）、Float 数组与 Float 矩阵，非数值标量只有单测。
本轮在**受控服务器与客户端两侧**各加四类非数值标量，让这一行的证据面与声明面一致：

| 节点 | 服务器发布值 | 客户端解码断言（`01-live_read.log`） |
|---|---|---|
| `ns=2;s=Demo.ScalarNodeId` | NodeId `ns=2;s=Demo.Temperature` | `Variant scalar NodeId: decoded=ns=2;s=Demo.Temperature published=ns=2;s=Demo.Temperature PASS` |
| `ns=2;s=Demo.ScalarStatusCode` | StatusCode `0x80340000`（BadNodeIdUnknown） | `Variant scalar StatusCode (0x80340000): decoded=2150891520 published=2150891520 PASS` |
| `ns=2;s=Demo.ScalarLocalizedText` | `Text="温度" Locale="zh-CN"` | `Variant scalar LocalizedText: decoded=Text="温度" Locale="zh-CN" published=Text="温度" Locale="zh-CN" PASS` |
| `ns=2;s=Demo.ScalarQualifiedName` | `Name="Temperature" NamespaceIndex=2` | `Variant scalar QualifiedName: decoded=Name="Temperature" NamespaceIndex=2 published=Name="Temperature" NamespaceIndex=2 PASS` |

四条值在**同一个 ReadResponse** 里返回：客户端一次 Read 请求带 4 个节点，按序号配对后逐条比对
解码值与服务器发布值；任一不符则在打印 PASS 行之前返回错误。因此日志里的 PASS 行等价于
「解码值 == 发布值」这个比较在真实链路上成立。

## 仍未覆盖的类型

`CONFORMANCE.md` 第 5 节把其余 BuiltInType 标量（`Null`、Boolean、SByte、Byte、Int16、UInt16、
Int32、UInt32、Int64、UInt64、DateTime、Guid、ByteString、XmlElement、ExpandedNodeId、
ExtensionObject）单列为 Partial：编解码与四后端往返单测齐备，但受控服务器目前没有为它们建节点，
真实链路尚未读过。本目录只声称上表四条，不包含这些类型。

## 复现

```sh
python scripts/run_test_server.py          # 终端一
moon run examples/live_read --target native  # 终端二
```

`01-live_read.log` 是 2026-12-13 本机一次完整运行的原始输出（含前面的握手、续期、分页浏览、
读写与 Read 元数据段落）。
