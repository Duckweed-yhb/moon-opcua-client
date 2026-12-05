# 发布与验证

## 安装

```sh
moon add Duckweed/moon-opcua-client@0.1.0
```

Mooncakes 命名空间为 `Duckweed`；GitHub 仓库位于 `Duckweed-yhb/moon-opcua-client`。

## 从源码复现

```sh
moon fmt --check
moon check --target native --deny-warn
moon check --target js --deny-warn
moon check --target wasm --deny-warn
moon check --target wasm-gc --deny-warn
moon test --target native
moon test --target js
moon test --target wasm
moon test --target wasm-gc
moon run examples/handshake --target native
```

当前四个后端均为 54/54。握手示例使用脚本化服务端验证 `HEL -> ACK -> OPN -> ChannelOpen`，不代表真实 open62541 互操作或 Native TCP 已完成。

## 当前交付边界

- 已交付：协议编解码、通道与 Session 纯状态机、基础会话服务、Browse/Read 请求和 Read 响应。
- 尚未交付：CreateSessionResponse、BrowseResponse、Native TCP、真实服务器互操作、Write、Subscription 和安全策略。
- `SecurityPolicy None` 只用于协议开发与测试，不应被解释为生产安全部署方案。

[使用说明](README.md) · [英文说明](README_EN.md) · [版本记录](CHANGELOG.md) · [来源说明](PROVENANCE.md)
