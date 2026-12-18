# 通知队列溢出 InfoBits、FailBack 与恢复（2026-12-19，0.10.12）

本目录记录 `moon-opcua-client` 0.10.12 在受控 asyncua 1.1.8 真实栈上扩展示例
`examples/live_queue_overflow`（Phase 3）的本地运行结果：同一订阅下两个监控项
（`queueSize=1` 与 `queueSize=2`，`discardOldest=true`）在一次发布间隔内被连写 4 次打满，
客户端打印每条通知的 Overflow bit（InfoBits bit 7）、被丢弃计数、进入 `FailBack`
策略后的行为、服务端消费一次后再写入的恢复结果。全部走真实 UA-TCP，不是桩。

## 规范依据（OPC 10000-4 v1.05.07 原文核对）

- §5.13.1.5 Queue parameters：
  "If a Notification is discarded for a DataValue and the size of the queue is larger
  than one, then the Overflow bit (flag) in the InfoBits portion of the DataValue
  statusCode is set. If discardOldest is TRUE, the oldest value gets deleted from the
  queue and the next value in the queue gets the flag set. If discardOldest is FALSE,
  the last value added to the queue gets replaced with the new value. The new value
  gets the flag set to indicate the lost values in the next NotificationMessage."
- §7.21 Table 140 `MonitoringParameters.queueSize`：
  "0 or 1 — the Server returns the default queue size which shall be 1 as
  revisedQueueSize for data monitored items. The queue has a single entry, effectively
  disabling queuing. For values larger than one a first-in-first-out queue is to be
  used. ... In the case of a queue overflow, the Overflow bit (flag) in the InfoBits
  portion of the DataValue statusCode is set in the new value."
- §7.25.2 Table 161 DataChangeNotification Value：
  "If not every detected change has been returned since the Server's queue buffer for
  the MonitoredItem reached its limit and had to purge out data and the size of the
  queue is larger than one, the Overflow bit in the DataValue InfoBits of the
  statusCode is set."
- §7.38 Table 177 InfoBits：`Overflow` 为 bit 7，"This bit shall only be set if the
  MonitoredItem queue size is greater than 1."
- 另：§5.14.6.3 Table 93 `Bad_MessageNotAvailable`（0x807B0000）是 Republish 的返回码，
  与 MonitoredItem 队列溢出无关；Republish 行继续保持 Partial，并保持既有说明：
  asyncua 1.1.8 `InternalSubscription.republish` 命中即 `pop`，未命中直接返回空
  `NotificationMessage` 且 ServiceResult 仍为 Good，`Bad_MessageNotAvailable` 分支在
  该真实栈不可构造。

## 夹具边界（哪些是 asyncua 真实行为，哪些是受控夹具）

- 服务器是 `scripts/run_test_server.py` 启动的真实 asyncua 1.1.8 栈，经真实 UA-TCP
  与客户端交互；不是 UA-TCP 桩，也不是模拟器。受控夹具开关 `OPCUA_QUEUE_OVERFLOW=1`
  只在真实 monitored-item enqueue 路径上增加观察和 InfoBits 标记：
  - **asyncua 真实行为**：`InternalSubscription._enqueue_event`
    (`asyncua/server/internal_subscription.py`) 在队列满时执行 `pop(0)` 后再
    `append`，丢弃最旧通知；它不区分 `DiscardOldest`，也从不设置 Overflow 位。
    `_pop_publish_result` 清空队列并产生真实 NotificationMessage；本目录的丢弃计数
    来自每次真实 `pop(0)`。
  - **受控夹具补齐**：`OPCUA_QUEUE_OVERFLOW=1` 在 `enqueue_datachange_event` 前检查
    真实队列是否已满，累计每条监控项的丢弃数，并按 §5.13.1.5 / §7.21 Table 140 /
    §7.38 在新的 `DataValue.StatusCode` 置 InfoBits bit 7（`0x80`）——**仅在
    `queue_size > 1` 时置位；`queue_size = 1` 按 §7.38 必须保持 0**；`discardOldest=false`
    时按规范替换队尾（本示例只运行 `discardOldest=true`，替换语法未宣称实测）。
  - **明确未覆盖**：「`queueSize=1` 下 Overflow bit 置位」按上述条文不可构造：
    §7.38 明确禁止队列大小为 1 时置位，且 stock asyncua 1.1.8 对任何队列大小都不置位。
    因此本证据同时保留 `queueSize=1`（验证队列打满、丢弃计数、bit 必须为 0）与
    `queueSize=2`（在受控夹具按规范补齐 bit 后验证 Overflow 真的置位）；不把
    `queueSize=1` 的 bit 置位写成已覆盖。
  - **FailBack 语义**：`FailBack` 是本库 `PendingPublishRegistry` 对 Publish 请求真实
    socket 超时的处置策略，不是 OPC UA 服务器队列溢出的直接结果；本示例在同一真实会话里
    先由 4 次写入打满服务器队列，再用 150 ms 真实读超时进入 `FailBack`，随后消费迟到的
    PublishResponse（服务端消费一次），再写入新值 41.5 验证恢复。

## 实测链路与断言

1. 已有订阅（800 ms 发布间隔）上已有 `Demo.Temperature` 监控项 handle=1，`queueSize=1`；
   Phase 3 新增 handle=2，`queueSize=2`、`discardOldest=true`、采样间隔 50 ms；先经一次
   Publish 收到 item2 初始值 30.4（Overflow bit 0）并同步到发布 tick。
2. 在一次发布间隔内连写 40.1、40.2、40.3、40.4（每次 10 ms 间隔，远快于 800 ms 发布
   周期、期间不 Publish 消费）。服务端日志 `02-server.log` 记录：
   - `mid=112`（handle=1，queueSize=1）：`dropped=4`、`5`、`6` 的连续溢出行全部
     `overflow_bit=0`（含 Phase 1 累计的 3 次丢弃；本阶段净丢弃 3 次），符合 §7.38；
   - `mid=113`（handle=2，queueSize=2）：`dropped=1`/`2` 两行 `overflow_bit=1`，
     对应新值 40.3/40.4 按 §5.13.1.5 与 Table 140 置位。
3. 发送 Publish 并把 socket 接收超时设为 150 ms；在服务器下一个发布 tick 之前读超时，
   `PendingPublishRegistry::on_timeout` 在 `FailBack` 策略下返回 `FailedBack`：
   `failed_back_count()==1`、`pending_count()==0`、`requeue_pending()==0`、
   `requeued_count()==0`。
4. 消费迟到的 PublishResponse（服务器在下个 tick 返回并清空本次队列一次）：
   - handle=1：1 条通知 `value=40.4`、`statusCode=0x0`（`overflow_bit=0`）、
     `dropped=3`（4 次写入 - 1 条保留/接收）；
   - handle=2：2 条通知 `value=40.3`/`40.4`、`statusCode` InfoBits bit 7 置位
     （`overflow_bit=1`）、`dropped=2`（4 - 2）。
5. 服务端消费一次后写入新值 `Demo.Temperature=41.5`，再发一次 Publish：两个监控项各收到
   1 条 `value=41.5`、`overflow_bit=0`、`dropped=0` 的通知，序列号/订阅仍有效；
   随后 `DeleteSubscriptions` 返回 Good，通道仍可用。

客户端原始输出（`01-harness.log`，exit_code=0）关键行：

```text
[queue-overflow] item2 created: handle=2 queue_size=2 discard_oldest=true sampling_interval=50.0
[queue-overflow] item2 initial: handle=2 value=30.4 overflow_bit=0 PASS
[queue-overflow] FailBack entered: disposition=FailedBack failed_back=1 pending=0 PASS
[queue-overflow] notification: handle=1 queue_size=1 value=40.4 overflow_bit=0 dropped=3
[queue-overflow] notification: handle=2 queue_size=2 value=40.3 overflow_bit=1 dropped=2
[queue-overflow] notification: handle=2 queue_size=2 value=40.4 overflow_bit=1 dropped=2
[queue-overflow] queue overflow observed: handle=1 queue_size=1 overflow_bit=0 dropped=3 PASS
[queue-overflow] queue overflow observed: handle=2 queue_size=2 overflow_bit=1 dropped=2 PASS
[queue-overflow] recovery notification: handle=1 value=41.5 overflow_bit=0 dropped=0
[queue-overflow] recovery notification: handle=2 value=41.5 overflow_bit=0 dropped=0
[queue-overflow] recovery after server consume: wrote=41.5 received=2 overflow_bit=0 PASS
[queue-overflow] queue overflow FailBack recovery PASS
[queue-overflow] queue overflow FailBack PASS
queue overflow harness: PASS
```

`scripts/run_queue_overflow_harness.py` 启动受控服务器（`OPCUA_QUEUE_OVERFLOW=1`）并
解析示例输出：断言标记行齐全、解析到 `overflow_bit=1`、解析到 `dropped > 0`、断言进入
`FailBack` 与恢复行、并核对服务端日志确有 `queue-overflow fixture:`、`overflow_bit=1`、
`queue_size=1 ... overflow_bit=0` 与 `dropped=3`；失败抛出 `RuntimeError` 以非零退出。

## 复现

```powershell
python scripts/run_queue_overflow_harness.py
```

## 文件清单

| 文件 | 内容 |
|---|---|
| `01-harness.log` | `python scripts/run_queue_overflow_harness.py` 完整输出（含客户端全部 `[queue-overflow]` 行、`queue overflow harness: PASS`、`exit_code=0`） |
| `02-server.log` | 受控 asyncua 1.1.8 服务器日志：就绪行与 `queue-overflow fixture:` 丢弃/Overflow 位记录 |
| `README.md` | 规范条文、夹具边界、断言与未覆盖说明 |

## 未覆盖 / 边界

- `queueSize=1` 下 Overflow bit 置位不可构造（§7.38 禁止；stock asyncua 也不置位）；
  该情形仅验证队列打满/丢弃计数且 bit=0。Overflow bit 置位证据来自 `queueSize=2`
  配合受控夹具。
- stock asyncua 1.1.8 原生不写 Overflow bit、不实现 `discardOldest=false`；本证据的
  bit 置位由受控夹具按规范补齐，不声称 stock asyncua 原生具备该行为。
- 服务器队列溢出与客户端 `FailBack` 不是因果关系：`FailBack` 是 Publish 超时策略；
  本证据在同一条真实链路上依次真实触发队列打满、真实 socket 超时 FailBack 与恢复。
- 未构造被动丢帧（真实网络丢包导致 PublishResponse 丢失）；本证据是主动构造的队列溢出
  与真实超时，不声称网络丢帧自动恢复已有真实对端覆盖。
