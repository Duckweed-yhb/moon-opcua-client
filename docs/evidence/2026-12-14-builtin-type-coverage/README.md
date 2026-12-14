# 2026-12-14 BuiltInType 标量全族真实链路

本目录记录 `examples/live_read_builtin_types` 在受控 asyncua 1.1.8 服务器上
**一次 Read 请求读完 22 个标量节点**的原始输出。目的是把 `CONFORMANCE.md` 第 5 节
的 Variant 行从「只有 NodeId/StatusCode/LocalizedText/QualifiedName 四族 + Float 数组与矩阵
有真链路」推进到「标量各族都有真链路」，并留下每个节点**线上解出的值**与**服务器发布的值**。

## 环境与命令

| 项 | 值 |
|---|---|
| 采集时间 | 2026-12-14T15:10:35+08:00（本机时区 +08:00） |
| 主机 | Windows 开发机，**未在 GitHub runner 上实跑** |
| Python | 3.13.5 |
| 受控服务器 | `python scripts/run_test_server.py`，asyncua **1.1.8**，`SecurityPolicy None` / `MessageSecurityMode None` / 匿名 |
| 端点 | `opc.tcp://127.0.0.1:4840`（命名空间 `urn:moonbit:moon-opcua-client:test` = `ns=2`） |
| 客户端 | `moon run examples/live_read_builtin_types --target native` |
| MoonBit 工具链 | `moon 0.1.20261126 (ccd306a 2026-11-26)` |
| 原始日志 | [`01-live_read_builtin_types.log`](./01-live_read_builtin_types.log)（服务器就绪行 + 客户端完整 stdout + stderr + 退出码） |
| XmlElement 编码预检 | [`02-asyncua-xmlelement-preflight.log`](./02-asyncua-xmlelement-preflight.log) |
| 客户端退出码 | 0 |

节点在 `scripts/run_test_server.py` 的 `builtin_variables` 列表里构造，命名规则
`ns=2;s=Demo.Builtin<Family>`。取值刻意选成「解错就对不上」：有符号值取负、无符号值超出同
宽有符号范围、Guid 非全零、DateTime 固定时刻、LocalizedText 带非 ASCII、ByteString 含
`0x00/0x7f/0x80/0xff`。

**挂载位置的修正（2026-12-14 晚，CI run `#75` 之后）**：这 22 个节点原本直接挂在 `Demo`
对象下，把 `examples/live_read` 对 Demo 分支的分页浏览从 7 页撑到 14 页，超过
`PagedBrowseLimits::new(8, 100)` 的上限，导致同一 job 的标量步骤在 runner 上失败
（本机 7 页时不会触发）。现在它们挂在独立对象 `DemoBuiltin` 下，**NodeId 与取值一个没变**，
所以本目录表格里的路径与期望值仍然有效；`live_read` 回到 14 references / 7 页。

## 22 个节点各自读回了什么

客户端一次 `Read` 带全部节点，**先逐条断言、断言通过才打印 PASS 行**；任一不等就
`return Err(...)` 并以退出码 1 结束，不会留下该行的 PASS。

| 节点后缀 | BuiltInType | 服务器发布的值 | 从线上解出的值 | 结果 |
|---|---|---|---|---|
| `Boolean` | 1 | `true` | `true` | PASS |
| `SByte` | 2 | `-42` | `-42` | PASS |
| `Byte` | 3 | `200` | `200` | PASS |
| `Int16` | 4 | `-12345` | `-12345` | PASS |
| `UInt16` | 5 | `54321` | `54321` | PASS |
| `Int32` | 6 | `-1234567890` | `-1234567890` | PASS |
| `UInt32` | 7 | `3210987654` | `3210987654` | PASS |
| `Int64` | 8 | `-1234567890123456` | `-1234567890123456` | PASS |
| `UInt64` | 9 | `12345678901234567890` | `12345678901234567890` | PASS |
| `Float` | 10 | `1.5` | `1.5` | PASS |
| `Double` | 11 | `2.718281828459045` | `2.718281828459045` | PASS |
| `String` | 12 | `"moonbit-builtin-probe"` | `"moonbit-builtin-probe"` | PASS |
| `DateTime` | 13 | `134416910456780000`（ticks，= 2026-12-14T03:04:05.678Z） | `134416910456780000` | PASS |
| `Guid` | 14 | `33221100554477668899aabbccddeeff`（线上字节序） | 同左 | PASS |
| `ByteString` | 15 | `00017f80ff` | `00017f80ff` | PASS |
| `NodeId` | 17 | `ns=2;s=Demo.Temperature` | 同左 | PASS |
| `ExpandedNodeId` | 18 | `ns=0;s=Demo.Temperature nsu=urn:moonbit:moon-opcua-client:test` | 同左 | PASS |
| `ExpandedNodeIdIndexOnly` | 18 | `ns=2;s=Demo.Temperature` | 同左 | PASS |
| `StatusCode` | 19 | `0x80340000`（`BadNodeIdUnknown`） | `0x80340000` | PASS |
| `QualifiedName` | 20 | `ns=2;Temperature` | 同左 | PASS |
| `LocalizedText` | 21 | `Text="温度" Locale="zh-CN"` | 同左 | PASS |
| `ExtensionObject` | 22 | `type=ns=0;i=864 body=01020304` | 同左 | PASS |

两处需要解释的地方，日志里都能自己核对：

- **Guid 是线上字节序**。OPC UA 按 .NET GUID 布局写 Guid，规范 UUID
  `00112233-4455-6677-8899-aabbccddeeff` 的 16 个线上字节是
  `33 22 11 00 55 44 77 66 88 99 aa bb cc dd ee ff`。断言这 16 个字节，等于断言
  编解码前后一个字节都没变；客户端不解码成 UUID 字符串，也不做大小端重排。
- **ExpandedNodeId 两行**。Part 6 规定带 `NamespaceUri` 的 ExpandedNodeId 的命名空间索引
  必须为 0，asyncua 却把 URI 和 `NamespaceIndex=2` 一起写了。客户端保留 URI、把索引正常化为 0
  （`ExpandedNodeId` 行），`ExpandedNodeIdIndexOnly` 行则是不带 URI 的普通形态，索引照原样读出。
  这两行一起说明：客户端读的是「URI 存在时以 URI 为准」，而不是把索引读丢。

## 这份证据能推到哪、不能推到哪

- **能推**：上面 22 行覆盖的 BuiltInType 族（布尔、有/无符号各宽度整数、Float、Double、
  String、DateTime、Guid、ByteString、NodeId、ExpandedNodeId、StatusCode、QualifiedName、
  LocalizedText、ExtensionObject）经过真实 UA-TCP + SecureChannel + Session + `ReadResponse`
  解码后与服务器发布值逐字段相等；这一层不是编解码单测，是真实服务器的真实报文。
- **能推**：`UInt64` 的 12345678901234567890 超过 `Int64` 上限仍原样读回，说明无符号 64 位没有
  被当成有符号截断；`StatusCode` 的 0x80340000 未丢位；`ByteString` 的 0x00/0x80/0xff 未截断。
- **不能推**：`Null`（BuiltInType 0）。它没有对应的 DataType 节点，变量无法以它为数据类型，
  受控服务器上不存在可读的 Null 节点；这一族的覆盖只在编解码实现与四后端往返单测。
- **不能推**：`XmlElement`（16）。asyncua 1.1.8 没有该变体的编码器——同解释器下
  `variant_to_binary` 对 XmlElement 抛 `TypeError: must be called with a dataclass type or
  instance`（见 `02-asyncua-xmlelement-preflight.log`，同脚本里 ExpandedNodeId 作为对照成功）。
  服务器发不出这种值，客户端也就没有真实链路可读；覆盖同样只在编解码与四后端往返单测。
- **不能推**：`ExtensionObject` 的**结构体字段布局**。这里只证明 ExtensionObject 信封
  （TypeId `i=864` + 4 字节 body）能原样穿过真实链路；body 被当作不透明 ByteString 比较，
  没有解析 `i=864` 对应结构的字段。客户端本来也只暴露 `{type_id, body}`，不解释 body。
  另外该节点必须显式声明 DataType 为 Structure（`i=22`），因为 asyncua 无法为裸
  ExtensionObject 猜出 DataType（`_guess_datatype` 会抛 UaError），这是夹具侧约束。
- **不能推**：数组/矩阵、DataValue 元数据、订阅与通知。那些在
  `docs/evidence/2026-12-13-scalar-coverage/`、`2026-12-11-read-metadata-ack/`、
  `2026-12-12-event-local/`、`2026-12-14-statuschange-local/` 里各证各的。
- **不能推**：写回。22 个节点都是只读变量，本次只做 `Read`。
- **已执行/未执行**：22 行 PASS 已串入 CI `live-interop` 的 `live_read` 之后，作为逐行
  `grep` 断言（`.github/workflows/ci.yml`）。本目录的证据来自本机一次运行，**本轮没有在
  GitHub runner 上实跑**；runner 上的结果由下一次推送后的 CI 记录给出，不在此冒充。

## 复现

```sh
python scripts/run_test_server.py            # 终端一
moon run examples/live_read_builtin_types --target native   # 终端二
python scripts/preflight_asyncua_xmlelement.py             # XmlElement 编码预检
```
