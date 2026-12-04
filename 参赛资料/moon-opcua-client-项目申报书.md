# moon-opcua-client 项目申报书

**基本信息**

- 项目名称：moon-opcua-client——MoonBit 原生 OPC UA 客户端核心
- 参赛者：余泓彬（GitHub：Duckweed-yhb）
- GitHub 仓库：[Duckweed-yhb/moon-opcua-client](https://github.com/Duckweed-yhb/moon-opcua-client)
- 项目方向：工业通信协议库 / OPC UA 客户端；原创实现，参考公开标准和成熟实现的协议行为

**项目简介与生态定位**

OPC UA 广泛用于 PLC、工业网关、仿真器和监控系统之间的数据访问。MoonBit 目前已有 `oilleelssq-wq/moonua`，其重点是 OPC UA Binary Encoding 基础类型和数据模型编解码；生态中仍缺少把 UA-TCP 连接、消息分块、SecureChannel、Session 与服务调用组合起来的可运行客户端。`moon-opcua-client` 不重复建设基础数据类型，而是补齐高层客户端与网络运行时：输入端点地址和节点标识，完成握手、建会话、浏览地址空间并读取变量。纯协议与状态机保持跨后端可测，Native 层负责 TCP 和时钟，使核心逻辑不依赖 socket、便于故障注入和复现。

**预期使用场景**

1. 设备接入：维护人员连接 open62541、PLC 或工业网关，浏览指定命名空间，读取温度、功率、转速和设备状态，并得到明确的 OPC UA 状态码与超时诊断。
2. 边缘采集：网关程序周期读取一组 OPC UA 节点，把结果交给 MQTT、数据库或本地规则引擎；断线后重新握手和建会话，不要求业务层处理 UA-TCP 分包及请求编号。
3. 测试与仿真：库作者在 CI 中启动 open62541 测试服务器，使用同一套客户端脚本验证节点模型、类型和值；通过拆包、粘包、错误序号和超时用例复现协议边界，而不是依赖人工操作 GUI 客户端。

**本轮核心功能与验收边界**

- 实现 UA-TCP `HEL`、`ACK`、`ERR` 消息、8 字节公共头、增量分帧、消息分块与上限校验；
- 实现 `SecurityPolicy None` 下的 OpenSecureChannel、序列号及请求编号管理，完成 CreateSession、ActivateSession 和 CloseSession；
- 实现 Browse 与 Read 的请求和响应路径，支持常用 NodeId、Variant、DataValue 与 StatusCode；
- 提供 Native TCP 客户端和 CLI 示例，可连接本地 open62541，浏览节点并读取变量；
- 对纯协议层运行 Native、JS、Wasm、Wasm-GC 测试，对 Native 层运行超时、断线重连及 open62541 互操作测试；提供 README、CI、复现脚本并发布 Mooncakes 包。

本轮不实现 OPC UA 服务器、历史访问、方法调用、Write、Subscription，也不实现 Basic256Sha256、证书管理和生产环境安全部署。`SecurityPolicy None` 仅用于本地测试或受控实验网络，README 会明确禁止把它描述成安全链路。后续版本再根据密码学和证书设施补安全策略，并扩展 Write 与订阅。

**实现路径与技术理解**

项目按 `UA-TCP 字节层 → 分帧/分块 → SecureChannel 状态机 → Session 状态机 → Browse/Read 服务 → Native TCP 宿主` 分层。难点不只是结构体编解码，而是流式 TCP 中半包/粘包、消息块重组、SequenceNumber 与 RequestId 的不同职责、服务错误与传输错误的分离，以及断线后旧通道和旧会话不可继续使用。首个提交已经完成 HEL/ACK 编解码、严格小端序与 UTF-8、半包/粘包拆分及四后端测试；后续每层先以纯状态机和字节向量测试固定行为，再接入真实 socket，最后用 open62541 做独立互操作验证。

**原创、参考与许可证说明**

代码为 MoonBit 原创实现，不移植现有客户端源码。协议字段和行为依据 OPC UA Part 4、Part 6；互操作行为参考 [open62541](https://github.com/open62541/open62541)（MPL-2.0）和 [Eclipse Milo](https://github.com/eclipse/milo)（EPL-2.0），不复制其代码。与现有 MoonUA 的关系是优先复用或兼容其 Binary Encoding 能力；若接口不能满足客户端需要，将先提出协作或上游修改，而不是复制一套同名基础类型。本项目采用 MIT 许可证。
