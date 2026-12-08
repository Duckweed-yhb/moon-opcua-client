# open62541 第三实现交叉验证（脚本就绪，本机未执行）

## 状态与口径

- **本机未执行**：当前机器无 `docker`、无 `cmake`、无 MSVC `cl`，pip 也没有 open62541
  包；以下 Dockerfile / compose / 启动脚本是**可复现材料**，尚未在本机构建或运行，
  **不构成任何已通过的互操作证据**。
- 本项目未参加 OPC Foundation 官方认证测试，不声称通过 CTT；open62541 仅作为后续
  第三套独立实现交叉验证对象，未出现在任何 Supported 条目的互操作证据中。
- 待工具链具备后，按本文件复跑；实跑结果与断言输出再记入 `CONFORMANCE.md` 附录，
  矩阵状态结论不因脚本就绪而改动。

## 固定来源

| 项 | 值 |
|---|---|
| 上游仓库 | https://github.com/open62541/open62541 |
| 固定 tag | `v1.3.19`（release：https://github.com/open62541/open62541/releases/tag/v1.3.19 ） |
| 许可证 | MPL-2.0 |
| 本地端点 | `opc.tcp://127.0.0.1:4842` |
| 安全策略 | `SecurityPolicy None` + `MessageSecurityMode None` + 匿名身份令牌 |

端口 4842 刻意避开本机既有 oracle：asyncua 1.1.8 用 4840，node-opcua 2.191.0 用 4841。

## 文件清单

- `docker/Dockerfile`：拉取 open62541 `v1.3.19`，关闭加密，编译示例服务器，监听 4842。
- `docker/docker-compose.yml`：把容器 4842 端口映射到 `127.0.0.1:4842`。
- `scripts/open62541/run_open62541_server.ps1`：前置检查 `docker`（`cmake`/`cl` 仅提示），
  然后 `docker compose up --build`；缺工具时明确报「未执行」并以退出码 2 退出。

## 构建与启动（Docker 路径）

```powershell
# 在仓库根目录
pwsh scripts/open62541/run_open62541_server.ps1
```

等价手动命令：

```bash
docker compose -f docker/docker-compose.yml up --build
```

容器内示例服务器首次构建后，需核对两点（当前未核对，留待实跑）：

1. 二进制路径：Dockerfile 入口在构建树内查找 `server` / `ua-server`；首次成功构建后
   确认实际选中的就是示例服务器可执行文件。
2. 节点集：示例服务器暴露的节点与本仓 `live_crosscheck` 断言的
   `Objects/Demo/Temperature`（Double，基线 23.5，可写回 25.75）是否一致；不一致时
   以 open62541 示例地址空间为准调整断言，或在镜像内补一个与 node-opcua oracle 对齐
   的最小节点集。

## 客户端指向

服务器就绪后，在另一终端用既有交叉检查示例连接 4842：

```bash
moon run examples/live_crosscheck --target native 127.0.0.1 4842
```

通过判据与 node-opcua 路径一致：Browse → Read 基线 → Write 25.75 → 回读 25.75 →
CloseSession，客户端输出 `Cross-check PASS`。

## 原生构建备选（本机不具备，仅备查）

不走 Docker 时需本机安装 cmake 与 C 工具链（Windows 为 MSVC `cl`）：

```bash
git clone --depth 1 --branch v1.3.19 https://github.com/open62541/open62541.git
cd open62541
cmake -Bbuild -DBUILD_EXAMPLES=ON -DUA_ENABLE_ENCRYPTION=OFF
cmake --build build -j"$(nproc)"
# 将示例服务器端点端口改为 4842 后启动（与 Dockerfile 内同一处修改）
```

## 证据边界

- open62541 在本仓所有文档中只出现在「未执行 / 后续里程碑」语境；`CONFORMANCE.md`
  第 4 节矩阵的 Supported 条目互操作证据只引用 asyncua 与 node-opcua 两套栈。
- 本轮不新增功能、不改公共 API、不改动矩阵任何条目的 Supported / Partial / Planned /
  Out of scope 结论。
