# StatusChangeNotification 真实链路证据（2026-12-14，本机）

## 结论

客户端在真实 UA-TCP 链路上收到并解码了 `StatusChangeNotification`（NotificationData TypeId 820），
状态码 `2148139008` = `0x800B0000` = `Bad_Timeout`，坏状态位断言通过：

```
StatusChange: status=2148139008 PASS
```

## 复现命令

```
OPCUA_STATUSCHANGE=1 python scripts/run_test_server.py
moon run examples/live_subscription --target native
```

日志：`01-live_subscription.log`（客户端输出）、`02-server-trace.log`（受控服务端发送轨迹）。

## 之前为什么拿不到

两个独立原因叠加，都不是客户端缺陷：

1. `asyncua` 1.1.8 的 `InternalSubscription.has_published_results()` 只检查
   `_startup` / `_triggered_datachanges` / `_triggered_events`，**不检查
   `_triggered_statuschanges`**。状态变更入队后不会被自身的发布判定看见，只能等 KeepAlive
   计数溢出或订阅生命周期到期，而后者在 `internal_subscription.py:141` 之后会直接停掉订阅
   （源码自带注释「this will never be send since we do not have publish request anyway」）。
2. 即使补上发布判定，客户端在读取 DataChange 的那一轮也可能先把首个状态变更响应读走——那一轮
   只检查 `items`，不调用 `status_change()`，于是 body 被解码但没人消费。

## 对端改了什么，客户端没改什么

`scripts/run_test_server.py` 的 `OPCUA_STATUSCHANGE=1` 分支新增两处**对端侧**补丁：

- `InternalSubscription.has_published_results`：队列里有状态变更时返回 True，让正常发布循环
  用客户端已经在飞的 Publish 把它带出去。编码与发送仍走 asyncua 自己的
  `_pop_triggered_statuschanges` → `forward_publish_response`。
- 触发节奏从「1.5 s 触发一次」改为「自建订阅后每 0.8 s 触发一次，共 4 次」，让监听窗口内
  至少有一次落在客户端等待状态变更的那一轮。

客户端 `examples/live_subscription/main.mbt` 本轮**未改动**：它原本就有
「6 s 窗口内同时等 Event 与 StatusChange」的分支，缺的只是对端根本发不出来。

## 这证明了什么，没证明什么

证明了：NotificationData TypeId 820 的解码、`Status` 坏状态位判定、以及
「Publish 响应里可以同时携带 StatusChange 与 DataChange/Event 多个 body」这条链在真实
UA-TCP 报文中成立（`02-server-trace.log` 的 seq=4、seq=5、seq=7 都是多 body 响应）。

没证明：服务端侧的 StatusChange 生成策略（何时该发、发什么状态码）不属于客户端范围，本项目
不作承诺；这里的状态码由受控对端固定写入 `BadTimeout`，只用于驱动客户端解码路径。
