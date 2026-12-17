# BrowseNext 过期 / 非法 ContinuationPoint 真实服务器证据（2026-12-17）

本目录记录 `moon-opcua-client` 0.10.6 在**真实 open62541 v1.3.19 服务器**上复现
BrowseNext 过期 / 非法 ContinuationPoint 安全失败路径的本地运行结果。

与 `docs/evidence/2026-12-16-browse-next/` 的区别：那个目录只证明 open62541 原生分页
（21 引用 / 5 页）；本目录证明**过期与非法游标**的安全失败：返回明确 StatusCode、
已收集的 21 条引用不丢、客户端不崩溃、同一会话通道可继续 Browse。

## 环境与来源

| 项 | 值 |
|---|---|
| 日期 | 2026-12-17（UTC+0800，取值以提交时 `git log -1 --format=%cs` 为准） |
| 主机 | Windows 10.0.22631 AMD64（本机） |
| 上游 | open62541 `v1.3.19`，commit `00c485444eba6039f952a343dbd5cf4dd07800f5` |
| 依赖节点集 | `deps/ua-nodeset` 子模块 commit `f71b3f411d5cb16097c3ae0c744f67ad45535ffb`（`Schema/Opc.Ua.NodeSet2.xml` 等 4 个文件） |
| 服务器程序 | 本仓 `scripts/open62541/demo_server.c`（未改动；端口 4842，SecurityPolicy None，匿名，`Paging` 对象 4 组 × 5 变量） |
| 构建工具链 | VS 2022 BuildTools MSVC 19.44.35229（`cl.exe` 14.44.35207 x64）、CMake 3.31.6 便携版、Python 3.13.5、NMake Makefiles |
| 客户端 | 本仓 `examples/live_browse_next`（0.10.6 扩展了下面的 4 个场景；`moon run examples/live_browse_next --target native 127.0.0.1 4842`） |

构建在 ASCII 工作目录 `C:\o62541work` 里做：仓库路径含非 ASCII 字符（`03-竞赛`），
MSVC `link.exe` 写 PDB 时报 `LNK1201`。open62541 的 CMake 选项与
`scripts/open62541/build_and_run.sh` 相同（`-DCMAKE_BUILD_TYPE=Release
-DUA_ENABLE_AMALGAMATION=ON -DUA_ENABLE_ENCRYPTION=OFF -DUA_NAMESPACE_ZERO=FULL
-DUA_BUILD_EXAMPLES=OFF`），只是生成器换成 NMake Makefiles、编译器换成 MSVC `cl.exe`，
产物是同一个 amalgamation `open62541.c/h` 加本仓 `demo_server.c`。构建日志见
`01-open62541-build.log`（原始 PS 日志混有 UTF-8/UTF-16 输出，只剥去 NUL/BOM 字节，头注为来源与命令）。

## 复现命令

```powershell
# 1. 构建 oracle（详情与退出码见 04-harness.log）
cmake -S C:\o62541work\open62541 -B C:\o62541work\build -G "NMake Makefiles" `
  -DCMAKE_BUILD_TYPE=Release -DUA_ENABLE_AMALGAMATION=ON -DUA_ENABLE_ENCRYPTION=OFF `
  -DUA_NAMESPACE_ZERO=FULL -DUA_BUILD_EXAMPLES=OFF `
  -DPython3_EXECUTABLE=E:/py/anconda_download/python.exe
cmake --build C:\o62541work\build
cl /nologo /O2 /Fe:C:\o62541work\oracle.exe C:\o62541work\demo_server.c `
  C:\o62541work\build\open62541.c /IC:\o62541work\build ws2_32.lib

# 2. 启动 oracle（02-open62541-server.log）
C:\o62541work\oracle.exe > C:\o62541work\server.log 2>&1

# 3. 运行客户端（仓库根，03-live_browse_next.log）
moon run examples/live_browse_next --target native 127.0.0.1 4842
```

CI 走另一条等价路径：ubuntu runner 用 `scripts/open62541/build_and_run.sh`（gcc）
构建同 tag 同 `demo_server.c`，再运行同一个 `examples/live_browse_next`。
`.github/workflows/ci.yml` 的 `BrowseNext multi-page paging against open62541` step
已把下面每一条 `[stale-cp]` 输出加入逐行 grep 断言（既有 Paging 断言不变）；
该提交（`1603618`，0.10.6）推送后 CI run #103 五个作业全部通过，open62541 步骤的 7 条 `[stale-cp]` 断言在 Linux runner 上通过；本目录保留本机运行的原始日志。

## 场景、断言与结果

客户端输出（`03-live_browse_next.log`，退出码 0，1536 字节；两次运行输出逐字一致）：

| 场景 | 构造 | 服务器 / 客户端结果 | 断言 |
|---|---|---|---|
| 1 已释放游标 | `Browse(Paging, maxRefs=5)` 取 CP → `BrowseNext(releaseContinuationPoints=true)` 释放 → 再用同一 CP 发 `BrowseNext(release=false)` | 服务器逐结果 `BadContinuationPointInvalid`（`0x804A0000`）；`BrowsePaginator::next_continuation` 对已释放走查返回 `clientcore: continuation points were released; no continuation remains` | 该走查已收集的 5 条引用保留；已完成走查的 21 条引用与键控集合不变；同一会话 `Browse(Paging, max=0)` 仍返回 21 条 |
| 2 篡改游标 | 取 CP 后把首字节与末字节各 +1（16 字节 GUID 令牌，长度不变） | 服务器逐结果 `0x804A0000`；`accept_next` 返回 `clientcore: BrowseNext result 0 failed with StatusCode 2152333312; the continuation point may be invalid or expired` | 该走查已收集的 5 条引用保留；21 条引用与键控集合不变；清理时释放原有效 CP 成功；通道仍可 Browse 21 条 |
| 3 空 / 超上限数组 | `BrowseNextRequest::new(header, false, [])`；100001 项数组；65536 字节单游标 | 本地拒绝，未发任何字节：`services: BrowseNext requires at least one continuation point` / `services: BrowseNext accepts at most 100000 continuation points` / `services: BrowseNext continuation point exceeds 65535 bytes` | 21 条引用不变；每次拒绝后通道仍可 Browse 21 条 |
| 4 会话游标池耗尽（额外） | open62541 `UA_MAXCONTINUATIONPOINTS = 5`（`src/server/ua_session.h`）；同时持有 5 个未释放的分页 CP 后第 6 次 `Browse(maxRefs=5)` | 服务器逐结果 `BadNoContinuationPoints`（`0x804B0000`）；`BrowsePaginator::begin_browse` 返回 `clientcore: Browse result failed with StatusCode 2152398848` | 释放 5 个游标均成功（逐结果 Good）；21 条引用不变；通道仍可 Browse 21 条 |

对应日志行（逐字，也是 CI grep 的断言串）：

```text
[stale-cp] Scenario 1 released continuation point: status_code=0x804A0000 BadContinuationPointInvalid references_kept=21 channel_usable=PASS
[stale-cp] Scenario 2 tampered continuation point: status_code=0x804A0000 BadContinuationPointInvalid references_kept=21 channel_usable=PASS
[stale-cp] Scenario 3 empty continuationPoints array: rejected=services: BrowseNext requires at least one continuation point references_kept=21 channel_usable=PASS
[stale-cp] Scenario 3 over-limit continuationPoints array: rejected=services: BrowseNext accepts at most 100000 continuation points references_kept=21 channel_usable=PASS
[stale-cp] Scenario 3 over-limit continuation point token: rejected=services: BrowseNext continuation point exceeds 65535 bytes references_kept=21 channel_usable=PASS
[stale-cp] Scenario 4 continuation point pool exhausted: status_code=0x804B0000 BadNoContinuationPoints references_kept=21 channel_usable=PASS
[stale-cp] BrowseNext stale continuation point PASS
```

## 仍未覆盖 / 不可构造的路径

- **超时过期**：open62541 v1.3.19 的 `ContinuationPoint` 结构（`src/server/ua_services_view.c:455`）
  只有链指针、标识字节、BrowseDescription、maxReferences、引用类型集、下一目标与索引，
  **没有时间戳或 TTL 字段**；`Operation_BrowseNext` 只在显式释放（`releaseContinuationPoints=true`）
  或该分支取尽（`done`）时移除 CP（`src/server/ua_services_view.c:856-896`），Session 销毁时随会话释放。
  因此「放置到超时后再用」在真实 open62541 上不可构造，这一子路径仍由单测覆盖
  （`clientcore/browse_pager_wbtest.mbt` 的 `invalid continuation point fails the walk without dropping references`）。
- **asyncua 1.1.8**：其 `PagedViewService` 仍是受控工具强制分页（不是协议侧游标实现），本目录不声称其游标过期行为。
- 场景 3 的三条拒绝发生在客户端 `BrowseNextRequest::new`，没有线上 StatusCode——客户端保护在编码前
  拦下非法请求；服务器侧「未知游标」的 StatusCode 由场景 1、2 证明，服务器侧「游标资源上限」的
  StatusCode 由场景 4 证明。
- 本目录是一次本机真实运行（2026-12-17），不是 UA-TCP 桩，也不是模拟器。

## 文件清单

| 文件 | 内容 |
|---|---|
| `01-open62541-build.log` | open62541 v1.3.19 + `demo_server.c` 本机构建日志（剥去 NUL/BOM 字节，头注为来源与命令） |
| `02-open62541-server.log` | oracle 启动、就绪行（`open62541 oracle ready: ... paging=ns=2;s=Paging refs=20`）与客户端会话（两次运行） |
| `03-live_browse_next.log` | `moon run examples/live_browse_next --target native 127.0.0.1 4842` 的完整输出（退出码 0） |
| `04-harness.log` | 环境、上游 commit、工具链版本、命令与退出码、断言清单 |
