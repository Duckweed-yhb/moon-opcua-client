# BuiltInType 0（Null）与 16（XmlElement）真实链路证据

日期：2026-12-15（本机 Windows，MoonBit `0.1.20261126`，native 后端）
目的：把 BuiltInType 0–25 中最后两族从「只有编解码单测」推进到「有真实链路证据」，
使第 5 节数据范围在 26 个族上全部具备互操作证据，而不是靠「服务器产不出来」解释缺口。

## 结论

| 族 | 值 | 对端 | 解码结果 | 日志 |
|---|---|---|---|---|
| `Null`（0） | 空 Variant（线上只有一个 `0x00` 类型字节） | asyncua 1.1.8（`opc.tcp://127.0.0.1:4840`） | `null` | `01-live-builtin-types.log` |
| `XmlElement`（16） | `<Demo><v>7</v></Demo>`（线上是 UTF-8 String） | node-opcua 2.191.0（`opc.tcp://127.0.0.1:4841`） | `<Demo><v>7</v></Demo>` | `02-live-xml-element.log` |

`01-live-builtin-types.log` 是同一次 Read 请求里读 25 个节点、逐行比对的完整输出，
末行 `BuiltInType rows: 25 PASS`；`XmlElement` 走 `examples/live_read_xml_element`
单独读一个节点，末行 `BuiltInType rows: 1 PASS`。两侧都以 `Session closed` 收尾。

## 为什么分两个对端

- `Null` 需要一个「声明为 BaseDataType（i=24）、值为空 Variant」的变量。asyncua 能直接
  写这种值：`ua.Variant(None, ua.VariantType.Null)`，但 `add_variable` 猜不出 DataType，
  所以夹具显式传 `datatype = ua.NodeId(24)`。线上字节只有 1 个类型字节，解码器读完后
  必须仍与流尾对齐——这正是 `01` 里 25 行之后 `read_end == body.length()` 断言覆盖的部分。
- `XmlElement` 在 asyncua 1.1.8 上产不出来：它的 `variant_to_binary` 没有 XmlElement 分支，
  直接抛 `TypeError`（`docs/evidence/2026-12-14-builtin-type-coverage/02-asyncua-xmlelement-preflight.log`、
  `scripts/preflight_asyncua_xmlelement.py`）。node-opcua 2.191.0 有该分支，把 XML 文本当
  String 写出，所以在 node-opcua oracle 里加一个只读变量 `ns=1;s=Demo.XmlElement`。
  node-opcua 的 `Variant` 对 XmlElement **只接受字符串本体**，传 `{ xml: ... }` 会在编码时抛
  `TypeError: argument must be a string`（本机实证，服务端当场崩），夹具因此传纯字符串。

## 复现

```bash
# 1) Null：asyncua 受控服务器 + 25 行 BuiltInType 读取
python scripts/run_test_server.py                       # 监听 4840
moon run examples/live_read_builtin_types --target native

# 2) XmlElement：node-opcua oracle + 单节点读取
cd scripts/node-opcua
npm install node-opcua@2.191.0 --no-audit --no-fund     # 首次
node run_node_opcua_server.mjs                          # 监听 4841
moon run examples/live_read_xml_element --target native
```

## 文件

- `01-live-builtin-types.log`：asyncua 4840，25 行（含 `Null`）逐行 PASS。
- `02-live-xml-element.log`：node-opcua 4841，`XmlElement` 一行 PASS。
- `03-node-opcua-server.log`：oracle 启动与节点清单（含 `ns=1;s=Demo.XmlElement`）。
- `04-asyncua-server.log`：asyncua 受控服务器 ready 行。