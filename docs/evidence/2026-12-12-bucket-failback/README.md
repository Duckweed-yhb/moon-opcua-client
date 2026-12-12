# 2026-12-12 分桶队列与 FailBack（本机真实链路）

受控服务器：asyncua 1.1.8，`scripts/run_test_server.py`，端点 `opc.tcp://127.0.0.1:4840`，
`SecurityPolicy None` + 匿名。客户端：Native 后端，`examples/live_subscription`，
编排脚本 `scripts/run_subscription_bucket_harness.py`。

## 结论

| 断言 | 证据（`01-live_subscription.log`） |
|---|---|
| 多渠道分桶：同一订阅下两个监控项各占一个桶 | `Monitored item created: id=112`（Temperature，handle 1）、`Pressure monitored item created: id=113`（Pressure，handle 2） |
| 桶满只丢本桶最旧，不挤占其他桶 | `Bucket overflow: dropped_oldest=1 in the Temperature bucket, Pressure bucket intact PASS`；代码断言 `dropped_oldest()==1` 且 drain 后 Pressure 桶的条目仍在 |
| FailBack 在真实 socket 超时后返回明确失败 | `FailBack after a real socket timeout: failed_back=1 PASS`；Publish 已写出，接收超时 150 ms 触发，`on_timeout` 返回 `FailedBack`，`failed_back_count()==1` |
| 超时后迟到的 keep-alive 响应被消费，通道继续可用 | 其后 `Subscription deleted` 成功 |

## 复现

```sh
python scripts/run_subscription_bucket_harness.py
```

该 harness 已串入 CI 的 `live-interop` job。

## 边界

- 桶里的条目由示例的宿主循环喂入（示例自己收发 Publish），不是长期驻留的接收循环；
  `CONFORMANCE.md` §4.6 把这一行标为「宿主侧接线已在示例里跑通，生产级常驻循环仍属调用方职责」。
- 只覆盖 `SecurityPolicy None`；FailBack 的判定用真实 socket 超时，不是受控时钟。
- 溢出只演示单桶丢最旧 + 跨桶不挤占；未覆盖「单次 Publish 通知数超上限整批拒绝」的真实链路
  （该路径仍只有单测，见 CONFORMANCE.md §4.6）。
