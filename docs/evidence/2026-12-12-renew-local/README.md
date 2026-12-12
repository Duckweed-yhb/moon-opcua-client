# 2026-12-12 OpenSecureChannel Renew（本机真实链路）

受控服务器：asyncua 1.1.8，`scripts/run_test_server.py`，端点 `opc.tcp://127.0.0.1:4840`，
`SecurityPolicy None` + 匿名。客户端：Native 后端，`examples/live_read`。

## 结论

| 断言 | 证据（`01-live_read.log`） |
|---|---|
| 在已开通的通道上发起 OPN(RequestType=Renew)，服务器返回新令牌 | `Secure channel renewed: channel=6 token 13 -> 14` |
| 续期保持同一个通道 id | 前后 `channel=6` 不变，代码在 `examples/live_read/main.mbt` 里断言 `new_token.channel_id == old_token.channel_id` |
| 令牌 id 前进 | `13 -> 14`，代码断言 `new_token.token_id > old_token.token_id`，且与响应里的令牌是同一个 |
| 续期后的通道继续可用 | 续期发生在 Session 激活之后、Browse 之前；其后的分页浏览、读取 23.5、回写 25.75、回读、Read 元数据、Float 数组/矩阵读取、CloseSession 全部成功 |

实现入口：`services/open_secure_channel.mbt` 的 `renew_none`（Renew 请求构造）、
`clientcore/handshake.mbt` 的 `renew_channel` / `accept_renew_response`（OPN(Renew) 分块、
RequestId 与入站序号校验、令牌替换、`renewing` 互斥）。

## 复现

```sh
python scripts/run_test_server.py
# 另一个终端
moon run examples/live_read --target native
```

CI 的 `live-interop` job 也断言 `Secure channel renewed: channel=` 这一行，因此该路径在
ubuntu runner 上同样每次实跑。

## 边界

- 只验证 `SecurityPolicy None` 下的续期：无签名/加密，因此 `client_nonce` 为空。
- 未覆盖“服务器在续期时改变修订生命期后客户端的令牌过期与二次续期调度”；本仓不实现按
  `revised_lifetime` 自动续期的后台任务，续期由调用方在需要时显式发起。
