# 本机等价复跑记录（2026-12-08）

## 口径

- 本目录是 `live-interop` CI job 六条链路在**本机按 CI 等价命令串行复跑**的原始输出与耗时
  记录；**不是** GitHub runner 实跑结果，两者口径不同，不互相替代。
- **状态更新（2026-12-09）**：`live-interop` job 此后已在 GitHub ubuntu runner 实跑通过——
  run `48332788552` @ `d33f941` 全部 17 个 step success（八条链路逐条 success），
  此前 run `48314408182` @ `15c9860`、run `48312027320` @ `bd109cf` 同样通过。
  因此「runner 实跑缺口」已关闭，本目录保留为历史对照记录。
- 复跑环境：Windows 本机，Python 3.13.16，Node v22.23.2 / npm 10.9.8，asyncua 1.1.8
  （`scripts/requirements-interop.txt` 锁定版本），MoonBit `moonc v1.0.0-rc1`。
- 六条链路复用 `127.0.0.1:4840`，串行执行避开端口冲突，顺序与 `.github/workflows/ci.yml`
  的 `live-interop` job 一致。

## 链路与耗时（本机实测，墙钟计时）

| # | 链路 | 编排脚本 / 示例 | 结果 | 耗时 (ms) | 原始日志 |
|---|---|---|---|---|---|
| 1 | 浏览 / 分页 / 读取 / 回写 / 回读 / 关闭 | `scripts/run_test_server.py` + `examples/live_read` | PASS | 1371 | `01-live_read.log` |
| 2 | 掉线重连与会话重建 | `scripts/run_reconnect_harness.py` + `examples/live_reconnect` | PASS | 12896 | `02-reconnect.log` |
| 3 | 超时入队与断线后重放归属 | `scripts/run_requeue_harness.py` + `examples/live_requeue` | PASS | 11673 | `03-requeue.log` |
| 4 | 订阅创建 / 监控项 / DataChange / 删除生命周期 | `scripts/run_subscription_lifecycle_harness.py` + `examples/live_subscription_lifecycle` | PASS | 5820 | `04-lifecycle.log` |
| 5 | 真实链路三类坏 StatusCode | `scripts/run_read_write_badcode_harness.py` + `examples/live_badcode` | PASS | 4146 | `05-badcode.log` |
| 6 | KeepAlive 空闲超时→重连→重建订阅→恢复通知 | `scripts/run_liveness_harness.py` + `examples/live_liveness` | PASS | 12290 | `06-liveness.log` |

六条合计墙钟约 48196 ms（约 48.2 s）。

## 复跑命令（与 CI 等价）

```bash
python -m pip install -r scripts/requirements-interop.txt

# 链路 1：受控服务器后台就绪后跑 live_read
python scripts/run_test_server.py &
moon run examples/live_read --target native

# 链路 2~6：各 harness 自行起停受控服务器，串行执行
python scripts/run_reconnect_harness.py
python scripts/run_requeue_harness.py
python scripts/run_subscription_lifecycle_harness.py
python scripts/run_read_write_badcode_harness.py
python scripts/run_liveness_harness.py
```

## 仍未覆盖（不改变矩阵状态）

- `live-interop` job 在 GitHub runner 上的实跑尚未发生；本目录只证明本机等价命令可复现。
- 重连耗尽 / 取消路径、纯静默（链路保持打开但服务器不应答 Publish）空闲超时调度，仍由
  受控时钟单测覆盖，未在真实链路上复现。
- 本记录只补证据，不升级任何 Partial 条目的状态。
