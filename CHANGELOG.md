# Changelog

## [Unreleased]

## [0.2.0] - 2026-12-07

- 新增带严格 continuation point 校验的 BrowseNextRequest（TypeId 533）编码，支持继续浏览或显式释放服务端游标。
- BrowseResponse 新增带原结果索引的 continuation point 提取，为 BrowseNext 请求关联打下边界清晰的基础。
- 新增 BrowseResponse、ReferenceDescription、ExpandedNodeId、QualifiedName 与 LocalizedText 解码。
- 真实服务器示例从 Objects 浏览 Demo 和 Temperature 后再 Read；CI 验证 Browse→Read→CloseSession。
- 四后端测试更新为 Native 66/66，其余各 65/65。

- 增加 Windows/Linux Native TCP 传输、UA-TCP 完整帧读写与真实服务器握手示例。
- 完成 CreateSessionResponse 解码、会话状态机接入和通用 MSG 请求关联。
- 增加 asyncua 受控服务器与 `live_read`，真实完成 SecureChannel、匿名 Session 激活并读取 `ns=2;s=Demo.Temperature = 23.5`。
- 修复 FourByte NodeId 消费位置、Nullable String/ByteString 及带时间戳 DataValue 的兼容问题。

## [0.1.0] - 2026-12-05

- 实现 UA-TCP `HEL`、`ACK`、`ERR`、公共消息头、增量分帧与有界分块重组。
- 实现 `SecurityPolicy None` 下的 OpenSecureChannel 请求/响应、序列号、RequestId、通道令牌与续期模型。
- 实现匿名 CreateSession 请求、ActivateSession 请求/响应、CloseSession 请求/响应，以及 Browse/Read 请求和 ReadResponse/DataValue 解码。
- 实现不依赖 socket 的通道握手状态机与 `Create -> Activate -> Active -> Close` Session 生命周期编排。
- 复用 `oilleelssq-wq/moonua@0.3.0` 的基础二进制数据模型；依赖边界和 TwoByte NodeId 兼容处理记录于 `PROVENANCE.md`。
- Native、JavaScript、Wasm、Wasm-GC 四后端均为 54/54；Ubuntu、Windows CI 覆盖格式、零警告检查、构建、测试和确定性握手示例。
- 首次发布至 Mooncakes：`Duckweed/moon-opcua-client@0.1.0`。

