# 2026-12-15 分桶队列的常驻接收循环与单批超限整批拒绝

本目录记录 `examples/live_subscription` 在受控 asyncua 1.1.8 服务器上的常驻接收循环：
通知队列不再是「写一次、读一次、逐条 `enqueue`」的单次喂入，而是由 `resident_receive_loop`
持续待在 Publish 接收路径上，每批通知整批走 `BoundedNotificationQueue::accept_batch`。
覆盖 `CONFORMANCE.md` §4.6 的两行与 §8 第 4 项「分桶队列从常驻接收循环喂入」。

## 环境与命令

| 项 | 值 |
|---|---|
| 采集时间 | 2026-12-15T14:12:52+08:00 |
| 服务器 | `python scripts/run_test_server.py`，asyncua 1.1.8，`SecurityPolicy None`，`opc.tcp://127.0.0.1:4840` |
| 客户端 | `moon run examples/live_subscription --target native` |
| 编排 | `python scripts/run_subscription_bucket_harness.py` |
| 原始日志 | [`01-live_subscription.log`](./01-live_subscription.log) |
| 退出码 | 0 |

## 两段窗口的断言

**窗口一：桶满只丢本桶最旧（桶长 2、不 drain，两个监控项 Temperature=handle 1、Pressure=handle 2）**

```
Resident receive loop: publishes=3 max_batch=2 rejected=0
Bucket overflow: dropped_oldest=1 in the Temperature bucket, Pressure bucket intact PASS
```

`resident_receive_loop` 每轮写一次 `Demo.Temperature`、读一次 PublishResponse，把该响应携带的
整批通知交给 `accept_batch`。3 次 Publish 后 Temperature 桶溢出（`dropped_oldest=1`），
`drain()` 里 Pressure 桶的条目（`client_handle=2`）仍在——溢出只丢本桶最旧。

**窗口二：单批超限整批拒绝（同一订阅新增第三个监控项 handle 3，仍监控 Temperature）**

```
Pair monitored item created: id=115
Batch above per-Publish cap rejected whole: clientcore: Publish batch 2 exceeds per-Publish cap 1 PASS
Single-batch cap: batch rejected whole, pending unchanged PASS
```

新增的 handle 3 让一次写入产生两条通知，同一个 PublishResponse 的 `notification.items` 长度为 2。
队列给的第二组限额是 `NotificationLimits::new(4, 1)`（每 Publish 上限 1 条），`accept_batch`
返回明确错误而不是静默丢一条；循环在每次拒绝后立刻断言 `pending_count()` 相对调用前**未变**，
整批都没有入队。

## 这份证据能推到哪、不能推到哪

- **能推**：真实 DataChange 流量下，常驻接收循环里的 `accept_batch` 同时兑现两条规则——
  桶满只丢本桶最旧（不挤占他桶）与单批超限整批拒绝（队列不被部分写入）。
- **能推**：同一次运行里 500 ms 发布周期、3 个监控项的订阅仍能正常收通知、删除与 FailBack 断言
  保持通过（`FailBack after a real socket timeout: failed_back=1 PASS` 仍在日志末尾）。
- **不能推**：生产级独立接收任务/线程的行为。循环由示例宿主进程驱动，只是从「单次喂入」改成
  「常驻接收循环」；示例仍是单连接、单订阅。
- **不能推**：队列入队速率的性能特征；分桶仍是线性查找（§7 已写明）。
- **CI**：`scripts/run_subscription_bucket_harness.py` 已在 CI `live-interop` 里，本次给它加了
  `Resident receive loop:`、`Pair monitored item created:`、
  `Batch above per-Publish cap rejected whole:`、`Single-batch cap: ...` 四条 grep 断言。

## 复现

```sh
python scripts/run_test_server.py            # 终端一
moon run examples/live_subscription --target native   # 终端二
# 或一条命令：
python scripts/run_subscription_bucket_harness.py
```
