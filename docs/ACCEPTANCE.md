# 验收与申报材料自查

本文件按《MoonBit 黑客松大赛章程》逐条核对本仓库现状。九条验收要求原文取自章程
阶段三（`赛事规则与评审/章程/MoonBit 黑客松大赛章程.txt` 第 113–121 行），
申报材料八项内容原文取自同文件第 71–78 行，均原样照录、不改写。

取证基准：`moon-opcua-client` 0.9.0。2026-12-18 用仓库根脚本
`scripts/verify_acceptance.ps1` 一次跑完所有本机实测项，完整输出见本文件第四节与
`docs/evidence/2026-12-18-acceptance-script/verify_acceptance.log`。
凡本文出现「本机实测」取证值处，均以
`见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/）`
为准。本轮不修改 `2026-12/参赛材料/moon-opcua-client-项目申报书.md`。

## 一、阶段三验收九条

| 验收条款（章程原文） | 现状 | 证据 | 复跑命令（仓库根）→ exit / 实际输出首行 | 缺口 |
|---|---|---|---|---|
| 1. 项目以 MoonBit 为主要实现语言； | 满足 | 库本体位于 `uatcp/`、`securechannel/`、`uabinary/`、`services/`、`clientcore/`、`transport/`，除 Native TCP FFI 的 `transport/tcp_stub.c` 外全部为 MoonBit 源码；`moon.mod` 模块名 `Duckweed/moon-opcua-client`；`scripts/*.py` 与 `scripts/node-opcua/*.mjs` 仅作受控测试对端与互操作编排，不随库发布；来源边界见 `PROVENANCE.md` | `moon check --target native --deny-warn` → exit 0；四目标 check 均 exit 0，见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/） | — |
| 2. GitHub 仓库公开可访问，提交记录清晰； | 满足 | 仓库 <https://github.com/Duckweed-yhb/moon-opcua-client> 公开；HEAD 实测 **159** 个连续有效提交（见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/））；annotated tag `v0.9.0` 解引用为发布提交 `8f393f95ec11d5886e077debbc697beecd1fdc1a`；HEAD 相对该发布提交仅追加验收脚本/文档/证据提交；`git status --porcelain` 为空 | `git rev-list --count HEAD` → exit 0 / `159`；`git rev-parse v0.9.0^{}` → exit 0 / `8f393f95ec11d5886e077debbc697beecd1fdc1a`；工作区状态与 tag 关系见脚本表 | — |
| 3. 源代码结构清晰，能够完成声明的核心功能； | 满足 | 包分层见 `README.md`「包结构」与 `README_EN.md`「Layout」；能力矩阵、限制与证据入口见 `CONFORMANCE.md` §3–§7；封闭服务集合为 OpenSecureChannel、Create/Activate/CloseSession、Browse/BrowseNext、Read/Write、CreateSubscription/CreateMonitoredItems/Publish/DeleteSubscriptions；三套独立实现（asyncua 1.1.8、node-opcua 2.191.0、open62541 v1.3.19）交叉验证 | `moon check --target native --deny-warn` → exit 0；四目标 check/test 见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/） | 声明范围外能力见 `CONFORMANCE.md` §9（明确永久非目标，不是未完成项） |
| 4. 提供 README，说明项目目标、安装方式、使用方法和示例，并可复现； | 满足 | `README.md` / `README_EN.md`：项目目标与终态边界、`moon add Duckweed/moon-opcua-client@0.9.0` 安装方式、受控服务器与示例命令、复现步骤、开发与测试命令；`DELIVERY.md` 给出完整复现清单与当前版本声明 | `git ls-files README.md README_EN.md DELIVERY.md` → exit 0；版本锚点一致性由 `scripts/check-release.ps1` 检查（见脚本表） | — |
| 5. 使用持续集成工具并且覆盖检查、构建、测试流程； | 满足 | `.github/workflows/ci.yml`：`protocol matrix`（Ubuntu + Windows：`moon fmt --check`、四目标 `moon check --deny-warn`、四目标构建、四目标测试、`examples/handshake`）、`release metadata`（`scripts/check-release.ps1`）、`live-interop`（受控服务器真实链路 + 纯静默 Publish + DataChangeFilter 绝对死区 + UA-TCP 桩场景）、`open62541 third-implementation cross-check`。最新 CI run `#88`（id `49719174847`）@ `8f393f9` 五个作业 success：`protocol matrix (ubuntu-latest)`、`protocol matrix (windows-2022)`、`release metadata`、`open62541 third-implementation cross-check (ubuntu-latest)`、`live OPC UA read/write, reconnect, replay, bad-code, liveness and subscription lifecycle (ubuntu-latest)` | 本地 release 检查见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/）：`scripts/check-release.ps1` exit 0 / `release consistency OK: Duckweed/moon-opcua-client@0.9.0 [README.md, README_EN.md, DELIVERY.md, CONFORMANCE.md]` | — |
| 6. 提供至少一个可运行示例或最小使用样例； | 满足 | `examples/handshake`（无 socket 握手时间线），以及 `examples/live_read`、`examples/live_subscription`、`examples/live_liveness`、`examples/live_silent_publish`、`examples/live_deadband`、`examples/live_crosscheck` 等可运行示例；CI 实际运行其中多条 | `moon run examples/handshake --target native` → exit 0 / `=== moon-opcua-client · UA-TCP / SecureChannel handshake ===` | — |
| 7. 提供完整测试，覆盖核心功能路径； | 满足 | 四后端测试见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/）：Native **242/242**，JavaScript、Wasm、Wasm-GC 各 **238/238**，失败 0；`*_wbtest.mbt` 白盒测试与 `*_test.mbt` 黑盒测试覆盖编解码、状态机、队列、重连、订阅、DataChangeFilter 与 Publish 沉默路径；CI 的 `Test native / JavaScript / Wasm / Wasm-GC` step 逐后端执行 | `moon test --target native` → exit 0 / `Total tests: 242, passed: 242, failed: 0.`；四后端计数由脚本从输出解析比对，见完整输出 | 依赖 UA-TCP 桩或受控夹具的故障注入路径按 `CONFORMANCE.md` 标注 Partial / 限制，不冒充真实常规服务器行为 |
| 8. 发布到 mooncakes.io； | 满足 | 0.9.0 已发布；`moon.mod` version、`CHANGELOG.md` 最新段、README/DELIVERY/CONFORMANCE 锚点由 `scripts/check-release.ps1` 强制一致；发布包经 `moon publish` 校验（`Server status: 200 OK`，打包 zip 解压后 `moon check` 通过）；GitHub Release 已创建：<https://github.com/Duckweed-yhb/moon-opcua-client/releases/tag/v0.9.0>（发布 body 取自 `CHANGELOG.md` 0.9.0 段，1806 字符） | `moon search Duckweed/moon-opcua-client --limit 1` → exit 0 / 版本行 `Duckweed/moon-opcua-client@0.9.0`，与 `moon.mod` version 一致；见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/） | — |
| 9. 采用 OSI 认可的开源许可证；如参考或移植其他开源项目，应符合原项目许可证要求。 | 满足 | `LICENSE` 为 MIT（SPDX 标识 `MIT`），`moon.mod` 中 `license = "MIT"`；`PROVENANCE.md` 载明：本库无第三方源码移植（`uabinary` 通过依赖 `oilleelssq-wq/moonua@0.3.0`，Apache-2.0，保留其许可；`transport/tcp_stub.c` 改编自作者本人 `Duckweed-yhb/moon-mqtt` 的 Native 传输并保留本项目 MIT 许可）；asyncua、node-opcua、open62541、Eclipse Milo 仅作互操作对端/行为参考，未复制源码 | `git show HEAD:LICENSE` → exit 0 / `MIT License` | — |

## 二、申报材料八项内容自查

对照 `2026-12/参赛材料/moon-opcua-client-项目申报书.md`（本轮未改动，以下为对照结果）：

1. **项目名称**：已写「moon-opcua-client——MoonBit 原生 OPC UA 受控设备接入客户端」（申报书第 3 行）。✅
2. **项目简介**：已写（申报书第 10–14 行），与 `README.md` 一致。✅
3. **项目方向，通用性说明**：已写「工具库——通用协议库与可复用基础组件」（第 4 行、第 10–14 行）。✅
4. **至少 3 个完整的预期使用场景**：已写 3 条（受控测试网读写、边缘采集器/协议网关基础库、协议联调与回归基线，第 16–20 行）。✅
5. **拟实现的核心功能**：已写（第 22–28 行），与 `CONFORMANCE.md` §3–§5 的封闭范围一致。✅
6. **是否为原创项目、移植项目或参考已有开源项目**：已写明原创项目、非移植项目，复用依赖与自研边界见 `PROVENANCE.md`（第 5 行、第 24 行）。✅
7. **如为移植项目，需说明参考项目名称、来源链接和许可证**：不适用（非移植项目）；已额外说明唯一依赖 `oilleelssq-wq/moonua@0.3.0`（Apache-2.0）的复用边界与生态关系（第 5、24 行与 `PROVENANCE.md`）。✅
8. **GitHub 仓库链接，含有不少于 10 个有效 commits，不得通过无意义拆分、空提交或重复提交满足次数要求**：链接见申报书第 7 行；HEAD 实测 159 个连续有效提交，均由本人提交，无空提交或重复提交（见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/））。✅

## 三、口径说明

- **统一实测口径**：本节的提交数、测试数、发布版本与 CI 记录均以仓库根
  `scripts/verify_acceptance.ps1` 的一次真实运行为准；本轮完整输出在
  `docs/evidence/2026-12-18-acceptance-script/`。
- **提交数**：`git rev-list --count HEAD` 实测 **159**（A 交付提交在 0.9.0 的 158 提交之后 +1），
  `git status --porcelain` 为空。
- **tag 与 main 的口径（明确声明）**：annotated tag `v0.9.0` 指向 0.9.0 发布提交
  `8f393f95ec11d5886e077debbc697beecd1fdc1a`（第 158 个提交）；其后 HEAD（第 159 个提交）
  **仅新增验收脚本、验收证据与本文件更新**，不含库源码、测试、示例或 CI 配置变更。
  因此本轮 `main` 比 tag `v0.9.0` 领先 1 个文档/脚本提交；`scripts/verify_acceptance.ps1`
  校验 tag 解引用等于发布提交常量且 HEAD 相对 tag 的差异仅限
  `docs/` 与 `scripts/verify_acceptance.ps1`。
- **CI run**：最新为 run `#88`（id `49719174847`）@ `8f393f95ec11d5886e077debbc697beecd1fdc1a`，
  五个作业全部 success（作业名见第 5 条）；更早的 `#86 @ a2d88a7`、`#87 @ bea145a`
  作为历史记录保留在 `CONFORMANCE.md` 附录。
- **测试数**：见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/）：
  Native **242/242**、JavaScript/Wasm/Wasm-GC 各 **238/238**，失败 0。
- **mooncakes 实测**：`moon search Duckweed/moon-opcua-client --limit 1` 的版本行
  `Duckweed/moon-opcua-client@0.9.0` 与 `moon.mod` version 一致（下载数为时点值）；
  见 scripts/verify_acceptance.ps1（本轮输出在 docs/evidence/2026-12-18-acceptance-script/）。
- **工程约定**：仓库保留 6 个 `pkg.generated.mbti` 生成接口文件（见 `CONFORMANCE.md` §9 记录），
  由 `moon check` 生成，不手工编辑。

## 四、verify_acceptance.ps1 本轮完整输出

运行命令（仓库根）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify_acceptance.ps1
```

完整输出：

```text
STATUS | ITEM | ACTUAL | EXPECTED | COMMAND
PASS | worktree clean | empty | empty git status --porcelain | git status --porcelain
PASS | commit count | 159 | 159 | git rev-list --count HEAD
PASS | tag deref == HEAD | 8f393f95ec11d5886e077debbc697beecd1fdc1a; HEAD ahead of tag by docs/scripts-only commit(s) | v0.9.0 -> 8f393f95ec11d5886e077debbc697beecd1fdc1a; HEAD == tag or docs/scripts-only ahead | git rev-parse v0.9.0^{}; git rev-parse HEAD; git diff --name-only tag..HEAD
PASS | moon fmt --check | exit 0; Finished. moon: no work to do | exit 0 | moon fmt --check
PASS | moon check --target native --deny-warn | exit 0 | exit 0 | moon check --target native --deny-warn
PASS | moon check --target js --deny-warn | exit 0 | exit 0 | moon check --target js --deny-warn
PASS | moon check --target wasm --deny-warn | exit 0 | exit 0 | moon check --target wasm --deny-warn
PASS | moon check --target wasm-gc --deny-warn | exit 0 | exit 0 | moon check --target wasm-gc --deny-warn
PASS | moon test --target native count | Total tests: 242, passed: 242, failed: 0 | exit 0 | total=242 passed=242 failed=0 | moon test --target native
PASS | moon test --target js count | Total tests: 238, passed: 238, failed: 0 | exit 0 | total=238 passed=238 failed=0 | moon test --target js
PASS | moon test --target wasm count | Total tests: 238, passed: 238, failed: 0 | exit 0 | total=238 passed=238 failed=0 | moon test --target wasm
PASS | moon test --target wasm-gc count | Total tests: 238, passed: 238, failed: 0 | exit 0 | total=238 passed=238 failed=0 | moon test --target wasm-gc
PASS | scripts/check-release.ps1 | exit 0; release consistency OK: Duckweed/moon-opcua-client@0.9.0 [README.md, README_EN.md, DELIVERY.md, CONFORMANCE.md] | exit 0 and release consistency OK: Duckweed/moon-opcua-client@0.9.0 | powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\check-release.ps1
PASS | moon search version == moon.mod version | Duckweed/moon-opcua-client@0.9.0 | moon.mod=0.9.0 | exit 0 | Duckweed/moon-opcua-client@0.9.0 | moon search Duckweed/moon-opcua-client --limit 1
RESULT: PASS (14 checks)
```
