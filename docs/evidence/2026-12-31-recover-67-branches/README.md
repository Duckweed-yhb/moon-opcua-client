# §6.7 回退分支真实链路证据（2026-12-31，0.11.1）

## 结论

在受控 asyncua 1.1.8 真实栈上，`examples/live_recover_67` 在既有 Phase 1–3（断言未改动、全部继续通过）之后新增 Phase 4，走通 OPC 10000-4 §5.14.7 / §6.7 的三条边界分支：

1. **同会话自迁**：当前会话对自己拥有的订阅调用 `TransferSubscriptions`，逐结果返回
   `Bad_NothingToDo`（`0x800F0000`）。
   规范依据：§5.14.7.4 Table 96 明确 `Bad_NothingToDo` 是 operation level 结果码，
   含义为「This result code is returned if the Subscription is already owned by the
   Session used to call TransferSubscription」。
2. **迁移失败后新建订阅的回退**：另一个会话拥有的订阅在服务端真实存在，但受控夹具按
   `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0` 将其标记为不可迁移，当前会话
   `TransferSubscriptions` 得到逐结果 `Bad_SubscriptionIdInvalid`（`0x80280000`）。
   按 §6.7「The Client shall only create a new Session if ActivateSession fails.
   TransferSubscriptions is used to transfer the Subscription to the new Session.
   If TransferSubscriptions fails, the Client needs to create a new Subscription.」
   （另见 §6.7「If the Republish returns Bad_SubscriptionIdInvalid, then the Client
   needs to create a new Subscription.」），客户端随后在当前会话上
   `CreateSubscription` → `CreateMonitoredItems`（`Demo.Temperature`）→ 写入 `83.5`
   → `Publish` 收到新值 `83.5`（序号 2）；初值 `82.5` 为序号 1。服务端日志可核对
   `TransferSubscriptions` 拒绝记录、`CreateSubscription`/`CreateMonitoredItems`
   记录与 `PublishResult` 的 `items=[(1, 83.5)]`。
3. **`sendInitialValues=true` 语义**：按 §5.14.7.2 Table 94 原文：
   - TRUE：「the first Publish response(s) after the TransferSubscriptions call
     shall contain the current value for each data MonitoredItem in the
     Subscription where the Monitoring Mode is set to Reporting. If a value is
     queued for a data MonitoredItem, the next value in the queue is sent in the
     Publish response. If no value is queued for a data MonitoredItem, the last
     value sent is repeated in the Publish response.」
   - FALSE：「the first Publish response after the TransferSubscriptions call
     shall contain only the value changes since the last Publish response was
     sent. ...」
   实测覆盖 TRUE 的两个子分支：
   - 无排队值时：订阅最后已发值为 `84.5`（序号 2），迁移到目标会话后第一次
     `Publish`（无新写入）收到重复值 `84.5`（序号 3）。
   - 有排队值时：在源会话写入 `85.5` 但不 Publish（队列中保留 85.5），迁移回原
     会话后第一次 `Publish` 收到排队中的下一值 `85.5`（序号 4），而不是重复旧值。

## 夹具边界（哪些是 asyncua 真实行为，哪些是受控夹具）

- 服务器是 `scripts/run_test_server.py` 启动的真实 asyncua 1.1.8 栈，经真实 UA-TCP
  与客户端交互；不是 UA-TCP 桩。
- **stock asyncua 1.1.8 的真实行为**：`transfer_subscriptions` 抛
  `NotImplementedError`；断链删除会话与订阅；`activate_session` 拒绝已激活会话。
  既有 `OPCUA_RECOVERY_FIXTURE=1` 在真实 `InternalSession` /
  `InternalSubscription` / `_not_acknowledged_results` 上补齐断链保留、ActivateSession
  重绑与 TransferSubscriptions 迁移（见 `docs/evidence/2026-12-30-recover-67/`）。
- **新增受控开关 `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0`**：订阅真实创建在另
  一会话上（`CreateSubscription interval=777.0`，id=80），但夹具在跨会话迁移判定时
  若 `sub.data.RevisedPublishingInterval` 等于该值，就在真实 TypeId 844 响应中把逐结果
  状态码置为 `Bad_SubscriptionIdInvalid` 并打印 `recovery fixture:
  TransferSubscriptions refusal ... exists but is configured untransferable ->
  Bad_SubscriptionIdInvalid`。这模拟「订阅存在但无法迁移给当前会话」的服务端拒绝，
  不声称 stock asyncua 原生具备该行为。
- **新增受控开关 `OPCUA_RECOVERY_SEND_INITIAL_VALUES=1`**：成功迁移且
  `SendInitialValues=true` 时，遍历真实 `InternalSubscription.monitored_item_srv.
  _monitored_items`：
  - 只处理 `MonitoringMode.Reporting` 的数据监控项；
  - 若该监控项的 `_triggered_datachanges` 已有排队值，保留队列（`queued_preserved`），
    不注入重复值，下一次 Publish 自然发送队列中的下一值；
  - 若没有排队值，使用真实 `MonitoredItemData.mvalue.get_current_datavalue()`
    （即最近回调/已发送值）构造 `MonitoredItemNotification`，以同等 `ClientHandle`
    放入 `_triggered_datachanges`，由原本的 `_pop_publish_result` 生成真实 TypeId 829
    PublishResponse；服务端打印 `recovery fixture: sendInitialValues subscription=...
    initial_values=... queued_preserved=...`。
  - 夹具只在真实 asyncua 订阅/监控项状态上补齐规范要求的初始值重发，不改变请求/响应
    编解码与传输路径。
- **观测日志**：`OPCUA_RECOVERY_FIXTURE=1` 下额外包装 `SubscriptionService.
  create_subscription`、`SubscriptionService.create_monitored_items` 与
  `InternalSubscription._pop_publish_result`，打印 `CreateSubscription` /
  `CreateMonitoredItems` / `PublishResult` 日志，供服务端日志核对回退后的新订阅与新值。
  仅日志，无行为变更。

## 实测输出

`01-harness.log`（exit_code=0）关键行：

```text
PHASE1_SUBSCRIBED subscription=78 sequence=1 value=78.5
...
PHASE3_PUBLISH_RESUMED sequence=5 value=82.5
SUBSCRIPTION_DELETED
PHASE4_SELF_TRANSFER subscription=79 status=800f0000 PASS
PHASE4_TRANSFER_REJECTED subscription=80 status=80280000 fallback=create_subscription PASS
PHASE4_FALLBACK_SUBSCRIPTION id=81 status=00000000
PHASE4_FALLBACK_MONITORED_ITEM subscription=81 status=00000000
PHASE4_FALLBACK_PUBLISH_INITIAL sequence=1 value=82.5
PHASE4_FALLBACK_PUBLISH subscription=81 sequence=2 value=83.5 PASS
PHASE4_SEND_INITIAL_VALUES_READY subscription=82 sequence=2 value=84.5
PHASE4_SEND_INITIAL_VALUES_TRANSFER subscription=82 status=00000000 send_initial_values=true PASS
PHASE4_SEND_INITIAL_VALUES_REPEAT subscription=82 sequence=3 value=84.5 PASS
PHASE4_SEND_INITIAL_VALUES_QUEUED_TRANSFER subscription=82 status=00000000 PASS
PHASE4_SEND_INITIAL_VALUES_QUEUED subscription=82 sequence=4 value=85.5 PASS
recover 6.7: PASS
recover 6.7 harness: PASS
```

`02-server.log` 服务端记录（关键片段）：

```text
recovery fixture: CreateSubscription id=79 interval=200.0
recovery fixture: TransferSubscriptions subscription=79 to session=12 status=800f0000 available=[] sendInitialValues=False
recovery fixture: CreateSubscription id=80 interval=777.0
recovery fixture: TransferSubscriptions refusal subscription=80 interval=777.0 exists but is configured untransferable -> Bad_SubscriptionIdInvalid
recovery fixture: TransferSubscriptions subscription=80 to session=12 status=80280000 available=[] sendInitialValues=False
recovery fixture: CreateSubscription id=81 interval=200.0
recovery fixture: CreateMonitoredItems subscription=81 results=[112]
recovery fixture: PublishResult subscription=81 seq=1 items=[(1, 82.5)]
recovery fixture: PublishResult subscription=81 seq=2 items=[(1, 83.5)]
recovery fixture: CreateSubscription id=82 interval=200.0
recovery fixture: CreateMonitoredItems subscription=82 results=[112]
recovery fixture: PublishResult subscription=82 seq=1 items=[(1, 83.5)]
recovery fixture: PublishResult subscription=82 seq=2 items=[(1, 84.5)]
recovery fixture: sendInitialValues subscription=82 initial_values=[(1, 84.5)] queued_preserved=[]
recovery fixture: TransferSubscriptions subscription=82 to session=14 status=00000000 available=[1, 2] sendInitialValues=True
recovery fixture: PublishResult subscription=82 seq=3 items=[(1, 84.5)]
recovery fixture: sendInitialValues subscription=82 initial_values=[] queued_preserved=[112]
recovery fixture: TransferSubscriptions subscription=82 to session=12 status=00000000 available=[1, 2, 3] sendInitialValues=True
recovery fixture: PublishResult subscription=82 seq=4 items=[(1, 85.5)]
```

`scripts/run_recover_67_harness.py` 以 `OPCUA_RECOVERY_FIXTURE=1`、
`OPCUA_RECOVERY_SESSION_TIMEOUT_MS=2000`、`OPCUA_RECOVERY_SEND_INITIAL_VALUES=1`、
`OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0`、`OPCUA_REPUBLISH_ERRORS=1`、
`OPCUA_REPUBLISH_TRACE=1`、`OPCUA_EVENTS=0` 启动受控服务器；除既有断言外，解析
Phase 4 全部分支行，并核对服务端日志中的 `status=800f0000` 自迁记录、拒绝记录
`status=80280000`、回退 `CreateSubscription`/`CreateMonitoredItems`/`PublishResult`
（`items=[(1, 83.5)]`）以及两条 `sendInitialValues` 记录
（`initial_values=[(1, 84.5)] queued_preserved=[]` 与
`initial_values=[] queued_preserved=[...]`）和对应 `PublishResult`（seq=3 84.5、
seq=4 85.5）；失败抛 `RuntimeError` 非零退出。

## 既有 Phase 1–3 的说明

Phase 1–3 的客户端输出行与断言未改动，且在新夹具开关下全部保持原结果。由于
`OPCUA_RECOVERY_SEND_INITIAL_VALUES=1` 对 Phase 3 的
`TransferSubscriptions(..., true)` 同样生效，服务端会在迁移时把最后值 81.5 放入待发
队列并打印 `sendInitialValues subscription=78 initial_values=[(1, 81.5)]
queued_preserved=[]`；随后客户端写 82.5 时，监控项 `queueSize=1` 使新值替换队列中的
初始值，因此 Phase 3 原有 `PHASE3_PUBLISH_RESUMED sequence=5 value=82.5` 断言保持不变。
`sendInitialValues` 的两个规范分支由 Phase 4 独立断言。

## 复现

```powershell
moon build --target native
python scripts/run_recover_67_harness.py
```

## 文件

| 文件 | 内容 |
|---|---|
| `01-harness.log` | harness 完整输出（Phase 1–4 全部标记、`recover 6.7 harness: PASS`、`exit_code=0`） |
| `02-server.log` | 受控 asyncua 1.1.8 服务器日志：既有恢复流程 + 新分支夹具日志 |
| `README.md` | 规范原文核对、夹具边界、断言与限制 |

## 未覆盖 / 边界

- stock asyncua 1.1.8 没有 TransferSubscriptions 实现；迁移、`Bad_NothingToDo`、
  不可迁移拒绝 `Bad_SubscriptionIdInvalid` 与 `sendInitialValues=true` 重发均由
  受控夹具在真实订阅/监控项状态上补齐，不声称 stock asyncua 原生具备。
- 不可迁移订阅由「PublishingInterval=777.0」这一夹具约定标记，用于构造一个服务端
  真实存在但拒绝迁移的订阅；不代表某种标准订阅属性决定不可迁移。
- `sendInitialValues` 只验证 Reporting 数据监控项（未覆盖事件监控项/MonitoringMode
  非 Reporting），且只验证「无排队值重复末值」与「有排队值发队列下一值」两种情况；
  FALSE 分支未单独构造（既有 Publish 行为已覆盖值变化才通知）。
- `availableSequenceNumbers` 仍取 asyncua 未确认重传队列键集合（客户端未携带
  Acknowledgement，含此前已投递的序号）。
- 仅验证 asyncua 1.1.8 一个对端；未验证 node-opcua 与 open62541 的
  TransferSubscriptions / §6.7 恢复。
