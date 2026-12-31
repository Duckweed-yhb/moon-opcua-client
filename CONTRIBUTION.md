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
5. **CI 覆盖**：`live-interop` job 串行跑八套链路（读写、重连、重放、订阅生命周期、坏码、KeepAlive 存活、出站多块拆分、入站多块重组），复用 127.0.0.1:4840 避开端口冲突；**已在 GitHub ubuntu runner 实跑通过**（2026-12-09 核实 run `48332788552` @ `d33f941`，17 个 step 全 success），2026-12-08 的本机等价复跑保留为历史对照。
6. **三套独立实现交叉验证**：`scripts/node-opcua/` 起 node-opcua 2.191.0 服务器，`examples/live_crosscheck` 跑通 Browse/Read/Write/回读/CloseSession；open62541 `v1.3.19` 在公开 CI 从源码构建后跑通同一组断言（端点 4842），并于 2026-12-18 在该真实服务器上跑通批量 Read 与 CreateSubscription → CreateMonitoredItems → 写值触发 DataChange → DeleteMonitoredItems → DeleteSubscriptions（`docs/evidence/2026-12-18-open62541-subscription/`）。三套栈与 asyncua 彼此完全独立。
7. **真实链路坏码**：`examples/live_badcode` + `run_read_write_badcode_harness.py` 复现 BadNodeIdUnknown（0x80340000）、BadUserAccessDenied（0x801F0000）、BadSubscriptionIdInvalid（0x80280000），坏码保留在结果中，会话在拒绝后可复用。
8. **NodeId 令牌标识符**：解码并回显 Guid、ByteString 标识符，覆盖服务端会话令牌；null nonce/count 按空值容错。
9. **Variant 数据范围补齐**：BuiltInType 0–25 标量（含 23 DataValue、24 Variant、25 DiagnosticInfo 作为 Variant 的值）、同质一维数组（含显式类型空数组）、`element_type=24` 的异构 `Variant[]` 与递归嵌套 Variant（深度上限 100 层，满足 Part 6 §5.1.9 的 100 层下限，第 101 层显式拒绝；该上限由本地构造字节的白盒测试验证，真实链路只覆盖两层嵌套）、多维矩阵均可往返；非法维度、越界值与非 24 元素型的混合类型数组显式拒绝。真实链路已覆盖 0–25 全部 26 个标量族：`examples/live_read_builtin_types` 在一次 Read 里读回 25 个节点（含 `Null`）并逐条比对发布值，其中异构 `Variant[]` 与两层嵌套 Variant 两行证据在 `docs/evidence/2026-12-15-variant-array-nesting/`，`Null` 一行在 `docs/evidence/2026-12-15-null-xmlelement/`；`XmlElement` 由 `examples/live_read_xml_element` 在 node-opcua 2.191.0 oracle 上读回（asyncua 1.1.8 没有该族的变体编码器，同一证据目录）；`live_read` 另读四类非数值标量与 Float[3]、Float[2,2]（`docs/evidence/2026-12-14-scalar-coverage/`）。矩阵指扁平值序列加独立维度数组（维度乘积等于值个数），与递归嵌套 Variant 是两件事，二者都在终态内。

## 验证命令与实测数字

```
moon fmt --check                             # 无改动
moon check --target all                      # native/js/wasm/wasm-gc 全通过
moon test --target all                       # native 273/273，js/wasm/wasm-gc 各 269/269（2026-12-31 本机实测）
python scripts/run_subscription_lifecycle_harness.py    # PASS
python scripts/run_read_write_badcode_harness.py         # PASS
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

坏码 harness 本机实跑输出（2026-12-08，asyncua 1.1.8）：

```
badcode harness: PASS (read=0x80340000, write=0x801F0000, delete=0x80280000)
```

注意最后一行口径：删除后首轮 Publish 在 1000 ms 接收超时后提前结束，实际只观察到 1 轮，所以写"2000 ms 预算内的有界观察"，**不宣称服务端队列已彻底清除**。

## 自研与复用边界

复用的只有 `oilleelssq-wq/moonua@0.3.0` 的 Variant / DataValue / StatusCode 编解码原语；NodeId 四种编码形式、帧头与分块、序号与安全头、全部服务结构、会话与连接状态机均为本地 MoonBit 实现。职责边界以源码目录和 `PROVENANCE.md` 为准，不使用会随测试拆分变化的历史行数作为归属证明。

## 未覆盖边界

- **安全策略**：只跑 `SecurityPolicy None`；签名/加密通道、证书校验、用户名口令认证未实现，也未进入 CI。
- **服务覆盖**：`Browse/BrowseNext/Read/Write/Subscription` 与 `TranslateBrowsePathsToNodeIds`（0.12.0，TypeId 554/557，真实链路见 `docs/evidence/2026-12-31-translate-browse-paths/`）之外的服务（HistoryRead、Method Call 等）未做；该服务仅 asyncua 1.1.8 一栈验证，`Bad_NodeIdUnknown`/`Bad_BrowseNameInvalid` 与远端目标仅白盒夹具。
- **订阅深度**：不做多订阅并发隔离下的队列上限调优；Event 与 StatusChange 两类通知都有真实链路——事件监控见 `docs/evidence/2026-12-12-event-local/`，状态变更见 `docs/evidence/2026-12-14-statuschange-local/`，两者自 `0.7.0` 起随版发布。
- **删除后语义**：只证明观察窗口内无通知，不证明服务端队列被清空；服务端（asyncua 1.1.8）行为为准。第二实现 node-opcua 2.191.0 已本机交叉验证；第三实现 open62541 `v1.3.19`（端口 4842）**已在公开 CI 从源码构建并跑通同一组断言**（run `48308550400` @ `e4fe801`，artifact `open62541-crosscheck-log`），2026-12-17 起开发机也用 VS 2022 BuildTools `cl.exe` + 便携 CMake 3.31.6 在 ASCII 工作目录从同 tag 源码本机构建并运行（`docs/evidence/2026-12-17-browse-next-stale-cp/`）；2026-12-18 起同一 oracle 新增 `Demo.Pressure`/`Demo.Humidity` 节点并在该真实服务器上跑通订阅闭环与多节点批量 Read（`docs/evidence/2026-12-18-open62541-subscription/`），`docker/` 备用路径节点集不匹配、仍未执行，详见 CONFORMANCE.md 附录。
- **多块拆分与重组**：发送侧已支持把大 MSG 拆为 `C` 中间块 + `F` 终块；入站重组侧按序聚合跨块正文并校验序号连续、RequestId 一致。2026-12-08 本机真实链路双向验证：请求方向 400 字节 String 拆 20 块（19 `C` + 1 `F`）回读一致；响应方向 Read 2500 字节 String，300 缓冲拆 10 块、1024 缓冲拆 3 块，重组值逐字节一致（见 `docs/evidence/2026-12-08-chunking-local/`）。出站分块阈值已绑定通道协商缓冲（默认取协商缓冲，0/缺失回落默认帧 65535，显式覆盖入口保留）；重组序号回绕与发送侧规则对齐（0xFFFFFFFF→1）；`A` 中止块由 UA-TCP 桩在真实帧上验证（先 `C` 后 `A`，部分缓冲释放且通道仍可用，`docs/evidence/2026-12-15-abort-chunk/`），asyncua 1.1.8 与 node-opcua 2.191.0 本机探测均不主动发送。
- **删除后首轮提前结束**：接收超时 1000 ms 是客户端侧设置，换成更短/更长的窗口结论会变，报告里按窗口口径陈述而非绝对结论。
