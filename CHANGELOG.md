# Changelog

本项目遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 与语义化版本。

## [Unreleased]

## [0.1.0] - 2026-12-05

- 实现 UA-TCP `HEL`、`ACK`、`ERR`、公共消息头、增量分帧与有界分块重组。
- 实现 `SecurityPolicy None` 下的 OpenSecureChannel 请求/响应、序列号、RequestId、通道令牌与续期模型。
- 实现匿名 CreateSession 请求、ActivateSession 请求/响应、CloseSession 请求/响应，以及 Browse/Read 请求和 ReadResponse/DataValue 解码。
- 实现不依赖 socket 的通道握手状态机与 `Create -> Activate -> Active -> Close` Session 生命周期编排。
- 复用 `oilleelssq-wq/moonua@0.3.0` 的基础二进制数据模型；依赖边界和 TwoByte NodeId 兼容处理记录于 `PROVENANCE.md`。
- Native、JavaScript、Wasm、Wasm-GC 四后端均为 54/54；Ubuntu、Windows CI 覆盖格式、零警告检查、构建、测试和确定性握手示例。
- 首次发布至 Mooncakes：`Duckweed/moon-opcua-client@0.1.0`。

