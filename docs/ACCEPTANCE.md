# 验收与申报材料自查

本文件按《MoonBit 黑客松大赛章程》逐条核对本仓库现状。九条验收要求原文取自章程
阶段三（`赛事规则与评审/章程/MoonBit 黑客松大赛章程.txt` 第 113–121 行），
申报材料八项内容原文取自同文件第 71–78 行，均原样照录、不改写。

取证基准：`moon-opcua-client` 0.8.0。取证日期：**2026-12-15 / 2026-12-16**，
并于 **2026-12-17** 在仓库根逐条复跑全部证据（原始输出见
`docs/evidence/2026-12-17-acceptance-rerun/`：`01-repo.log`、`02-gates.log`、
`03-registry.log`、`04-ci.log`）。本轮不修改
`2026-12/参赛材料/moon-opcua-client-项目申报书.md`（已提交的申报材料原件）。

## 一、阶段三验收九条

| 验收条款（章程原文） | 现状 | 证据 | 复跑命令（仓库根）→ exit / 实际输出首行 | 缺口 |
|---|---|---|---|---|
| 1. 项目以 MoonBit 为主要实现语言； | 满足 | 库本体位于 `uatcp/`、`securechannel/`、`uabinary/`、`services/`、`clientcore/`、`transport/`，除 Native TCP FFI 的 `transport/tcp_stub.c` 外全部为 MoonBit 源码；`moon.mod` 模块名 `Duckweed/moon-opcua-client`；`scripts/*.py` 与 `scripts/node-opcua/*.mjs` 仅作受控测试对端与互操作编排，不随库发布；来源边界见 `PROVENANCE.md` | `moon check --target native --deny-warn` → exit 0 / `Finished. moon: no work to do` | — |
| 2. GitHub 仓库公开可访问，提交记录清晰； | 满足 | 仓库 <https://github.com/Duckweed-yhb/moon-opcua-client> 公开；2026-12-17 在 HEAD `bea145a` 复跑 `git rev-list --count HEAD` 实测 **156** 个连续有效提交，无空提交、无无意义拆分；annotated tag `v0.8.0` 解引用为发布提交 `a2d88a7534039b1da0bd8caaec11b2be28a47bd1`；`git status --short` 为空；`git tag` 有 `v0.7.9`、`v0.8.0` 等版本锚点 | `git rev-list --count HEAD` → exit 0 / `156`；`git rev-parse v0.8.0^{}` → exit 0 / `a2d88a7534039b1da0bd8caaec11b2be28a47bd1` | — |
| 3. 源代码结构清晰，能够完成声明的核心功能； | 满足 | 包分层见 `README.md`「包结构」与 `README_EN.md`「Layout」；能力矩阵、限制与证据入口见 `CONFORMANCE.md` §3–§7；封闭服务集合为 OpenSecureChannel、Create/Activate/CloseSession、Browse/BrowseNext、Read/Write、CreateSubscription/CreateMonitoredItems/Publish/DeleteSubscriptions；三套独立实现（asyncua 1.1.8、node-opcua 2.191.0、open62541 v1.3.19）交叉验证 | `moon check --target native --deny-warn` → exit 0 / `Finished. moon: no work to do` | 声明范围外能力见 `CONFORMANCE.md` §9（明确永久非目标，不是未完成项） |
| 4. 提供 README，说明项目目标、安装方式、使用方法和示例，并可复现； | 满足 | `README.md` / `README_EN.md`：项目目标与终态边界、`moon add Duckweed/moon-opcua-client@0.8.0` 安装方式、受控服务器与示例命令、复现步骤、开发与测试命令；`DELIVERY.md` 给出完整复现清单与当前版本声明 | `git ls-files README.md README_EN.md DELIVERY.md` → exit 0 / `DELIVERY.md` | — |
| 5. 使用持续集成工具并且覆盖检查、构建、测试流程； | 满足 | `.github/workflows/ci.yml`：`protocol matrix`（Ubuntu + Windows：`moon fmt --check`、四目标 `moon check --deny-warn`、四目标构建、四目标测试、`examples/handshake`）、`release metadata`（`scripts/check-release.ps1`）、`live-interop`（受控服务器真实链路 + 纯静默 Publish + UA-TCP 桩场景）、`open62541 third-implementation cross-check`。GitHub Actions API 复核（2026-12-17）：run `#86`（id `49502298057`）@ `a2d88a7` 五个作业 success：`protocol matrix (ubuntu-latest)`、`protocol matrix (windows-2022)`、`release metadata`、`open62541 third-implementation cross-check (ubuntu-latest)`、`live OPC UA read/write, reconnect, replay, bad-code, liveness and subscription lifecycle (ubuntu-latest)`；run `#87`（id `49503539448`）@ `bea145a` 同样五个作业全部 success | 本地 release 检查：`powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; & '.\scripts\check-release.ps1'; exit $LASTEXITCODE"` → exit 0 / `release consistency OK: Duckweed/moon-opcua-client@0.8.0 [README.md, README_EN.md, DELIVERY.md, CONFORMANCE.md]`；远端 CI 结果见 `docs/evidence/2026-12-17-acceptance-rerun/04-ci.log`（GitHub API 查询需 `GITHUB_TOKEN`，不在仓库落盘） | — |
| 6. 提供至少一个可运行示例或最小使用样例； | 满足 | `examples/handshake`（无 socket 握手时间线），以及 `examples/live_read`、`examples/live_subscription`、`examples/live_liveness`、`examples/live_silent_publish`、`examples/live_crosscheck` 等可运行示例；CI 实际运行其中多条 | `moon run examples/handshake --target native` → exit 0 / `=== moon-opcua-client · UA-TCP / SecureChannel handshake ===` | — |
| 7. 提供完整测试，覆盖核心功能路径； | 满足 | 四后端测试 2026-12-17 复跑：Native **226/226**，JavaScript、Wasm、Wasm-GC 各 **222/222**，失败 0；`*_wbtest.mbt` 白盒测试与 `*_test.mbt` 黑盒测试覆盖编解码、状态机、队列、重连、订阅与 Publish 沉默路径；CI 的 `Test native / JavaScript / Wasm / Wasm-GC` step 逐后端执行 | `moon test --target native` → exit 0 / `Total tests: 226, passed: 226, failed: 0.`（四后端完整输出见 `docs/evidence/2026-12-17-acceptance-rerun/02-gates.log`） | 依赖 UA-TCP 桩或受控夹具的故障注入路径按 `CONFORMANCE.md` 标注 Partial / 限制，不冒充真实常规服务器行为 |
| 8. 发布到 mooncakes.io； | 满足 | 0.8.0 已发布；`moon.mod` version、`CHANGELOG.md` 最新段、README/DELIVERY/CONFORMANCE 锚点由 `scripts/check-release.ps1` 强制一致；发布包经 `moon publish` 校验（`Server status: 200 OK`，打包 zip 解压后 `moon check` 通过）；GitHub Release 已创建：<https://github.com/Duckweed-yhb/moon-opcua-client/releases/tag/v0.8.0>（发布 body 取自 `CHANGELOG.md` 0.8.0 段，2302 字符） | `moon search Duckweed/moon-opcua-client --limit 1` → exit 0 / `1 module found`，下一行实际输出 `Duckweed/moon-opcua-client@0.8.0 (97 downloads)`（2026-12-17 实测，下载数为时点值） | — |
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
8. **GitHub 仓库链接，含有不少于 10 个有效 commits，不得通过无意义拆分、空提交或重复提交满足次数要求**：链接见申报书第 7 行；2026-12-17 在 HEAD `bea145a` 复跑 `git rev-list --count HEAD` 实测 **156** 个连续有效提交，均由本人提交，无空提交或重复提交。✅

## 三、口径说明

- **提交数**：2026-12-17 复跑 `git rev-list --count HEAD` 实际输出 **156**（HEAD `bea145a`，
  `docs/evidence/2026-12-17-acceptance-rerun/01-repo.log`）；`git status --short` 为空。
- **tag 与 main 的口径（明确声明）**：annotated tag `v0.8.0` 指向发布提交 `a2d88a7`；其后
  `bea145a`（当前 HEAD / 第 156 个提交）**仅文档校准**，不含库源码、测试、示例或脚本变更。
  因此在本版本中 **`main` 严格不等于 tag `v0.8.0`**；发布包对应 tag 指向的发布提交
  `a2d88a7`，`bea145a` 只是发版后的文档补录。后续发版前应把文档校准并入发布提交，
  避免 `main` 再次领先 tag。
- **CI run**：本文件实录 2026-12-17 经 GitHub Actions API 核实的 run `#86`（id `49502298057`）
  @ `a2d88a7` 与 run `#87`（id `49503539448`）@ `bea145a`，两次的五个作业结论均为 success
  （作业名见第 5 条与 `docs/evidence/2026-12-17-acceptance-rerun/04-ci.log`）；更早的 run 作为
  历史记录保留在 `CONFORMANCE.md` 附录并标注日期。
- **测试数**：2026-12-17 复跑四目标 `moon test`：Native **226/226**、JavaScript/Wasm/Wasm-GC 各
  **222/222**，失败 0（`02-gates.log`）。
- **mooncakes 实测**：`moon search Duckweed/moon-opcua-client --limit 1` 于 2026-12-17 实际输出
  `Duckweed/moon-opcua-client@0.8.0 (97 downloads)`（下载数为时点值，随注册表统计变化）。
- **工程约定**：仓库保留 6 个 `pkg.generated.mbti` 生成接口文件（见 `CONFORMANCE.md` §9 记录），
  由 `moon check` 生成，不手工编辑。
- **0.9.0 发布说明（2026-12-17）**：本文件九条与复跑证据是 0.8.0 验收前（`bea145a`、156 提交、
  测试 226/222）的快照；0.9.0 在此快照后新增 CreateMonitoredItems 的 DataChangeFilter
  （16 项白盒测试，测试数 Native 242 / 其余三后端 238），README / README_EN / DELIVERY /
  CONFORMANCE / CHANGELOG 同步到 `0.9.0`，tag `v0.9.0` 指向 0.9.0 发布提交且 `main` 与 tag 同点。
