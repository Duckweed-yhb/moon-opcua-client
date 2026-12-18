# 通知队列 discardOldest=false 真实链路证据（2026-12-19，0.10.13）

## 结论

在受控 asyncua 1.1.8 真实栈上，`examples/live_queue_overflow` Phase 4 在同一订阅、
同一 800 ms 发布间隔内用 4 次写入（50.1/50.2/50.3/50.4）同时打满两个 `queueSize=2`
监控项，对比两种丢弃策略：

- handle=2（`discardOldest=true`）：保留最新两个值 `50.3`、`50.4`，均带 Overflow
  InfoBits bit 7（`0x80`）。
- handle=3（`discardOldest=false`）：保留最旧值 `50.1`（bit 0），队尾被最新值 `50.4`
  替换且 `50.4` 带 bit 7；客户端打印 `discardOldest=false policy: oldest_kept=50.1
  replaced_last=50.4 overflow_bit=1 dropped=2 PASS` 与两策略对比行。
- 随后写入 `51.5` 并 Publish：三个监控项（handle=1/2/3）各收到 1 条 `value=51.5`、
  `overflow_bit=0` 的通知（`wrote=51.5 received=3 overflow_bit=0 PASS`），
  `DeleteSubscriptions` Good。

## 规范依据（OPC 10000-4 v1.05.07）

- §5.13.1.5 Queue parameters："If discardOldest is FALSE, the last value added to the
  queue gets replaced with the new value. The new value gets the flag set to indicate
  the lost values in the next NotificationMessage."
- 同一节："If the queue size is one ... The discard policy is ignored if the queue
  size is one."；§7.38 Table 177：Overflow bit 仅在 `queueSize > 1` 时置位。

## 夹具边界

- 服务器是 `scripts/run_test_server.py` 启动的真实 asyncua 1.1.8 栈，受控开关
  `OPCUA_QUEUE_OVERFLOW=1`；真实 asyncua 路径负责 enqueue/pop/发布与通知编号，
  不是 UA-TCP 桩。
- stock asyncua 1.1.8 的 `InternalSubscription._enqueue_event` 忽略 `DiscardOldest`，
  对任何队列大小都 `pop(0)` 且从不设置 Overflow 位。受控夹具在真实队列已满时：
  计数丢弃、给 `queueSize > 1` 的新值置 bit 7，并在 `discardOldest=false` 时按
  §5.13.1.5 用新值替换队尾（`existing[-1] = new_event`）。
- 因此「`discardOldest=false` 保留最旧、替换队尾」的**策略行为**由受控夹具按规范实现
  并观测；不声称 stock asyncua 原生实现该策略。真实链路的帧、会话、订阅与发布
  循环均为 asyncua 原生。
- 服务端日志（`02-server.log`）独立记录 `mid=114 queue_size=2
  discard_oldest=False dropped=1 overflow_bit=1 value=50.3` 与 `dropped=2 ...
  value=50.4`；同日志的 `mid=113 discard_oldest=True` 行显示同一批写入下两种策略的
  丢弃计数与置位一致。

## 客户端输出关键行（`01-harness.log`，exit_code=0）

```text
[queue-overflow] item3 created: handle=3 queue_size=2 discard_oldest=false sampling_interval=50.0
[queue-overflow] item3 initial: handle=3 value=41.5 overflow_bit=0 PASS
[queue-overflow] discardOldest=false notification: handle=3 queue_size=2 value=50.1 overflow_bit=0 dropped=2
[queue-overflow] discardOldest=false notification: handle=3 queue_size=2 value=50.4 overflow_bit=1 dropped=2
[queue-overflow] discardOldest=false policy: oldest_kept=50.1 replaced_last=50.4 overflow_bit=1 dropped=2 PASS
[queue-overflow] discard policy contrast: discardOldest=true keeps 50.3,50.4; discardOldest=false keeps 50.1,50.4 PASS
[queue-overflow] discardOldest=false recovery notification: handle=1 value=51.5 overflow_bit=0
[queue-overflow] discardOldest=false recovery notification: handle=2 value=51.5 overflow_bit=0
[queue-overflow] discardOldest=false recovery notification: handle=3 value=51.5 overflow_bit=0
[queue-overflow] discardOldest=false recovery after server consume: wrote=51.5 received=3 overflow_bit=0 PASS
[queue-overflow] queue overflow discardOldest=false PASS
queue overflow harness: PASS
```

`scripts/run_queue_overflow_harness.py` 新增 Phase 4 静态行断言，并核对服务端日志中
`discard_oldest=False` 的溢出行带 `overflow_bit=1` 且新值为 `50.3`/`50.4`；失败抛
`RuntimeError` 非零退出。

## 复现

```powershell
python scripts/run_queue_overflow_harness.py
```

## 文件

| 文件 | 内容 |
|---|---|
| `01-harness.log` | Phase 1–4 完整客户端输出 + `queue overflow harness: PASS` + `exit_code=0` |
| `02-server.log` | 受控 asyncua 1.1.8 服务器日志（含 `discard_oldest=False` 的 `mid=114` 溢出行） |
| `README.md` | 规范依据、夹具边界、断言与限制 |

## 未覆盖 / 边界

- `queueSize=1` 下 Overflow bit 置位仍不可构造（§7.38 禁止；仅验证 bit 必须为 0）。
- 服务器队列溢出与客户端 `FailBack` 不是因果关系（`FailBack` 是 Publish 超时策略）；
  Phase 4 的恢复验证沿用服务端消费后写入新值。
- 未构造被动丢帧；未在 node-opcua/open62541 上验证订阅队列丢弃策略。
