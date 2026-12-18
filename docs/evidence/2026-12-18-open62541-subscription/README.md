# open62541 订阅链路与多节点批量 Read 真实服务器证据（2026-12-18）

本目录记录 `moon-opcua-client` 0.10.9 在**真实 open62541 v1.3.19 服务器**上跑通
`CreateSubscription → CreateMonitoredItems → 写值触发 DataChange → DeleteMonitoredItems
→ DeleteSubscriptions` 订阅闭环，以及一次多节点批量 `Read`（同一请求 3 个 NodeId）的本地
真实链路结果。全部走真实 UA-TCP，不使用桩、不写模拟器。

## 环境与来源

| 项 | 值 |
|---|---|
| 日期 | 2026-12-18（UTC+0800） |
| 主机 | Windows（本机，`C:\o62541work` ASCII 工作目录） |
| 上游 | open62541 `v1.3.19`，commit `00c485444eba6039f952a343dbd5cf4dd07800f5`（MPL-2.0） |
| 服务器程序 | 本仓 `scripts/open62541/demo_server.c`：在原 `Demo.Temperature`（Double 23.5，可写）基础上新增 `Demo.Pressure`（Double 101.3，只读）与 `Demo.Humidity`（Double 45.0，只读），节点集与 node-opcua oracle 对齐；端口 4842，`SecurityPolicy None` + 匿名 |
| 构建工具链 | VS 2022 BuildTools MSVC 19.44.35229（`cl.exe` 14.44.35207 x64）；复用 `C:\o62541work\build\open62541.c` 已构建的 v1.3.19 amalgamation，仅重新编译并链接本仓 `demo_server.c` |
| 客户端 | 本仓 `examples/live_crosscheck`（0.10.9 扩展批量 Read 与订阅段；`moon run examples/live_crosscheck --target native 127.0.0.1 4842`） |
| 本库新增服务 | `DeleteMonitoredItems`（TypeId 781/784）编解码加入 `services/subscription.mbt`，含请求/响应白盒测试；原服务集合行同步加入该订阅服务 |

参考规范（OPC 10000-4 v1.05.07 原文核对）：`CreateMonitoredItems` §5.13.2、
`DeleteMonitoredItems` §5.13.6、`CreateSubscription` §5.14.2、`Publish` §5.14.5、
`DeleteSubscriptions` §5.14.8。

## 复现命令

```powershell
# 1. 重新编译 oracle（ASCII 工作目录 C:\o62541work；日志见 01-open62541-build.log）
cl /nologo /O2 /I C:\o62541work\build /Fo:C:\o62541work\demo_server_new.obj `
  /Fe:C:\o62541work\oracle.exe demo_server.c open62541.obj ws2_32.lib

# 2. 启动 oracle（日志见 02-open62541-server.log）
C:\o62541work\oracle.exe

# 3. 仓库根运行客户端（日志见 03-live_crosscheck.log）
moon run examples/live_crosscheck --target native 127.0.0.1 4842
```

CI 走等价的 ubuntu runner 路径：`scripts/open62541/build_and_run.sh` 用 gcc 构建同 tag
的 amalgamation 与同一个 `scripts/open62541/demo_server.c`，再运行同一个
`examples/live_crosscheck`。`.github/workflows/ci.yml` 的 open62541 作业
`Cross-check Browse / Read / Write / read-back / close against open62541` step 已追加下面
每一条 `[crosscheck-sub]` 输出的逐行 grep 断言（既有断言不变）；日志 artifact
`open62541-crosscheck-log` 保留 `/tmp/open62541-crosscheck.log`。

## 断言与结果

客户端输出（`03-live_crosscheck.log`，退出码 0）新增段落逐字：

```text
[crosscheck-sub] batch Read 3 nodes: Temperature=25.75 Pressure=101.3 Humidity=45.0 PASS
[crosscheck-sub] CreateSubscription: status=Good PASS
[crosscheck-sub] CreateMonitoredItems: client_handle=1 status=Good PASS
[crosscheck-sub] Write triggered DataChange: value=26.25 PASS
[crosscheck-sub] Publish DataChange: client_handle=1 value=26.25 PASS
[crosscheck-sub] DeleteMonitoredItems: status=Good PASS
[crosscheck-sub] DeleteSubscriptions: status=Good PASS
```

| 断言 | 真实链路行为 |
|---|---|
| 多节点批量 Read | 一个 `ReadRequest` 携带 `Demo.Temperature`、`Demo.Pressure`、`Demo.Humidity` 三个 `ReadValueId`；响应 3 个结果按请求顺序返回，状态均 Good，值分别为 25.75（此前 Write 写入后）、101.3、45.0（`PASS` 行） |
| CreateSubscription | 请求 publishing interval 100 ms、lifetime 100、max keep-alive 5；open62541 返回 Good，`Subscription 1` 创建成功（服务端日志 `Subscription created (Publishing interval 100.00ms, max 1000 notifications per publish)`） |
| CreateMonitoredItems | 请求 `Demo.Temperature`、SamplingInterval 50 ms、QueueSize 1、discardOldest true、AttributeId 13；open62541 返回 Good，`MonitoredItem 1` 创建成功（服务端日志 `Created the MonitoredItem (Sampling Interval: 50.00ms, Queue Size: 1)`） |
| 写值触发 DataChange | 订阅建立后写 `Demo.Temperature = 26.25`（Write 返回 Good）；随后 `Publish` 轮询收到 DataChange 通知，client_handle=1、Double 值 26.25（不是初始样本 25.75） |
| DeleteMonitoredItems | `DeleteMonitoredItemsRequest`（TypeId 781，subscription id + monitored item ids）返回 `DeleteMonitoredItemsResponse`（TypeId 784）结果 1 项 Good；服务端日志 `Deleting the MonitoredItem` |
| DeleteSubscriptions | 删除返回结果 1 项 Good；服务端日志 `Subscription deleted`，随后 Session 正常关闭 |

服务端日志 `02-open62541-server.log` 显示完整的真实服务端会话轨迹：
`SecureChannel opened ... SecurityPolicy None`、`Session created`、`ActivateSession`、
`Subscription created`、`MonitoredItem created`、`Deleting the MonitoredItem`、
`Subscription deleted`、`Closing the Session`。

## A 中止块尝试（保持 Partial）

`04-abort-probe.log` 记录了对固定 open62541 v1.3.19 源码的核对结果：

- open62541 只在**入站**解析 `UA_CHUNKTYPE_ABORT`（`src/ua_securechannel.c:784`：收到中止块后
  清空 `decryptedChunks`），全树 `CHUNKTYPE_ABORT` 只出现在入站处理与入站校验
  （`ua_securechannel.c:854`）。
- 它的出站错误路径是 `UA_Connection_sendError`（`src/ua_connection.c:42`，头部为
  `UA_MESSAGETYPE_ERR + UA_CHUNKTYPE_FINAL`）或 `sendServiceFault`（`src/server/ua_server_binary.c:43-60`，
  以 `UA_MESSAGETYPE_MSG` 发正常 ServiceFault 终块），没有把出站块标成 `A` 的代码路径。

因此在该 oracle 上无法由任何自然错误路径产生 `A` 中止块；没有手工拼字节冒充对端，
`CONFORMANCE.md` §4.2「Secure Conversation `C`/`F` 分块重组与 `A` 中止」行继续保留
Partial（原有 UA-TCP 桩证据不变）。

## 文件清单

| 文件 | 内容 |
|---|---|
| `01-open62541-build.log` | 本机重建 `oracle.exe` 的来源、工具链、命令、退出码与编译器输出 |
| `02-open62541-server.log` | open62541 v1.3.19 oracle 启动、就绪行（含 Pressure/Humidity）与本次客户端完整服务端日志 |
| `03-live_crosscheck.log` | `moon run examples/live_crosscheck --target native 127.0.0.1 4842` 完整输出与 `exit_code=0` |
| `04-abort-probe.log` | 固定 open62541 v1.3.19 源码中 `A` 中止块出站路径核对记录（不可构造，未伪造） |
