# 2026-12-31 TranslateBrowsePathsToNodeIds 真实链路证据

版本 `0.12.0` 把 OPC 10000-4 §5.8.4 `TranslateBrowsePathsToNodeIds`
（TypeId 554/557）加入封闭服务集合（15→16 项）。本目录记录受控
asyncua 1.1.8 真实栈上的解析结果与原始日志。

## 规范依据（已核对 OPC 10000-4 原文）

- §5.8.4 Table 40：`browsePaths` 至少一项；最后一个 `RelativePathElement`
  的 `targetName` 必须指定（缺失时服务端返回 `Bad_BrowseNameInvalid`）。
- §5.8.4 Table 41/42：空 `browsePaths` 为服务级 `Bad_NothingToDo`；
  `relativePath` 元素为空返回逐结果 `Bad_NothingToDo`；缺失 `TargetName`
  返回逐结果 `Bad_BrowseNameInvalid`；起始节点无效/未知返回
  `Bad_NodeIdInvalid`/`Bad_NodeIdUnknown`；无匹配返回 `Bad_NoMatch`。
- §7.30 `RelativePath`/`RelativePathElement`：`elements` 为要跟随的
  引用与 BrowseName 序列；`referenceTypeId` 为空 NodeId 时包含全部
  References 且忽略 `includeSubtypes`；`isInverse` 选择 Inverse/Forward；
  `includeSubtypes` 决定是否包含子类型；`targetName` 为目标 BrowseName，
  末元素可空但本服务按 §5.8.4 收紧为必须指定。
- §5.8.4 `BrowsePathTarget`：`targetId` 为 ExpandedNodeId（本地目标携带
  namespace index），`remainingPathIndex` 为第一个未处理元素的下标，
  全部处理完时为 Index 最大值 `0xFFFFFFFF`。

## 客户端实现与白盒

- `services/translate_browse_paths.mbt`：新增
  `RelativePathElement`、`RelativePath`、`BrowsePath`、
  `BrowsePathTarget`、`BrowsePathResult`、
  `TranslateBrowsePathsToNodeIdsRequest`（`new` 校验至少 1 条 browse path、
  relativePath 元素非空、每个 targetName 非 null、命名空间索引在 UInt16
  内、100000 上限；null `referenceTypeId` 合法）、
  `TranslateBrowsePathsToNodeIdsResponse`；
  `encode/decode_translate_browse_paths_to_node_ids_request`（TypeId 554）、
  `decode_translate_browse_paths_to_node_ids_response`（TypeId 557，逐结果
  StatusCode/Targets 原样保留，诊断数组解码）与响应夹具编码器。
- 错误文本沿用既有精确风格（如
  `services: TranslateBrowsePathsToNodeIds relative path must not be empty`、
  `services: TranslateBrowsePaths Boolean must be 0 or 1`、
  `services: null or oversized TranslateBrowsePaths results array`）。
- `services/translate_browse_paths_wbtest.mbt` 新增 6 项白盒：请求 TypeId 554
  编码与往返；空 BrowsePaths/空 elements/空 targetName/越界命名空间拒绝与
  null ReferenceTypeId 接受；请求截断/空数组/畸形 Boolean 精确错误文本；
  响应编码往返与 `Bad_NodeIdUnknown`（0x80340000）/`Bad_NoMatch`
  （0x806F0000）/`Bad_BrowseNameInvalid`（0x80600000）逐结果保真（含
  ExpandedNodeId 远端字段往返与 DiagnosticInfo）；响应畸形/截断/超限错误
  文本；Browse/BrowseNext TypeId 不回归。四后端测试数：native 273、
  js/wasm/wasm-gc 各 269。

## 真实链路

`examples/live_translate_browse_paths` + `scripts/run_translate_harness.py`
在受控 asyncua 1.1.8 栈（`scripts/run_test_server.py`，SecurityPolicy None，
匿名）上发送一条 TypeId 554 请求，携带三条 BrowsePath，服务端用 asyncua
自带 `ViewService.translate_browsepaths_to_nodeids` 解析（受控夹具的
`PagedViewService` 只覆盖 Browse/BrowseNext，原先因缺少该方法把请求错回
`BadInternalError`；0.12.0 补上对 stock `ViewService` 的委托，并仅在
`OPCUA_TRANSLATE_TRACE=1` 时打印服务端解析记录，不是 UA-TCP 桩）：

1. `Objects (i=85) --Organizes(i=35)--> Demo (ns=2) --HasComponent(i=47)--> Temperature (ns=0)`
   → `status=00000000`，`targets=1`，`target=ns=2;s=Demo.Temperature`，
   `remainingPathIndex=4294967295`（全部元素已处理）。
2. `Objects --Organizes--> NoSuchNode (ns=2)` → 逐结果 `Bad_NoMatch`
   （`0x806F0000`），`targets=0`。
3. 未知起始节点 `ns=2;s=Missing.Start` → 逐结果 `Bad_NodeIdInvalid`
   （`0x80330000`），`targets=0`。这是 asyncua 1.1.8 该服务对未知起始节点
   实际返回的码（不是 `Bad_NodeIdUnknown` 0x80340000；后者由白盒夹具保留）。

原始日志：`01-harness.log`（客户端与 harness 输出）、`02-server.log`（服务端
ready 行与 3 条 `translate fixture:` 追踪）。CI `live-interop` 的
`TranslateBrowsePathsToNodeIds against asyncua` step 逐行 grep 客户端标记与
harness PASS 行。

## 边界

- 仅 asyncua 1.1.8 一栈做过该服务的真实链路；node-opcua 与 open62541 的
  TranslateBrowsePathsToNodeIds 未在本版验证。
- asyncua 对未知起始节点返回 `Bad_NodeIdInvalid`（0x80330000），对缺失
  目标返回 `Bad_NoMatch`（0x806F0000）；`Bad_NodeIdUnknown`（0x80340000）
  与 `Bad_BrowseNameInvalid`（0x80600000）的逐结果保真由白盒响应夹具覆盖，
  未在 asyncua 上构造。
- 远端目标（`targetId` 携带 namespace URI/server index 且
  `remainingPathIndex != 0xFFFFFFFF`）与 `Uncertain_ReferenceOutOfServer`
  未在真实对端构造，仅由响应往返白盒覆盖。
- 空 `browsePaths`、空 `relativePath.elements` 与缺失 `targetName` 在客户端
  请求构造器/解码器本地精确拒绝，未向 asyncua 发送这些畸形请求。
- 动态测试节点不变（复用既有 `Demo`/`Demo.Temperature`），未修改
  `scripts/open62541/demo_server.c`，未修改既有证据目录。
