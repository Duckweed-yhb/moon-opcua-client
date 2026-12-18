# open62541 第三实现交叉验证（已在公开 CI 实跑通过）

## 状态与口径

- **已执行并通过**：GitHub Actions 作业 `open62541 third-implementation cross-check (ubuntu-latest)`
  在 ubuntu runner 上从源码构建 open62541 `v1.3.19`，启动最小 oracle，
  由 `examples/live_crosscheck` 跑通 Browse → Read → Write → 回读 → CloseSession；2026-12-18 起同一示例在该真实服务器上另外跑通同一 `ReadRequest` 批量读取 3 节点与 `CreateSubscription → CreateMonitoredItems → 写值触发 DataChange → DeleteMonitoredItems → DeleteSubscriptions` 订阅闭环，逐行输出 `[crosscheck-sub]` 断言（证据 `docs/evidence/2026-12-18-open62541-subscription/`）。
  首次全绿：run [`48308550400`](https://github.com/Duckweed-yhb/moon-opcua-client/actions/runs/48308550400)
  @ `e4fe801`，五个断言全部命中，日志作为 artifact `open62541-crosscheck-log` 上传。
- **本机已构建（2026-12-17）**：开发机此前无 `cmake`；2026-12-17 起用 VS 2022 BuildTools 的
  `cl.exe`（MSVC 19.44.35229）与便携 CMake 3.31.6 在 ASCII 工作目录 `C:\o62541work` 从同 tag
  `v1.3.19` 源码构建 amalgamation，并启动同一个 `demo_server.c`（仓库路径含非 ASCII 字符时
  MSVC `link.exe` 写 PDB 报 `LNK1201`，所以换 ASCII 目录）。证据见
  `docs/evidence/2026-12-17-browse-next-stale-cp/`；2026-12-18 在同一 `C:\o62541work` 用同一 MSVC 工具链重新编译扩展后的 `demo_server.c` 并运行订阅/批量 Read 证据（`docs/evidence/2026-12-18-open62541-subscription/`）；上面的 CI 证据仍来自公开 CI，任何人都可按同一脚本复跑。
- 本项目未参加 OPC Foundation 官方认证测试，不声称通过 CTT。

## 固定来源

| 项 | 值 |
|---|---|
| 上游仓库 | https://github.com/open62541/open62541 |
| 固定 tag | `v1.3.19`（release：https://github.com/open62541/open62541/releases/tag/v1.3.19 ） |
| 许可证 | MPL-2.0 |
| 本地端点 | `opc.tcp://127.0.0.1:4842` |
| 安全策略 | `SecurityPolicy None` + `MessageSecurityMode None` + 匿名身份令牌 |

端口 4842 刻意避开既有 oracle：asyncua 1.1.8 用 4840，node-opcua 2.191.0 用 4841。

## 两条路径

### 1. 源码构建（CI 走这条，已验证）

```bash
# 只构建，不启动；CI 与本机共用同一脚本
OPEN62541_BUILD_ONLY=1 bash scripts/open62541/build_and_run.sh
# 构建并前台启动
bash scripts/open62541/build_and_run.sh
```

脚本要点：

- `git clone --depth 1 --branch v1.3.19 --recurse-submodules --shallow-submodules`。
  **子模块必须拉**：`UA_NAMESPACE_ZERO=FULL` 需要 `deps/ua-nodeset/Schema/Opc.Ua.NodeSet2.xml`，
  缺子模块时 CMake 在 `CMakeLists.txt:1210` 直接报错。
- 用 amalgamation 构建（`-DUA_ENABLE_AMALGAMATION=ON -DUA_ENABLE_ENCRYPTION=OFF
  -DUA_NAMESPACE_ZERO=FULL -DUA_BUILD_EXAMPLES=OFF`），再
  `gcc demo_server.c build/open62541.c -Ibuild -lpthread`。
- `scripts/open62541/demo_server.c` 是本仓自写的最小 oracle，**不是** open62541 自带示例服务器：
  `UA_ServerConfig_setMinimal(config, 4842, NULL)`，命名空间
  `urn:moonbit:moon-opcua-client:test`，Objects 下 Organizes 挂 `Demo`，
  `Demo` 下 HasComponent 挂 `Demo.Temperature`（Double，基线 23.5，READ|WRITE，SCALAR）、
  `Demo.Pressure`（Double 101.3，只读）与 `Demo.Humidity`（Double 45.0，只读），
  与 node-opcua oracle 的节点集对齐。就绪时打印 `open62541 oracle ready: ...`（含 pressure/humidity 与 paging）。

### 2. Docker（备用，仍未实跑）

```powershell
pwsh scripts/open62541/run_open62541_server.ps1
```

`docker/Dockerfile` 与 `docker/docker-compose.yml` 编译的是 open62541 **自带示例服务器**，
其地址空间不含 `Objects/Demo/Temperature`，与本仓断言不一致。这条路径保留为备查材料，
**未执行、不构成证据**；要用它必须先按 `demo_server.c` 的节点集改造镜像入口。

## 客户端指向

```bash
moon run examples/live_crosscheck --target native 127.0.0.1 4842
```

注意参数直接跟在示例路径后，**没有 `--` 分隔符**。通过判据与 node-opcua 路径一致：
Browse → Read 基线 23.5 → Write 25.75 → 回读 25.75 → CloseSession，输出 `Cross-check PASS`；
0.10.9 起同一示例再断言 7 条 `[crosscheck-sub]` 行：同一 `ReadRequest` 批量读取 3 节点
（25.75/101.3/45.0）、CreateSubscription、CreateMonitoredItems、写值 26.25 触发 DataChange、
Publish DataChange（client_handle=1 value=26.25）、DeleteMonitoredItems、DeleteSubscriptions。
CI 的 `Cross-check Browse / Read / Write / read-back / close against open62541` step 已把这 7 条加入逐行 grep。

## 这条路径挖出的四个真实缺陷

第三套独立实现的价值不在于再跑一遍同样的断言，而在于它发了另外两栈不发的东西。
以下四条都是 asyncua 与 node-opcua 互操作时**从未暴露**的客户端缺陷，已逐条修复并补回归测试：

| 现象 | 真因 | 修复 |
|---|---|---|
| `non-empty StringTable is not implemented` | ResponseHeader 解码器把非空 StringTable 判为未实现 | 增加 `string_table` 字段，编解码对称，上限 4096 |
| `response StringTable exceeds the decode cap` | open62541 把 StringTable 编成 **null 数组**（长度 -1），上限比较先行把 `0xFFFFFFFF` 当超大计数 | null 视为无 locale，上限检查后置 |
| `ServiceFault service_result=0x80230000`（Bad_InvalidTimestamp） | RequestHeader.timestamp 写死 0，即 1601 年 | 新增 UA DateTime 换算与 `wall_clock_ms`，Session 三个入口支持注入时间戳 |
| `ServiceFault service_result=0x80200000`（Bad_IdentityTokenInvalid） | policyId 写死 `"anonymous"`，各实现命名不同 | 解析 EndpointDescription 里 Anonymous 策略的 PolicyId 并回传 |

另外顺带修正两处与 open62541 无关但同属健壮性的问题：服务解码统一接受 null 数组；
`transport::now_ms` 在 Windows 返回墙钟、POSIX 返回单调钟的语义不一致。

## 证据边界

- `CONFORMANCE.md` 第 4 节矩阵的 Supported 条目，其互操作证据现在可引用三套栈。
- open62541 源码未被复制进本仓库；构建在 CI 临时目录进行。
- A 中止块尝试（2026-12-18）：固定 open62541 v1.3.19 源码只在入站解析 `UA_CHUNKTYPE_ABORT`
  （`src/ua_securechannel.c:784`），出站错误路径是 `ERR+FINAL`（`src/ua_connection.c:42`）或
  `MSG` ServiceFault 终块（`src/server/ua_server_binary.c:43-60`），无出站 A 路径；
  不可构造，未手工拼字节，CONFORMANCE §4.2 保持 Partial。记录见
  `docs/evidence/2026-12-18-open62541-subscription/04-abort-probe.log`。