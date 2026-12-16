# 验收与申报材料自查

本文件按《MoonBit 黑客松大赛章程》逐条核对本仓库现状。九条验收要求原文取自章程
阶段三（`赛事规则与评审/章程/MoonBit 黑客松大赛章程.txt` 第 113–121 行），
申报材料八项内容原文取自同文件第 71–78 行，均原样照录、不改写。

取证基准：`moon-opcua-client` 0.10.1。2026-12-18 用仓库根脚本
`scripts/verify_acceptance.ps1` 一次跑完所有本机实测项，完整输出见本文件第四节与
`docs/evidence/2026-12-18-acceptance-script/verify_acceptance.log`。凡本文出现
「本机实测」取证值处，均以
`见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/）`
为准。本轮不修改 `2026-12/参赛材料/moon-opcua-client-项目申报书.md`。

## 一、阶段三验收九条

| 验收条款（章程原文） | 现状 | 证据 | 复跑命令（仓库根）→ exit / 实际输出首行 | 缺口 |
|---|---|---|---|---|
| 1. 项目以 MoonBit 为主要实现语言； | 满足 | 库本体位于 `uatcp/`、`securechannel/`、`uabinary/`、`services/`、`clientcore/`、`transport/`，除 Native TCP FFI 的 `transport/tcp_stub.c` 外全部为 MoonBit 源码；`moon.mod` 模块名 `Duckweed/moon-opcua-client`；`scripts/*.py`、`scripts/open62541/demo_server.c` 与 `scripts/node-opcua/*.mjs` 仅作受控测试对端与互操作编排，不随库发布 | `moon check --target native --deny-warn` → exit 0；见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/） | — |
| 2. GitHub 仓库公开可访问，提交记录清晰； | 满足 | 仓库 <https://github.com/Duckweed-yhb/moon-opcua-client> 公开；HEAD 实测 **161** 个连续有效提交；annotated tag `v0.10.1` 指向 0.10.1 发布提交（`main == tag`）；`git status --porcelain` 为空 | `git rev-list --count HEAD` → exit 0 / `161`；tag 解引用见脚本表 | — |
| 3. 源代码结构清晰，能够完成声明的核心功能； | 满足 | 包分层见 `README.md`「包结构」与 `README_EN.md`「Layout」；能力矩阵与限制见 `CONFORMANCE.md` §3–§7；封闭服务集合不含新服务；三套独立实现（asyncua、node-opcua、open62541）交叉验证，BrowseNext 多页在 open62541 oracle 上实测 | 四目标 check/test 见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/） | 过期游标仍仅单测与桩层覆盖（见 CONFORMANCE §4.5） |
| 4. 提供 README，说明项目目标、安装方式、使用方法和示例，并可复现； | 满足 | `README.md` / `README_EN.md`：安装锚点 `Duckweed/moon-opcua-client@0.10.1`、目标/用法/示例/复现步骤；`DELIVERY.md` 复现清单与版本声明 | `git ls-files README.md README_EN.md DELIVERY.md` → exit 0；锚点由 `scripts/check-release.ps1` 校验 | — |
| 5. 使用持续集成工具并且覆盖检查、构建、测试流程； | 满足 | `.github/workflows/ci.yml`：`protocol matrix`（Ubuntu/Windows fmt、四目标 check/build/test、handshake）、`release metadata`、`live-interop`、`open62541 third-implementation cross-check`（新增 `BrowseNext multi-page paging against open62541` step，日志 artifact `open62541-crosscheck-log`） | 本地 `scripts/check-release.ps1` 与四目标命令见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/）；最新已核实 run 见报告 | — |
| 6. 提供至少一个可运行示例或最小使用样例； | 满足 | `examples/handshake`、`examples/live_read`、`examples/live_subscription`、`examples/live_liveness`、`examples/live_silent_publish`、`examples/live_deadband`、`examples/live_browse_next`、`examples/live_crosscheck` 等 | `moon run examples/handshake --target native` → exit 0 / `=== moon-opcua-client · UA-TCP / SecureChannel handshake ===` | — |
| 7. 提供完整测试，覆盖核心功能路径； | 满足 | 四后端测试见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/）：Native **251/251**，JavaScript、Wasm、Wasm-GC 各 **247/247**，失败 0；新增 BrowsePaginator 安全失败 9 项白盒（CP 超限、空 CP 仍返回结果、无待续 CP、CP 截断；连续页同一 CP 视为合法） | `moon test --target native` → exit 0 / `Total tests: 251, passed: 251, failed: 0.` | 夹具/桩故障注入路径按 CONFORMANCE 记 Partial |
| 8. 发布到 mooncakes.io； | 满足 | 0.10.1 已发布；`scripts/check-release.ps1` exit 0；GitHub Release `v0.10.1`（body 取自 CHANGELOG 0.10.1 段） | `moon search Duckweed/moon-opcua-client --limit 1` 版本行 `Duckweed/moon-opcua-client@0.10.1` 与 `moon.mod` 一致；见脚本表 | — |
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
8. **GitHub 仓库链接，含有不少于 10 个有效 commits**：链接见第 7 行；HEAD 实测 161 个连续有效提交，无空提交/重复提交（见 scripts/verify_acceptance.ps1 本轮输出）。✅

## 三、口径说明

- **统一实测口径**：提交数、测试数、发布版本与脚本检查以 `scripts/verify_acceptance.ps1`
  的一次真实运行为准，完整输出在 `docs/evidence/2026-12-18-acceptance-script/`。
- **提交数与 tag**：`git rev-list --count HEAD` 实测 **161**；annotated tag `v0.10.1`
  指向本次 0.10.1 发布提交（即 HEAD），`main == tag`，`git status --porcelain` 为空。
- **测试数**：Native **251/251**，JavaScript/Wasm/Wasm-GC 各 **247/247**，失败 0。
- **mooncakes**：版本行 `Duckweed/moon-opcua-client@0.10.1` 与 `moon.mod` 一致。
- **BrowseNext 口径**：open62541 最小 oracle 原生分页提供 21 个引用（20 个子节点 + 1 个 `HasTypeDefinition`）/ maxReferencesPerNode=5
  的五页实测；连续页返回同一 CP 字节按规范视为合法（不透明句柄）；asyncua 分页为受控工具强制；过期游标仍仅单测与桩层覆盖，故 CONFORMANCE
  §4.5 BrowseNext 行记 **Partial**，不冒充全量互操作证据。
- **工程约定**：6 个 `pkg.generated.mbti` 由 `moon check` 生成，不手工编辑（CONFORMANCE §9）。

## 四、verify_acceptance.ps1 本轮完整输出

运行命令（仓库根）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify_acceptance.ps1
```

完整输出：

```text
STATUS | ITEM | ACTUAL | EXPECTED | COMMAND
PASS | worktree clean | empty | empty git status --porcelain | git status --porcelain
PASS | commit count | 161 | 161 | git rev-list --count HEAD
PASS | tag deref == HEAD | v0.10.1 == HEAD (release commit) | v0.10.1 -> HEAD or docs/scripts-only ahead | git rev-parse v0.10.1^{}; git rev-parse HEAD; git diff --name-only tag..HEAD
PASS | moon fmt --check | exit 0; Finished. moon: no work to do | exit 0 | moon fmt --check
PASS | moon check --target native --deny-warn | exit 0 | exit 0 | moon check --target native --deny-warn
PASS | moon check --target js --deny-warn | exit 0 | exit 0 | moon check --target js --deny-warn
PASS | moon check --target wasm --deny-warn | exit 0 | exit 0 | moon check --target wasm --deny-warn
PASS | moon check --target wasm-gc --deny-warn | exit 0 | exit 0 | moon check --target wasm-gc --deny-warn
PASS | moon test --target native count | Total tests: 251, passed: 251, failed: 0 | exit 0 | total=251 passed=251 failed=0 | moon test --target native
PASS | moon test --target js count | Total tests: 247, passed: 247, failed: 0 | exit 0 | total=247 passed=247 failed=0 | moon test --target js
PASS | moon test --target wasm count | Total tests: 247, passed: 247, failed: 0 | exit 0 | total=247 passed=247 failed=0 | moon test --target wasm
PASS | moon test --target wasm-gc count | Total tests: 247, passed: 247, failed: 0 | exit 0 | total=247 passed=247 failed=0 | moon test --target wasm-gc
PASS | scripts/check-release.ps1 | exit 0; release consistency OK: Duckweed/moon-opcua-client@0.10.1 [README.md, README_EN.md, DELIVERY.md, CONFORMANCE.md] | exit 0 and release consistency OK: Duckweed/moon-opcua-client@0.10.1 | powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\check-release.ps1
PASS | moon search version == moon.mod version | Duckweed/moon-opcua-client@0.10.1 | moon.mod=0.10.1 | exit 0 | Duckweed/moon-opcua-client@0.10.1 | moon search Duckweed/moon-opcua-client --limit 1
RESULT: PASS (14 checks)
```
