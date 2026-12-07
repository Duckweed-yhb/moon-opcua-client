# 发布与验证

## 安装

```sh
moon add Duckweed/moon-opcua-client@0.2.0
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

Native 当前为 87/87，其余三个后端为 86/86。`live_read` 已使用 asyncua 1.1.8
受控服务器验证真实 TCP、SecureChannel、Session、分页 Browse/BrowseNext、
节点读取、回写与再次读取校验、主动关闭。

仓库当前版本为 `0.2.0`，已于 2026-12-07 发布到 Mooncakes；上面的安装命令对应
该版本。可用 `moon view Duckweed/moon-opcua-client@0.2.0` 核对索引与公开 API。

## 当前交付边界

- 已交付：Native TCP、CreateSessionResponse、匿名会话激活、分页 Browse/BrowseNext、
  Read、Write 最小闭环，以及协议和状态机核心；传输超时与中途关闭区分、释放游标
  响应校验。
- 尚未交付：Subscription、响应 RequestHandle 关联校验、Read 时间戳/诊断数组、
  加密/签名/证书安全策略、断线重连、连接阶段超时。
- `SecurityPolicy None` 只用于协议开发与测试，不应被解释为生产安全部署方案。

[使用说明](README.md) · [英文说明](README_EN.md) · [版本记录](CHANGELOG.md) · [来源说明](PROVENANCE.md)
