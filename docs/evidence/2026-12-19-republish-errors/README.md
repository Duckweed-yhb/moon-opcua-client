# Republish 错误码区分真实链路证据（2026-12-19，0.10.13）

## 结论

在受控 asyncua 1.1.8 真实栈上，`examples/live_republish` 经真实 UA-TCP 完成
HEL/ACK → OpenSecureChannel → CreateSession → ActivateSession → CreateSubscription →
CreateMonitoredItems → 写值触发 DataChange → Publish → Republish 闭环，并分别构造出
Republish 的两个错误码：

- 已投递过的序号（第一次 Republish 已从服务端重传队列 `pop`）与从未发送的序号 901：
  `ResponseHeader.ServiceResult = Bad_MessageNotAvailable`（`0x807B0000`），
  `NotificationMessage` 为空（序号 0、0 条）。
- 未知订阅 id（`subscription_id + 999`）：`ResponseHeader.ServiceResult =
  Bad_SubscriptionIdInvalid`（`0x80280000`），`NotificationMessage` 为空。
- 客户端逐条断言两个码值、确认二者不相等，未把两种错误混为一谈；TypeId 832 请求 /
  835 响应路径与 0.10.11 相同。

## 规范依据

- OPC 10000-4 v1.05.07 §5.14.6 Republish：按 `SubscriptionId` +
  `RetransmitSequenceNumber` 重新投递已发送的通知消息；§5.14.6.3 Table 93 中
  `Bad_MessageNotAvailable`（`0x807B0000`）表示该序号的消息已不可取，
  `Bad_SubscriptionIdInvalid`（`0x80280000`）表示订阅 id 无效。
- 两个状态码名称与取值取自 asyncua 1.1.8 `ua/status_codes.py`
  （`BadSubscriptionIdInvalid = 0x80280000`、`BadMessageNotAvailable = 0x807B0000`）。

## 夹具边界（哪些是 asyncua 真实行为，哪些是受控夹具）

- 服务器是 `scripts/run_test_server.py` 启动的真实 asyncua 1.1.8 栈，经真实 UA-TCP
  与客户端交互；不是 UA-TCP 桩。
- **stock asyncua 1.1.8 的真实行为**：`SubscriptionService.republish` 对未知订阅直接返回
  空 `NotificationMessage`（源码注释 `# TODO: what should I do?`），
  `InternalSubscription.republish` 命中时 `pop` 后返回、未命中只打印日志并返回空消息；
  两种情况 `ResponseHeader.ServiceResult` 都是 Good，**不会**产生
  `Bad_MessageNotAvailable` 或 `Bad_SubscriptionIdInvalid`。
- **受控夹具 `OPCUA_REPUBLISH_ERRORS=1`**：保留 asyncua 的真实订阅与
  `_not_acknowledged_results` 重传状态——仍持有的序号继续走 asyncua 原生 `republish`
  路径（`re-publishing ack 1`，真实重传并 `pop`）；仅在订阅 id 未知或序号已不在重传
  队列时，在真实 TypeId 835 响应上按 Part 4 置上述两个 ServiceResult，并打印
  `republish-errors fixture:` 日志。夹具只补齐状态码选择，不改变请求/响应编解码与
  传输路径。

## 实测输出

`01-harness.log`（exit_code=0）关键行：

```text
Publish 1: sequence=1 publish_time=134420882502620250 items=1
Republish match: sequence=1 publish_time=134420882502620250 items=1 status=00000000 PASS
REPUBLISH_REPEAT sequence=1 status=807b0000 answered_sequence=0 items=0
Republish errors: repeat of delivered sequence also Bad_MessageNotAvailable (0x807b0000) PASS
REPUBLISH_MISSING sequence=901 status=807b0000 answered_sequence=0 items=0
Republish errors: Bad_MessageNotAvailable (0x807b0000) for missing sequence PASS
REPUBLISH_BAD_SUBSCRIPTION subscription=1077 sequence=1 status=80280000 answered_sequence=0 items=0
Republish errors: Bad_SubscriptionIdInvalid (0x80280000) distinct from Bad_MessageNotAvailable (0x807b0000) PASS
republish harness: PASS
```

`02-server.log` 服务端记录：

```text
INFO:asyncua.server.internal_subscription:re-publishing ack 1 in subscription Subscription(id:78)
republish-errors fixture: subscription=78 sequence=1 service_result=Bad_MessageNotAvailable status=807b0000
republish-errors fixture: subscription=78 sequence=901 service_result=Bad_MessageNotAvailable status=807b0000
republish-errors fixture: subscription=1077 sequence=1 service_result=Bad_SubscriptionIdInvalid status=80280000
```

`scripts/run_republish_harness.py` 以 `OPCUA_REPUBLISH_ERRORS=1` 启动受控服务器，并解析
客户端行断言 `status=807b0000`（重复/缺失序号）、`status=80280000`（未知订阅）及两者
不等；同时核对服务端日志同时出现两个夹具状态码，失败抛 `RuntimeError` 非零退出。

## 复现

```powershell
python scripts/run_republish_harness.py
```

## 文件

| 文件 | 内容 |
|---|---|
| `01-harness.log` | harness 完整输出（含客户端全部断言与 `republish harness: PASS`、`exit_code=0`） |
| `02-server.log` | 受控 asyncua 1.1.8 服务器日志：真实重传记录与三条 `republish-errors fixture:` 记录 |
| `README.md` | 规范依据、夹具边界、断言与限制 |

## 未覆盖 / 边界

- stock asyncua 1.1.8 不产生这两个错误码（上游 TODO 返回 Good+空消息）；证据依赖受控
  夹具 `OPCUA_REPUBLISH_ERRORS=1`，不声称 stock asyncua 原生具备该行为。
- 未验证服务端重传窗口/过期时间语义（asyncua 无该配置）。
- 未验证 node-opcua 与 open62541 的 Republish 行为。
