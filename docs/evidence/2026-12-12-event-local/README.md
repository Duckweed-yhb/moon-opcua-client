# 2026-12-12 事件通知（真实链路）与 StatusChange 当日现状

> 历史快照：本文记录 2026-12-12 当日状态。StatusChangeNotification 已于 2026-12-14 补齐真实链路，
> 见 `docs/evidence/2026-12-14-statuschange-local/`；下文「只有单测」的表述仅代表当日。

受控服务器：asyncua 1.1.8，`scripts/run_test_server.py`，端点 `opc.tcp://127.0.0.1:4840`，
`SecurityPolicy None` + 匿名。客户端：Native 后端，`examples/live_subscription`，
编排脚本 `scripts/run_subscription_bucket_harness.py`（已串入 CI `live-interop`）。

## 结论

| 断言 | 证据（`01-live_subscription.log`） |
|---|---|
| 事件订阅：在 Server 对象（ns=0;i=2253）的 EventNotifier（属性 12）上建监控项，携带 EventFilter 的 5 条 select clause | `Event monitored item created: id=113` |
| 客户端解码真实 EventNotificationList 并按 select 顺序取字段 | `Event: fields=5 severity=500 source=Demo message=Demo over-temperature PASS` |
| 字段断言内容 | 事件类型为 NodeId、Severity=500（≥100）、SourceName=`Demo`、Message 含 `over-temperature` |
| 状态变化通知（StatusChangeNotification） | **未在真实链路拿到**：服务器侧 `trigger_statuschange` 已触发（服务器日志 `statuschange fixture: triggering for subscription 78`），但 asyncua 1.1.8 始终没有把该通知交给客户端 |

## 当日为什么 StatusChange 只有单测

asyncua 自己的订阅代码在到期分支上写着
「FIXME this will never be send since we do not have publish request anyway」
（`asyncua/server/internal_subscription.py`），我们另加的受控触发
（`OPCUA_STATUSCHANGE=1` 时对每个新订阅延迟 1.5 s 调
`monitored_item_srv.trigger_statuschange(BadTimeout)`）也只进了服务器的
`_triggered_statuschanges` 队列，连续发布 6 秒仍未出现在任何 PublishResponse 里。
因此解码路径（`decode_status_change_body`）保持「已有实现 + 单测」，
`CONFORMANCE.md` §4.5 与 `docs/ROADMAP.md` 里都按「无真实链路证据」记录。

## 复现

```sh
python scripts/run_subscription_bucket_harness.py
```

`01-live_subscription.log` 是 2026-12-12 本机一次完整运行的原始输出。
