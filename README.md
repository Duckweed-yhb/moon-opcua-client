# moon-opcua-client

简体中文 | [English](README_EN.md)

`moon-opcua-client` 是使用 MoonBit 实现的 OPC UA 客户端核心库，目标是为工业设备、网关、仿真器和数据采集程序提供可复用的 UA-TCP 传输、SecureChannel/Session 状态机及常用服务调用能力。

## 安装

```bash
moon add Duckweed/moon-opcua-client@0.1.0
```

模块使用 MoonBit 1.0 的 `moon.pkg` 包配置，需要 `moonc` 不低于 `1.0.0-rc1`。

发布状态以现场 `moon view Duckweed/moon-opcua-client@0.2.0` 为准：源码
`moon.mod` 已准备为 `0.2.0`，但 Mooncakes 注册表当前只公开 `0.1.0`（2026-12-05
发布）；上文安装命令代表的是已发布版本，下面描述的 Native 真实链路能力已在
GitHub `main` 完成，尚未随包发布。

## 当前实现

### 真实服务器端到端读写（Native）

```bash
python -m pip install -r scripts/requirements-interop.txt
python scripts/run_test_server.py
# 另一个终端
moon run examples/live_read --target native
```

该命令通过真实 TCP 完成 `HEL/ACK -> OpenSecureChannel -> CreateSession ->
ActivateSession -> Browse -> BrowseNext -> Read -> Write -> Read back ->
CloseSession`：先按分页游标走完 Demo 分支浏览，发现 Temperature 后读取受控
服务器的 Double 节点 `ns=2;s=Demo.Temperature = 23.5`，回写 `25.75` 并再次读取
校验一致性，最后主动关闭会话。`examples/live_handshake` 可单独诊断传输和通道握手。

仓库目前实现了可连接真实 OPC UA 服务器的 Native MVP，以及可跨平台测试的协议核心：

- UA-TCP 8 字节公共消息头，以及 `HEL`、`ACK`、`ERR` 消息编解码；
- 严格的小端序与 UTF-8 基础操作；
- 能处理 TCP 半包、粘包且带容量上限的增量分帧器；
- 有界的 Secure Conversation `C`/`F` 分块重组和 `A` 中止处理；
- 相互独立的 SequenceNumber 与 RequestId 状态及回绕检查；
- 基于 MoonUA 的 NodeId、标量 Variant 和 DataValue 编解码；
- 通用服务 RequestHeader 编码；
- OpenSecureChannel 请求/响应、通道令牌和续期；
- 完整终块 `OPN`、`MSG`、`CLO` Secure Conversation 封装；
- `SecurityPolicy None` 下的匿名 CreateSession 请求编码及响应解码；
- 匿名 ActivateSession 请求，以及服务器 Nonce 和证书校验结果响应解码；
- 可选删除订阅的 CloseSession 请求与响应解码；
- 默认视图 Browse 请求与 BrowseResponse/ReferenceDescription 解码（含 ExpandedNodeId、QualifiedName、LocalizedText），以及带类型的 Read 请求和保序的 Read 响应/DataValue 解码；
- BrowseNextResponse（TypeId 536）解码，带结果数、引用数和 continuation point 字节上限；分页编排器保留原结果索引关联游标，支持正常续传与显式释放，限制最大页数与累计引用数，遇到无效或过期游标安全失败且不丢弃已收集引用；
- WriteRequest（TypeId 673）/WriteResponse（TypeId 676）编解码，`WriteRequest::pair_response` 校验结果数量后把逐节点 StatusCode 与原始写入项配对；
- `ReadRequest::pair_response` 在校验结果数量后，把每个 DataValue 与原始 NodeId/AttributeId 安全配对，避免异常服务器响应造成节点和值错位；
- Native 套接字设置 10 秒收发超时，超时与对端关闭单独映射为错误；分帧器区分对端中途关闭与正常关闭，并拒绝低于最小帧长和未知消息类型的头部；
- 不依赖 socket 的 `HEL -> ACK -> OPN -> ChannelOpen` 状态机；
- 不依赖传输层的 `Create -> Activate -> Active -> Close` Session 生命周期状态机；
- 非法报文拒绝；
- Native 87 项、JavaScript/Wasm/Wasm-GC 各 86 项测试；
- Ubuntu、Windows CI，覆盖格式、零警告检查、构建和测试。

当前版本定位是 OPC UA 客户端协议基础，并不宣称已经完整支持 OPC UA。

## 后续计划

1. 公开 Read 响应的时间戳与诊断信息；补齐响应 RequestHandle 与请求句柄的关联校验。
2. 增加断线重连、连接阶段超时和异常关闭恢复。
3. open62541 互操作测试与诊断信息。
4. 后续里程碑再扩展 Subscription；加密、签名与证书安全策略属更晚路线。

## 包结构

- `uatcp/`：传输头、握手消息、增量分帧和消息分块；
- `securechannel/`：通道内序列号与请求关联状态；
- `uabinary/`：基于 MoonUA 的 NodeId、Variant、DataValue 聚焦适配层；
- `services/`：通道、会话、Browse 和 Read 服务模型；
- `clientcore/`：不依赖 socket 的确定性通道握手与 Session 生命周期编排；
- `examples/handshake/`：脚本化的端到端握手时间线。
- `transport/`：Windows/Linux Native TCP 与 UA-TCP 完整帧收发；
- `examples/live_handshake/`：真实服务器 HEL/ACK/OPN 诊断；
- `examples/live_read/`：真实服务器会话激活、节点读取与主动关闭验收。

## v0.1 非目标

- 实现全部 OPC UA 服务；
- 替代完整的 OPC UA 服务器 SDK；
- 把 `SecurityPolicy None` 描述为可用于生产环境的安全部署；
- 在没有互操作理由的情况下重复实现现有二进制编解码能力。

## 生态复用与来源说明

本项目依赖 `oilleelssq-wq/moonua@0.3.0`（Apache-2.0）复用 OPC UA Binary Encoding 基础能力。本地 `uabinary` 包把 MoonUA 的完整数据模型适配为当前客户端所需的较小接口，并对已经记录的 TwoByte NodeId 兼容差异进行标准化处理。UA-TCP、SecureChannel、服务消息和客户端编排仍为本项目的原创实现。

依赖边界、协议规范、行为参考及许可证说明详见 [PROVENANCE.md](PROVENANCE.md)。

## 开发与测试

```bash
moon check --target native --deny-warn
moon check --target js --deny-warn
moon check --target wasm --deny-warn
moon check --target wasm-gc --deny-warn
moon test --target native
moon test --target js
moon test --target wasm
moon test --target wasm-gc
```

Native 当前为 87/87；JavaScript、Wasm、Wasm-GC 各为 86/86。GitHub
Actions 在 Ubuntu 与 Windows 执行格式、零警告检查、构建和测试，并在
Ubuntu 启动受控 OPC UA 服务器验证真实节点浏览、读取、回写与关闭。

运行不依赖 socket 的握手示例：

```bash
moon run examples/handshake --target native
```

该示例以脚本模拟服务端，适合协议回归；真实网络互操作请运行前文的
`examples/live_read`，它会建立匿名 Session、读取固定 Double 节点并主动关闭会话。

发布与验收复现清单见 [DELIVERY.md](DELIVERY.md)，版本变更见 [CHANGELOG.md](CHANGELOG.md)。

## 许可证

MIT
