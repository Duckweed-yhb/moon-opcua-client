# 本期贡献与验证（moon-opcua-client）

一页读完：这个项目本期做了什么、怎么验证、边界在哪。数字均为本机实测，随源码更新重记。

能力状态口径（Supported / Partial / Planned / Out of scope）以 [CONFORMANCE.md](CONFORMANCE.md)
第 4.1 节为准：标 Supported 的条目必须同时具备 MoonBit 实现、自动测试与真实服务器互操作证据；
只有单测或只有部分字段的条目记 Partial，不记作 Supported。

## 赛前基线

0.2.0 之前已完成：UA-TCP 分帧与重组、SecureChannel 握手与序号、Session 建立/关闭、Browse 与 BrowseNext 分页、Read / Write 单值与多值、服务超时映射、受控 asyncua 服务器上的读写互操作。这一层已经"能连能读"，但缺生命周期这一维度：订阅建起来之后怎么删、删完还漏不漏通知、链路掉了怎么恢复，都没有可复现的验证。

## 本期新增（按公开能力列）

1. **订阅全生命周期可验证**：`live_subscription_lifecycle` 在一次连接内走完 CreateSubscription → CreateMonitoredItems → 首条 DataChange → DeleteSubscriptions → 删除后静默观察，五个环节各自打日志标记，`run_subscription_lifecycle_harness.py` 逐项断言而不是"跑完不报错就算过"。
2. **重连与回放闭环**：KeepAlive 空闲超时接 `SubscriptionLiveness` → `ReconnectPlanner` 退避重连，重连后重建 SecureChannel、Session、订阅与监控项（`live_liveness`）；超时请求按 Requeue 策略连同原始 body 与归属标签入有界队列，重连后分配新 RequestHandle、重编码、重新武装 deadline 并按序回放（`live_requeue`）。
3. **通知层语义**：序列号去重/陈旧/跳跃区间上报；队列按监控项分桶、桶满丢最旧（对应 `discardOldest`）；单次 Publish 通知数超上限整批拒绝，不静默丢跨项事件；`PublishResponse::matches_subscription` 校验归属，防串订阅。
4. **传输层边界可复现**：本地桩 harness 覆盖连接 deadline、握手期对端关闭、半帧截断；明确声明桩不协商安全策略，TLS/策略失败模式不在覆盖内。
5. **CI 覆盖**：`live-interop` job 现在串行跑三套 harness（重连、重放、订阅生命周期），复用 127.0.0.1:4840 避开端口冲突。

## 验证命令与实测数字

```
moon fmt --check                             # 无改动
moon check --target all                      # native/js/wasm/wasm-gc 全通过
moon test --target all                       # native 126/126，js/wasm/wasm-gc 各 125/125
python scripts/run_subscription_lifecycle_harness.py   # PASS
```

生命周期实跑输出（本机 2026-12-08）：

```
Subscription created: id=78
Monitored item created: id=112
DataChange: client_handle=1 value=23.5
Subscription deleted: status=Good
Post-delete silence: observed 1 of up to 2 rounds, 0 notifications after delete (2000 ms budget)
subscription lifecycle harness: PASS
```

注意最后一行口径：删除后首轮 Publish 在 1000 ms 接收超时后提前结束，实际只观察到 1 轮，所以写"2000 ms 预算内的有界观察"，**不宣称服务端队列已彻底清除**。

## 自研与复用边界

按源码行数（`_build`、`.mooncakes` 不计）：UA-TCP 878 + SecureChannel 438 + services 3961 + clientcore 2477 + transport 248 = 8002 行自研；`uabinary` 适配层 459 行，约占 5.4%。复用的只有 Variant / DataValue / StatusCode 编解码；NodeId 四种编码形式、帧头与分块、序号与安全头、全部服务结构、会话与连接状态机均为本地实现，详见 README「自研与复用的边界（答辩口径）」与 `PROVENANCE.md`。

## 未覆盖边界

- **安全策略**：只跑 `SecurityPolicy None`；签名/加密通道、证书校验、用户名口令认证未实现，也未进入 CI。
- **服务覆盖**：Browse/BrowseNext/Read/Write/Subscription 之外的服务（HistoryRead、Method Call、TranslateBrowsePaths 等）未做。
- **订阅深度**：不支持多订阅并发隔离下的队列上限调优、不支持 Event 通知与 StatusChange 通知，只做 DataChange。
- **删除后语义**：只证明观察窗口内无通知，不证明服务端队列被清空；服务端（asyncua 1.1.8）行为为准。第二独立实现交叉验证本轮未执行：node-opcua 为首选尝试，open62541 待 docker/cmake 工具链，详见 CONFORMANCE.md 附录。
- **删除后首轮提前结束**：接收超时 1000 ms 是客户端侧设置，换成更短/更长的窗口结论会变，报告里按窗口口径陈述而非绝对结论。
