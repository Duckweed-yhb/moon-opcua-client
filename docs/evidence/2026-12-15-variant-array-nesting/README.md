# 2026-12-15 — Variant[] 与递归嵌套 Variant 真实链路

本目录记录 `0.7.4` 新增 BuiltInType 24（Variant）能力的真实链路证据：受控 asyncua 1.1.8
服务器（`scripts/run_test_server.py`，`opc.tcp://127.0.0.1:4840`，`None` + 匿名）新增两个节点，
MoonBit 客户端 `examples/live_read_builtin_types` 在同一次 ReadResponse 内解码并与服务器发布值比对。

## 断言

| 节点 | 服务器发布 | 客户端解码 |
| --- | --- | --- |
| `ns=2;s=Demo.BuiltinVariantArray` | `array[7,"hi",true] element_type=24` | 同左 |
| `ns=2;s=Demo.BuiltinVariantNested` | `array[array[7,8] element_type=24] element_type=24` | 同左 |

两个节点的变量 DataType 显式声明为 `ua.NodeId(24)`：asyncua 无法从值推断 Variant 的 DataType，
与既有 `ExtensionObject` 节点声明 `ua.NodeId(22)` 是同一理由。

## 线上字节

- 异构 `Variant[]`：`0x98 03 00 00 00 | 06 07 00 00 00 | 0C 02 00 00 00 'h' 'i' | 01 01`
  （mask `0x98` = array | BuiltInType 24，随后 count 与三个各自带类型字节的完整 Variant）。
- 两层嵌套：`0x98 01 00 00 00 | 0x98 02 00 00 00 | 06 07 00 00 00 | 06 08 00 00 00`。
- asyncua 的 `ua.Variant.__post_init__` 会把「值为 Variant」的标量构造拍平成内层类型（实测
  `ua.Variant(ua.Variant(7))` 的类型为 `Int32`），因此标量嵌套 Variant 无法由该对端产出；
  上面的两层嵌套用「Variant 数组里再放 Variant 数组」构造，是真实的 BuiltInType 24 两层结构。

## 文件

- `live-builtin-types.log`：客户端完整输出（24 行 `PASS`、`BuiltInType rows: 24 PASS`、`Session closed`）。
- `server.log`：受控服务器启动行。

复现：先 `python scripts/run_test_server.py`，再 `moon run examples/live_read_builtin_types --target native`。