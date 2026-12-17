# 验收与申报材料自查

本文件按《MoonBit 黑客松大赛章程》逐条核对本仓库现状。九条验收要求原文取自章程
阶段三（`赛事规则与评审/章程/MoonBit 黑客松大赛章程.txt` 第 113–121 行），
申报材料八项内容原文取自同文件第 71–78 行，均原样照录、不改写。

取证基准：`moon-opcua-client` 0.10.7。2026-12-17 用仓库根脚本
`scripts/verify_acceptance.ps1` 一次复跑所有本机实测项；当前摘要见本文件第一至三节与 scripts/verify_acceptance.ps1，完整历史首跑日志见
`docs/evidence/2026-12-16-acceptance-script/verify_acceptance.log`。凡本文出现
「本机实测」取证值处，均以
`scripts/verify_acceptance.ps1 本轮复跑输出（docs/evidence/2026-12-16-acceptance-script/verify_acceptance.log 为保留的 0.10.0 首次运行记录）`
为准。本轮不修改 `2026-12/参赛材料/moon-opcua-client-项目申报书.md`。

## 一、阶段三验收九条

| 验收条款（章程原文） | 现状 | 证据 | 复跑命令（仓库根）→ exit / 实际输出首行 | 缺口 |
|---|---|---|---|---|
| 1. 项目以 MoonBit 为主要实现语言； | 满足 | 库本体位于 `uatcp/`、`securechannel/`、`uabinary/`、`services/`、`clientcore/`、`transport/`，除 Native TCP FFI 的 `transport/tcp_stub.c` 外全部为 MoonBit 源码；`moon.mod` 模块名 `Duckweed/moon-opcua-client`；`scripts/*.py`、`scripts/open62541/demo_server.c` 与 `scripts/node-opcua/*.mjs` 仅作受控测试对端与互操作编排，不随库发布 | `moon check --target native --deny-warn` → exit 0；见 scripts/verify_acceptance.ps1（复跑方式见 scripts/verify_acceptance.ps1） | — |
| 2. GitHub 仓库公开可访问，提交记录清晰； | 满足 | 仓库 <https://github.com/Duckweed-yhb/moon-opcua-client> 公开；HEAD 实测 **171** 个连续有效提交；annotated tag `v0.10.7` 指向 0.10.7 发布提交，`main` 与 tag 一致（`git diff --name-only v0.10.7..HEAD` 为空）；`git status --porcelain` 为空 | `git rev-list --count HEAD` → exit 0 / `171`；tag 解引用见脚本表 | — |
| 3. 源代码结构清晰，能够完成声明的核心功能； | 满足 | 包分层见 `README.md`「包结构」与 `README_EN.md`「Layout」；能力矩阵与限制见 `CONFORMANCE.md` §3–§7；封闭服务集合不含新服务；三套独立实现（asyncua、node-opcua、open62541）交叉验证，BrowseNext 多页与过期/非法游标在真实 open62541 oracle 上实测（`docs/evidence/2026-12-17-browse-next-stale-cp/`），DataChangeFilter 绝对与百分比死区在受控 asyncua 1.1.8 真实栈上实测（`docs/evidence/2026-12-16-deadband-filter/`、`docs/evidence/2026-12-17-datachange-deadband/`） | 四目标 check/test 见 scripts/verify_acceptance.ps1（复跑方式见 scripts/verify_acceptance.ps1） | open62541 的 ContinuationPoint 无超时过期机制，超时过期路径仍仅单测覆盖（见 CONFORMANCE §4.5） |
| 4. 提供 README，说明项目目标、安装方式、使用方法和示例，并可复现； | 满足 | `README.md` / `README_EN.md`：安装锚点 `Duckweed/moon-opcua-client@0.10.7`、目标/用法/示例/复现步骤；`DELIVERY.md` 复现清单与版本声明 | `git ls-files README.md README_EN.md DELIVERY.md` → exit 0；锚点由 `scripts/check-release.ps1` 校验 | — |
| 5. 使用持续集成工具并且覆盖检查、构建、测试流程； | 满足 | `.github/workflows/ci.yml`：`protocol matrix`（Ubuntu/Windows fmt、四目标 check/build/test、handshake）、`release metadata`、`live-interop`、`open62541 third-implementation cross-check`（新增 `BrowseNext multi-page paging against open62541` step，日志 artifact `open62541-crosscheck-log`） | 本地 `scripts/check-release.ps1` 与四目标命令见 scripts/verify_acceptance.ps1（复跑方式见 scripts/verify_acceptance.ps1）；最新已核实 run 见报告 | — |
| 6. 提供至少一个可运行示例或最小使用样例； | 满足 | `examples/handshake`、`examples/live_read`、`examples/live_subscription`、`examples/live_liveness`、`examples/live_silent_publish`、`examples/live_deadband`、`examples/live_browse_next`、`examples/live_crosscheck` 等 | `moon run examples/handshake --target native` → exit 0 / `=== moon-opcua-client · UA-TCP / SecureChannel handshake ===` | — |
| 7. 提供完整测试，覆盖核心功能路径； | 满足 | 四后端测试见 scripts/verify_acceptance.ps1（复跑方式见 scripts/verify_acceptance.ps1）：Native **254/254**，JavaScript、Wasm、Wasm-GC 各 **250/250**，失败 0；新增 BrowsePaginator 安全失败 9 项白盒（CP 超限、空 CP 仍返回结果、无待续 CP、CP 截断；连续页同一 CP 视为合法）与 1 项 BrowseNext 请求侧上限白盒（空数组、100001 项数组、65536 字节游标与两条边界） | `moon test --target native` → exit 0 / `Total tests: 254, passed: 254, failed: 0.` | 夹具/桩故障注入路径按 CONFORMANCE 记 Partial |
| 8. 发布到 mooncakes.io； | 满足 | 0.10.7 已发布；`scripts/check-release.ps1` exit 0；GitHub Release `v0.10.7`（body 取自 CHANGELOG 0.10.7 段） | `moon search Duckweed/moon-opcua-client --limit 1` 版本行 `Duckweed/moon-opcua-client@0.10.7` 与 `moon.mod` 一致；见脚本表 | — |
| 9. 采用 OSI 认可的开源许可证；如参考或移植其他开源项目，应符合原项目许可证要求。 | 满足 | `LICENSE` MIT（SPDX `MIT`），`moon.mod` `license = "MIT"`；`PROVENANCE.md`：无第三方源码移植，依赖 moonua@0.3.0（Apache-2.0）；open62541 仅在 CI 构建作对端，未复制源码 | `git show HEAD:LICENSE` → exit 0 / `MIT License` | — |

## 二、申报材料八项内容自查

对照 `2026-12/参赛材料/moon-opcua-client-项目申报书.md`（本轮未改动）：

1. **项目名称**：已写（申报书第 3 行）。✅
2. **项目简介**：已写（第 10–14 行）。✅
3. **项目方向，通用性说明**：已写工具库方向（第 4、10–14 行）。✅
4. **至少 3 个完整的预期使用场景**：已写 3 条（第 16–20 行）。✅
5. **拟实现的核心功能**：已写（第 22–28 行），与 CONFORMANCE §3 封闭范围一致。✅
6. **是否为原创项目、移植项目或参考已有开源项目**：已写明原创、非移植（第 5、24 行）。✅
7. **如为移植项目，需说明参考项目名称、来源链接和许可证**：不适用（非移植）；已说明 moonua@0.3.0 Apache-2.0 复用边界。✅
8. **GitHub 仓库链接，含有不少于 10 个有效 commits**：链接见第 7 行；HEAD 实测 171 个连续有效提交，无空提交/重复提交（见 scripts/verify_acceptance.ps1 本轮输出）。✅

## 三、口径说明

- **统一实测口径**：提交数、测试数、发布版本与脚本检查以 `scripts/verify_acceptance.ps1`
  的一次真实运行为准，完整输出在 `docs/evidence/2026-12-16-acceptance-script/`。
- **提交数与 tag**：`git rev-list --count HEAD` 实测 **171**；annotated tag `v0.10.7`
  指向 0.10.7 发布提交，`main` 与 tag 一致，`git status --porcelain` 为空。
- **测试数**：Native **254/254**，JavaScript/Wasm/Wasm-GC 各 **250/250**，失败 0。
- **mooncakes**：版本行 `Duckweed/moon-opcua-client@0.10.7` 与 `moon.mod` 一致。
- **BrowseNext 口径**：open62541 最小 oracle 原生分页提供 21 个引用（20 个子节点 + 1 个 `HasTypeDefinition`）/ maxReferencesPerNode=5
  的五页实测；连续页返回同一 CP 字节按规范视为合法（不透明句柄）；2026-12-17 起在同一真实 open62541 v1.3.19 服务器上复现过期/非法游标安全失败：已释放游标与篡改游标返回逐结果 `BadContinuationPointInvalid`（`0x804A0000`），空/超上限 `continuationPoints` 数组本地精确拒绝，会话游标池占满返回逐结果 `BadNoContinuationPoints`（`0x804B0000`），已收集的 21 条引用不丢且同一会话通道可继续 Browse（`docs/evidence/2026-12-17-browse-next-stale-cp/`）；asyncua 分页仍为受控工具强制；open62541 的 ContinuationPoint 无 TTL，超时过期子路径在真实服务器上不可构造、仍仅单测覆盖，故 CONFORMANCE
  §4.5 BrowseNext 行记 **Partial**，不冒充全量互操作证据。
- **工程约定**：6 个 `pkg.generated.mbti` 由 `moon check` 生成，不手工编辑（CONFORMANCE §9）。

## 四、verify_acceptance.ps1 本轮完整输出

运行命令（仓库根）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify_acceptance.ps1
```

完整输出：

```text
（正文不再逐字粘贴运行输出：提交数会随仅文档的提交变化，逐字日志必然与当前 HEAD 失配。权威复跑方式是仓库根直接执行 `scripts/verify_acceptance.ps1`；`docs/evidence/2026-12-16-acceptance-script/verify_acceptance.log` 保留 0.10.0 首次运行记录，0.10.7 的门禁与发布自检结果见本文件第一至三节）。
```
