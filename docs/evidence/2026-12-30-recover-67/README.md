# §6.7 重连恢复真实链路证据（2026-12-30，0.11.0）

## 结论

在受控 asyncua 1.1.8 真实栈上，`examples/live_recover_67` 经真实 UA-TCP 走完
OPC 10000-4 §6.7「Re-establishing connections」的两条分支，并在 Phase 3 使用
TransferSubscriptions（TypeId 841 → 844）把已有订阅迁到新建会话：

- Phase 1：CreateSession → ActivateSession → CreateSubscription →
  CreateMonitoredItems → 写 `78.5` → Publish 得序号 1
  （`PHASE1_SUBSCRIBED subscription=78 sequence=1 value=78.5`）；再写 `79.5`
  并发出 Publish 但**不读应答**就关闭 TCP（服务端已生成序号 2，留在
  `_not_acknowledged_results` 重传队列；`PHASE1_LINK_LOST pending_sequence=2`）。
- Phase 2（会话仍在）：新 TCP 连接 + 新 SecureChannel 以上次会话的认证令牌调
  ActivateSession，服务端返回 Good（`PHASE2_REACTIVATED_SESSION status=00000000`），
  没有重建会话或订阅；Republish 循环从下一期望序号 2 开始取回 `79.5`
  （`REPUBLISH_LOOP sequence=2 value=79.5 status=00000000`），下一序号 3 返回
  `Bad_MessageNotAvailable`（0x807b0000，`REPUBLISH_LOOP_STOP after_sequence=3
  status=807b0000`）；随后写 `80.5`，同一订阅的 Publish 收到序号 3
  （`PHASE2_PUBLISH_RESUMED sequence=3 value=80.5`）。
- Phase 3（会话已过期）：再写 `81.5` + 未读 Publish + 断链（`pending_sequence=4`），
  等待 2600 ms 超过夹具的会话过期窗（2000 ms）。新连接上 ActivateSession 得到
  `ServiceFault Bad_SessionIdInvalid`（0x80250000，`PHASE3_ACTIVATE_REJECTED
  status=80250000`）——按 §6.7「只有当 ActivateSession 失败时才新建会话」，客户端
  `reset()` 后 CreateSession + ActivateSession（`PHASE3_NEW_SESSION_CREATED`）；
  `TransferSubscriptions([78], true)` 返回 `status=00000000 available=[1,3,4]`
  且 `holds_pending=true`；未知订阅 id `9078`（`78 + 9000`）返回
  `Bad_SubscriptionIdInvalid`（0x80280000，`TRANSFER_UNKNOWN_SUBSCRIPTION
  status=80280000`）；在新会话上 Republish 循环取回序号 4 的 `81.5`
  （`REPUBLISH_LOOP_PHASE3 sequence=4 value=81.5 status=00000000`），下一序号 5
  回 `Bad_MessageNotAvailable`（`..._STOP after_sequence=5 status=807b0000`）；
  写 `82.5` 后 Publish 收到序号 5（`PHASE3_PUBLISH_RESUMED sequence=5
  value=82.5`），说明被迁移的订阅与监控项在新会话上继续投递；
  DeleteSubscriptions 与 CloseSession 正常（`SUBSCRIPTION_DELETED`、
  `recover 6.7: PASS`）。

`available=[1,3,4]` 的取值：受控服务器把 asyncua 真实
`InternalSubscription._not_acknowledged_results` 的键集合作为
`availableSequenceNumbers` 返回；客户端未携带 Acknowledgement，因此该集合含此前
已投递的 1、3 与待取回的 4。客户端只断言其中包含下一期望序号 4。

## 规范依据

- OPC 10000-4 v1.05.07 §6.7 Re-establishing connections（本地原文
  `part4.md` L3309 起）：会话可在传输连接中断后保留；Client 用新 SecureChannel 上
  的 ActivateSession 复用原 Session 与 Subscriptions，**只有 ActivateSession 失败
  时才新建 Session**；重连后 Client 以 Republish 从下一期望序号开始循环取回未收到
  的通知直到 `Bad_MessageNotAvailable`，再恢复 Publish；无法取回的订阅由
  TransferSubscriptions 迁移，返回 `Bad_SubscriptionIdInvalid` 时需新建订阅。
- §5.14.7 Table 94 TransferSubscriptionsRequest：`requestHeader`、
  `subscriptionIds []`、`sendInitialValues Boolean`；响应 `results []TransferResult`
  （`statusCode`、`availableSequenceNumbers []UInt32`）与 `diagnosticInfos`。
- TypeId 取自 asyncua 1.1.8 `ua.object_ids`：TransferSubscriptionsRequest 841、
  TransferSubscriptionsResponse 844、TransferResult 838；状态码
  `Bad_SubscriptionIdInvalid = 0x80280000`、`Bad_SessionIdInvalid = 0x80250000`、
  `Bad_MessageNotAvailable = 0x807B0000`。
- 客户端实现：`services/subscription.mbt`（`TransferResult`、
  `TransferSubscriptionsRequest::new` 校验至少一个订阅 id 且非负、
  `encode_transfer_subscriptions_request` TypeId 841、
  `decode_transfer_subscriptions_response` TypeId 844、响应夹具编码器）、
  `clientcore/session.mbt` 的 `ClientSession::begin_reactivation`（Active 相位保留
  原令牌转入 ActivatePending）。

## 夹具边界（哪些是 asyncua 真实行为，哪些是受控夹具）

- 服务器是 `scripts/run_test_server.py` 启动的真实 asyncua 1.1.8 栈，经真实 UA-TCP
  与客户端交互；不是 UA-TCP 桩。
- **stock asyncua 1.1.8 的真实行为**：`UaProcessor.close` 在连接断开时调用
  `session.close_session(True)`，会话与订阅被删除；`InternalSession.activate_session`
  在 `state != Created` 时抛 `BadSessionIdInvalid`；`SubscriptionService.
  transfer_subscriptions` 与客户端 `transfer_subscriptions` 均为
  `NotImplementedError`；真实 `_not_acknowledged_results` 在 `InternalSubscription.
  publish` 后保留、`republish` 命中时 `pop` 并真实重传（服务端日志
  `re-publishing ack 2/4`）。
- **受控夹具 `OPCUA_RECOVERY_FIXTURE=1`**：
  - 覆盖 `UaProcessor.close`：连接断开但未关闭会话时，不删除会话与订阅，只记录失联
    时间并打印 `recovery fixture: connection lost for session=...`；
  - 拦截 ActivateSession：请求头令牌命中已保留会话且当前连接无会话时，把该会话重绑
    到新连接（`Activated` 暂置 `Created` 以通过原生 `activate_session` 的相位检查）、
    把会话名下订阅的 `pub_result_callback` / `pub_request_callback` 重绑到新连接
    processor，并打印 `recovery fixture: ActivateSession re-assigns existing
    session=... to a new SecureChannel`；失联超过
    `OPCUA_RECOVERY_SESSION_TIMEOUT_MS`（本证据 2000 ms）或已关闭的会话从表中移除并置
    `Closed`，随后走 asyncua 原生「连接上没有会话」路径抛出
    `BadSessionIdInvalid`，由 `UaProcessor.process_message` 回标准 ServiceFault；
  - 处理 TransferSubscriptionsRequest（841）：按请求 `subscriptionIds` 逐条在真实
    `SubscriptionService.subscriptions` 中查找——不存在回 `Bad_SubscriptionIdInvalid`；
    `sub.session_id` 已是当前会话回 `Bad_NothingToDo`；否则把 `sub.session_id` 改为
    当前会话、重绑 Publish 回调、状态 `Good`、`availableSequenceNumbers =
    list(sub._not_acknowledged_results.keys())`，用原生 `send_response` 以 TypeId 844
    回包，并打印 `recovery fixture: TransferSubscriptions subscription=... to
    session=... status=... available=[...] sendInitialValues=...`。
  - `sendInitialValues` 只记录日志，不重发当前值（asyncua 无该路径）。
- 夹具只补齐上述 §6.7 标准状态迁移与标准应答，不改变请求/响应编解码与传输路径。

## 实测输出

`01-harness.log`（exit_code=0）关键行：

```text
Target: opc.tcp://127.0.0.1:4840 namespace=2
PHASE1_SUBSCRIBED subscription=78 sequence=1 value=78.5
PHASE1_LINK_LOST pending_sequence=2
PHASE2_REACTIVATED_SESSION status=00000000
REPUBLISH_LOOP sequence=2 value=79.5 status=00000000
REPUBLISH_LOOP_STOP after_sequence=3 status=807b0000
PHASE2_PUBLISH_RESUMED sequence=3 value=80.5
PHASE2_LINK_LOST pending_sequence=4
PHASE3_ACTIVATE_REJECTED status=80250000
PHASE3_NEW_SESSION_CREATED
TRANSFER_RESULT subscription=78 status=00000000 available=[1,3,4] holds_pending=true
TRANSFER_UNKNOWN_SUBSCRIPTION status=80280000
REPUBLISH_LOOP_PHASE3 sequence=4 value=81.5 status=00000000
REPUBLISH_LOOP_PHASE3_STOP after_sequence=5 status=807b0000
PHASE3_PUBLISH_RESUMED sequence=5 value=82.5
SUBSCRIPTION_DELETED
recover 6.7: PASS
recover 6.7 harness: PASS
```

`02-server.log` 服务端记录：

```text
OPC UA test server ready: opc.tcp://127.0.0.1:4840 node=ns=2;s=Demo.Temperature value=23.5
recovery fixture: connection lost for session=11; session and its subscriptions kept for §6.7 re-establishment
recovery fixture: ActivateSession re-assigns existing session=11 to a new SecureChannel
INFO:asyncua.server.internal_subscription:re-publishing ack 2 in subscription Subscription(id:78)
republish-errors fixture: subscription=78 sequence=3 service_result=Bad_MessageNotAvailable status=807b0000
recovery fixture: connection lost for session=11; session and its subscriptions kept for §6.7 re-establishment
recovery fixture: session=11 expired (lost 2605 ms ago) -> ActivateSession answers Bad_SessionIdInvalid
ERROR:asyncua.server.uaprocessor:sending service fault response: The session id is not valid. (BadSessionIdInvalid)
recovery fixture: TransferSubscriptions subscription=78 to session=12 status=00000000 available=[1, 3, 4] sendInitialValues=True
recovery fixture: TransferSubscriptions subscription=9078 to session=12 status=80280000 available=[] sendInitialValues=False
INFO:asyncua.server.internal_subscription:re-publishing ack 4 in subscription Subscription(id:78)
republish-errors fixture: subscription=78 sequence=5 service_result=Bad_MessageNotAvailable status=807b0000
INFO:asyncua.server.subscription_service:delete subscriptions: [78]
```

`scripts/run_recover_67_harness.py` 以 `OPCUA_RECOVERY_FIXTURE=1`、
`OPCUA_REPUBLISH_ERRORS=1`、`OPCUA_REPUBLISH_TRACE=1`、`OPCUA_EVENTS=0` 启动受控
服务器，解析客户端 16 条标记行并核对服务端日志含断链保留、ActivateSession 重绑、
会话过期拒绝、两条 TransferSubscriptions 与 `re-publishing ack`；失败抛
`RuntimeError` 非零退出。

## 复现

```powershell
moon build --target native
python scripts/run_recover_67_harness.py
```

## 文件

| 文件 | 内容 |
|---|---|
| `01-harness.log` | harness 完整输出（客户端全部标记行与 `recover 6.7 harness: PASS`） |
| `02-server.log` | 受控 asyncua 1.1.8 服务器日志：断链保留、会话重绑、过期拒绝、TransferSubscriptions、Republish 重传与删除订阅 |
| `README.md` | 规范依据、夹具边界、断言与限制 |

## 未覆盖 / 边界

- stock asyncua 1.1.8 断链会删除会话与订阅、`activate_session` 拒绝已激活会话、
  `transfer_subscriptions` 为 `NotImplementedError`；上述标准行为由受控夹具补齐，
  不声称 stock asyncua 原生具备。
- `sendInitialValues=true` 只记录不重发当前值；`availableSequenceNumbers` 取 asyncua
  未确认重传队列键集合（含已投递的 1、3）。
- 同会话自迁的 `Bad_NothingToDo` 分支夹具已实现，示例未断言；TransferSubscriptions 层
  返回 `Bad_SubscriptionIdInvalid` 后按 §6.7「新建订阅」的回退分支未构造。
- 未验证 node-opcua 与 open62541 的 TransferSubscriptions / §6.7 恢复。
- 仅验证 asyncua 1.1.8 一个对端；旧示例 `live_reconnect`/`live_liveness` 的
  「重建 SecureChannel、Session、订阅与监控项」保留为对照路径，不作 §6.7 证据。
