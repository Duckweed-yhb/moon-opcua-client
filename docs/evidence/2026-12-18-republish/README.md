# Republish 真实链路证据（2026-12-18，0.10.11）

## 结论

在未改协议行为的受控 asyncua 1.1.8 服务器上，客户端把一条真实 DataChange 经 Publish 收到后，
按序号 `Republish` 取回的通知消息与原始消息**逐字段相同**：序号、PublishTime、NotificationData 条数
一致，ServiceResult 为 Good；服务器日志独立记录 `re-publishing ack 1`。同一序号再取一次与取一个从未
发送的序号（901）时，该服务器返回空 `NotificationMessage` 且 ServiceResult 仍为 Good，客户端把这两个
答案原样记录下来，未伪造 `Bad_MessageNotAvailable`。

## 依据

- OPC 10000-4 v1.05.07 §5.14.6 Republish：按 `SubscriptionId` + `RetransmitSequenceNumber` 重新投递一条
  已发送的通知消息；§5.14.6.3 Table 93 中 `Bad_MessageNotAvailable`（0x807B0000）是「该序号的消息已不可
  取」时的返回码。
- TypeId：RepublishRequest 832、RepublishResponse 835（asyncua `ua/object_ids.py`、
  `standard_address_space_services.py` 一致）。

## 实测链路

1. `scripts/run_test_server.py` 起受控 asyncua 1.1.8（`OPCUA_REPUBLISH_TRACE=1`，仅提升
   `asyncua.server.internal_subscription` / `subscription_service` 的日志级别；协议行为未改）。
2. `examples/live_republish`：HEL/ACK → OpenSecureChannel → CreateSession → ActivateSession →
   CreateSubscription（500 ms 发布间隔）→ CreateMonitoredItems（`Demo.Temperature`，采样 100 ms，
   QueueSize 1）→ 写 `77.5` 触发 DataChange → Publish（不带确认）→ 得序号 1。
3. `Republish(1)`：ResponseHeader Good，NotificationMessage 的序号 / PublishTime / 条数与第 2 步收到的一致。
4. `Republish(1)`（第二次）与 `Republish(901)`：ServiceResult Good + 空 NotificationMessage（序号 0、0 条）。
5. DeleteSubscriptions（Good）→ CloseSession。

## 文件

| 文件 | 内容 |
|---|---|
| `01-republish-harness.log` | harness 完整输出：客户端逐行结果 + 三个断言 + `republish harness: PASS` |
| `02-server.log` | 服务端日志：`re-publishing ack 1 in subscription Subscription(id:78)`、两次 `Error request to re-published non existing ack 1 / 901` |

复跑：

```powershell
python scripts/run_republish_harness.py
```

（需要装好 asyncua 1.1.8 的 Python 环境；harness 自己起停服务器。）

## 没证明什么

- **没证明 `Bad_MessageNotAvailable` 的真实返回**：asyncua 1.1.8 的 `InternalSubscription.republish`
  命中即 `pop`，未命中直接返回空 `NotificationMessage` 而不置坏码，因此该分支只由解码器保留坏码的白盒
  测试覆盖，CONFORMANCE §4.5 该行按 Partial 记录。
- **没证明服务端重传窗口/过期语义**：上游没有可配置的重传保留时间，本次只能看「取一次成功、再取为空」。
- **没证明其他实现的 Republish 行为**：open62541 与 node-opcua 路径本次未跑 Republish。
