# 通知队列溢出与重排队列溢出转 FailBack（2026-12-18）

日期：2026-12-18
基线版本：moon-opcua-client 0.10.8（基线提交为 0.10.7 发布提交 `29a4ae7`）
对端：受控 asyncua 1.1.8 服务器 `scripts/run_test_server.py`，端点 `opc.tcp://127.0.0.1:4840`
客户端：`examples/live_queue_overflow`（`moon run examples/live_queue_overflow --target native`）
编排：`scripts/run_queue_overflow_harness.py`

## 规范依据（条文先核对再写）

核对对象：OPC Foundation 参考规范 OPC 10000-4（Part 4 Services）v1.05.07 markdown 原文
（`https://reference.opcfoundation.org/specs/OPC-10000-4/v1.05.07/`）。

- §5.13.1.5 Queue parameters：
  "When the queue is full and a new Notification is received, the Server either discards
  the oldest Notification and queues the new one, or it replaces the last value added to
  the queue with the new one... If a Notification is discarded for a DataValue and the
  size of the queue is larger than one, then the Overflow bit (flag) in the InfoBits
  portion of the DataValue statusCode is set... If the queue size is one, the queue
  becomes a buffer that always contains the newest Notification... The discard policy is
  ignored if the queue size is one."
- §7.21 Table 140 MonitoringParameters：`queueSize` 的 0 或 1 按数据监控项默认队列
  大小 1 接受（revisedQueueSize=1）；大于 1 时是 FIFO 队列；"In the case of a queue
  overflow, the Overflow bit (flag) in the InfoBits portion of the DataValue statusCode
  is set in the new value."；`discardOldest` TRUE 表示丢弃最旧，FALSE 表示替换队列中
  最后一个值。
- §7.25.2 Table 161 DataChangeNotification：当 MonitoredItem 队列缓冲达到上限并
  清除数据、且队列大小大于 1 时，新值的 DataValue StatusCode InfoBits 置 Overflow
  位（"If not every detected change has been returned since the Server's queue buffer
  for the MonitoredItem reached its limit and had to purge out data and the size of
  the queue is larger than one, the Overflow bit in the DataValue InfoBits of the
  statusCode is set."）。
- §7.38 Table 176/177 StatusCode InfoBits：InfoBits 0:9，InfoType 位于 10:11（DataValue
  为 01），**Overflow bit 为 bit 7**，且 "shall only be set if the MonitoredItem queue
  size is greater than 1"。
- **与队列溢出无关的核对结论**：§5.14.6.3 Table 93 Republish 的
  `Bad_MessageNotAvailable` 原文是 "The requested message is no longer available."，
  它是 Republish（重传已丢失 NotificationMessage）的返回码，不用于 MonitoredItem
  队列溢出；§7.25.4 / Table 163 StatusChangeNotification 是订阅级状态变化
  （如 `Bad_Timeout` / `Good_SubscriptionTransferred`），不是逐监控项队列溢出。
  OPC 10000-4 没有「队列溢出产生 StatusChangeNotification」或「队列溢出返回
  Bad_MessageNotAvailable」的条款；本证据不把这两者写成溢出行为。

## 夹具边界（哪些是 asyncua 真实行为，哪些是本库侧判定）

- 服务器是**未修改的**受控 asyncua 1.1.8 栈（`scripts/run_test_server.py`）经真实
  UA-TCP 通信，客户端走真实服务编码/解码；不是 UA-TCP 桩，不是模拟器。
  `ns=2;s=Demo.Temperature` 是服务器上真实的可写 Double 节点。
- **asyncua 1.1.8 真实行为**：`asyncua/server/internal_subscription.py`
  `_enqueue_event`（第 271–275 行）为 `if size != 0 and len(queue[mid]) >= size:
  queue[mid].pop(0)` 后再 `append(eventdata)`；它不区分 `discardOldest`，也从不置
  Overflow 位。队列大小 1 时只保留最新通知，恰好符合 §5.13.1.5 的 size-one 规则
  （且 §7.38 要求此情形 Overflow 位不得置位）。`_pop_publish_result`（第 182–186 行）
  的 `_notification_seq` 从 1 开始，只有 NotificationMessage 携带非空 NotificationData
  时才自增；keep-alive 不带通知体，因此重复上一次序号（本证据中为 3）。
- **本库侧判定**：
  - Phase 1 的客户端断言由本库的 `NotificationTracker` 与 `BoundedNotificationQueue`
    给出：收到初始值 23.5（序号 1）后，在一个 800 ms 发布间隔内连写 30.1/30.2/
    30.3/30.4，下一次 Publish 只带回 30.4、Status Good（0x0）、Overflow 位为 0，
    序号 1→2、`delta=+1`，`NotificationTracker::record` 判定 `Accepted`，不是
    `SkippedAhead` 或 `Stale`；两批通知入客户端分桶队列后 `pending_count=2`、
    `dropped_oldest=0`，`FailBack` 探针计数为 0。这说明 asyncua 的真实溢出是服务端
    保留最新值，不会在通知序列号上留下跳跃，也不会触发本库的 FailBack。
  - Phase 2 的客户端断言针对本库 0.10.8 起的行为：`PendingPublishRegistry` 在
    `Requeue` 策略、容量 1 下，第一个超时周期进入重排队列（`Requeue`，`requeued=1`），
    第二个超时周期使有界重排队列超上限：该超额周期从 outstanding 移除、计为一次
    FailBack，并返回容量错误 `clientcore: requeue queue full`；已入队的第一个条目
    保持原 handle、标签 `publish-a` 与 body。两个超时都是真实 socket 在 150 ms
    接收期限内未等到服务器发布 tick（服务器按 800 ms 发布间隔应答）造成的。
  - 两条迟到的 keep-alive PublishResponse 被消费后，同一通道继续完成
    `DeleteSubscriptions`（Good）与关闭会话，证明溢出后通道未被破坏。
- **未在本证据中声称覆盖**：asyncua 1.1.8 不会在队列大小大于 1 时置 Overflow 位，
  也不会实现 `discardOldest=false` 的「替换最后一个值」语义，故队列大于 1 时的
  Overflow 位/替换最近值服务端行为无法在本真实栈上构造；本证据只断言 queueSize=1
  时按 §5.13.1.5/§7.38 必须保持 Overflow 位为 0 且只保留最新值，不把未构造的
  服务端 Overflow 位置位写成已覆盖。

## 断言与原始日志

Client `02-client.log` 逐行（`exit_code=0`）：

| 阶段 | 客户端日志行（逐字） | 含义 |
|---|---|---|
| 建监控项 | `[queue-overflow] monitored item created: queue_size=1 discard_oldest=true sampling_interval=50.0` | 真实 `CreateMonitoredItems`，queueSize=1 |
| 序列号 | `[queue-overflow] notification sequence before=1 after=2 delta=1` | 溢出前后 NotificationMessage 序号差为 +1（无跳跃） |
| 服务端队列溢出 | `[queue-overflow] monitored item queueSize=1 overflow: newest-only value=30.4, status=0x0 overflow_bit=0, seq delta=+1 tracker=Accepted PASS` | 只收到最新值 30.4，Good 状态且 Overflow 位为 0 |
| 客户端分桶队列 | `[queue-overflow] client queue accepted batches: initial=1 overflow=1 pending=2 dropped_oldest=0 PASS` | 两批整批入队，无丢最旧、无 FailBack |
| 序列号判定 | `[queue-overflow] server queue overflow did not skip notification sequences: no SkippedAhead/Stale, failed_back=0 PASS` | tracker 判定 Accepted |
| 第一次超时 | `[queue-overflow] requeue timeout 1: disposition=Requeued requeue_pending=1 failed_back=0` | Requeue 入有界队列 |
| 迟到 keep-alive 1 | `[queue-overflow] keepalive after timeout 1: sequence=3 no notification body` | 消费迟到响应，通道可用 |
| 重排队列溢出 | `[queue-overflow] requeue overflow: second timeout error=clientcore: requeue queue full failed_back=1 requeue_pending=1 PASS` | 超上限转 FailBack 并返回容量错误 |
| 迟到 keep-alive 2 | `[queue-overflow] keepalive after timeout 2: sequence=3 no notification body` | 再消费一条迟到响应 |
| 归属保序 | `[queue-overflow] requeue order and attribution preserved: entries=1 tag=publish-a PASS` | 已入队条目 handle/标签/body 未被挤占 |
| 通道可用 | `[queue-overflow] channel still usable after requeue overflow: subscription deleted PASS` | 真实 `DeleteSubscriptions` Good |
| 总结 | `[queue-overflow] queue overflow FailBack PASS` | 示例整体通过 |

Harness `03-harness.log`：`queue overflow harness: PASS`。Harness 同时断言全部
`[queue-overflow]` 行与动态序号格式、客户端退出码 0、受控服务器日志无 traceback
（`scripts/run_queue_overflow_harness.py`）。

## 复现

```powershell
# 方式一：直接跑 harness（自动起停受控服务器并断言全部标记）
python scripts/run_queue_overflow_harness.py

# 方式二：分步
python scripts/run_test_server.py
# 另一终端（仓库根）
moon run examples/live_queue_overflow --target native
```

CI 的 `live-interop` job 新增 step `Notification queue overflow and requeue FailBack`
执行 harness 并逐行 grep 上表中的静态断言行（动态序号行由 harness 正则校验）。

## 文件

- `01-server.log`：受控 asyncua 1.1.8 服务器启动就绪行（Demo.Temperature=23.5）。
- `02-client.log`：`moon run examples/live_queue_overflow --target native` 原始输出与 `exit_code=0`。
- `03-harness.log`：`python scripts/run_queue_overflow_harness.py` 的通过摘要。
