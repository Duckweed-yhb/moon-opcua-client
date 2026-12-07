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
python scripts/run_test_server.py
# 另一终端：
moon run examples/live_read --target native
```

Native 当前为 66/66，其余三个后端为 65/65。`live_read` 已使用 asyncua 1.1.8
受控服务器验证真实 TCP、SecureChannel、Session、Browse 节点发现和 Read。

仓库当前版本已准备为 `0.2.0`；在 Mooncakes 发布完成前，上面的 `0.1.0`
安装命令仍只代表已公开的协议核心版本。发布后应执行
`moon view Duckweed/moon-opcua-client@0.2.0` 核验索引和公开 API。

## 当前交付边界

- 已交付：Native TCP、CreateSessionResponse、匿名会话激活、真实服务器节点读取，以及协议和状态机核心。
- 尚未交付：Browse continuation point 续传、Write、Subscription、加密安全策略、重连和生产级超时控制。
- `SecurityPolicy None` 只用于协议开发与测试，不应被解释为生产安全部署方案。

[使用说明](README.md) · [英文说明](README_EN.md) · [版本记录](CHANGELOG.md) · [来源说明](PROVENANCE.md)
