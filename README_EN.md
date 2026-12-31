# moon-opcua-client

[简体中文](README.md) | English

`moon-opcua-client` is a MoonBit-native OPC UA client core for industrial
devices, gateways, simulators, and data-acquisition applications. It provides
UA-TCP transport, SecurityPolicy None SecureChannel/Session orchestration, and
focused service codecs without claiming complete OPC UA coverage.

## The real problem

OPC UA is widely used for data access across PLCs, sensors, production equipment, and industrial software. The MoonBit ecosystem already has `oilleelssq-wq/moonua` for UA Binary data-model and codec primitives, but it did not provide the network client layer that owns connection, channel/session lifecycle, service calls, subscriptions, and recovery. This project fills that gap so MoonBit programs can browse nodes, collect values, write setpoints, and serve as the foundation of an edge collector or protocol gateway in a controlled network.

The project is a reusable protocol library, not a one-device script or a wrapper around an existing OPC UA SDK. MoonBit owns the protocol behavior; `asyncua`, `node-opcua`, and `open62541` are interoperability peers only.

## Final conformance target

This project targets a **closed, bounded OPC UA Client/Server data-access client
subset for controlled industrial data acquisition**. It does not claim to be a
complete OPC UA SDK or CTT-certified product. The following is the final delivery
boundary, not a temporary limitation:

| Dimension | Final target |
| --- | --- |
| Specification baseline | OPC UA Part 2/3 1.05.06; Part 4/6 1.05.07 |
| Transport and encoding | `opc.tcp`, UA-TCP, UA Binary |
| Security and identity | `SecurityPolicy None`, `MessageSecurityMode None`, Anonymous only |
| Service set | OpenSecureChannel; Create/Activate/CloseSession; Browse/BrowseNext/TranslateBrowsePathsToNodeIds; Read/Write; CreateSubscription/CreateMonitoredItems/DeleteMonitoredItems/Publish/Republish/DeleteSubscriptions/TransferSubscriptions |
| Data-access values | All 26 OPC UA BuiltInType families of 0–25, each with live evidence (including 23 DataValue, 24 Variant and 25 DiagnosticInfo as Variant values; §5.1.9 says Variants should not carry DiagnosticInfo, and the decoder accepts encoding byte 25 tolerantly and preserves it); homogeneous one-dimensional arrays (including explicitly typed empty arrays); heterogeneous arrays of `element_type=24` and recursive nested Variants (100-level cap per Part 6 §5.1.9); validated multidimensional matrices |
| Live networking target | Native |
| Pure protocol-core targets | JavaScript, Wasm, Wasm-GC (no socket I/O) |

**Permanent non-goals:** signed or encrypted channels, certificate-chain
validation, username or X.509 identities, endpoint discovery, services outside
the set above, server-side support, PubSub,
Companion Specifications, and CTT certification. Future work only completes
fields, behavior, interoperability evidence, and reliability inside this final
scope; it does not expand the protocol or security boundary.

The complete capability matrix, limits, and evidence links are kept in
[CONFORMANCE.md](CONFORMANCE.md), while [docs/ROADMAP.md](docs/ROADMAP.md)
records implementation order. Both documents use the same endpoint.

- **Native**: a real network client with a Native TCP FFI that can connect to a
  live OPC UA endpoint and complete handshake, session, browse, read/write, and
  subscription loops.
- **JavaScript / Wasm / Wasm-GC**: compile and verify the pure protocol core
  only (codecs, state machines, queues, policies). These backends provide no
  socket I/O and cannot open a network connection on their own.

## Installation

```bash
moon add Duckweed/moon-opcua-client@0.12.0
```

`0.12.0` was published to Mooncakes on 2026-12-31; verify it with `moon view Duckweed/moon-opcua-client@0.12.0`. `0.12.0` expands the closed service set from 15 to 16 items by adding OPC 10000-4 §5.8.4 `TranslateBrowsePathsToNodeIds` (TypeId 554/557): `services/translate_browse_paths.mbt` adds `RelativePathElement`, `RelativePath`, `BrowsePath`, `BrowsePathTarget`, `BrowsePathResult`, `TranslateBrowsePathsToNodeIdsRequest` (the constructor validates at least one browse path, non-empty relativePath elements, a non-null targetName, UInt16 namespace indices and 100000 caps; a null `referenceTypeId` is legal and includes all References) and `TranslateBrowsePathsToNodeIdsResponse`, with request encoding/decoding (TypeId 554), response decoding (TypeId 557, preserving per-result StatusCode/Targets and the diagnostic array) and a response fixture encoder; 6 white-box tests cover request/response round trips, exact errors for empty/truncated/malformed fields, per-result preservation of `Bad_NodeIdUnknown` 0x80340000 / `Bad_NoMatch` 0x806F0000 / `Bad_BrowseNameInvalid` 0x80600000, and no Browse/BrowseNext regression, moving counts to native 273 / js·wasm·wasm-gc 269. On the controlled asyncua 1.1.8 stack (`scripts/run_test_server.py`; `PagedViewService` delegates `translate_browsepaths_to_nodeids` to the stock `ViewService`, not a UA-TCP stub) the new `examples/live_translate_browse_paths` + `scripts/run_translate_harness.py` resolve `Objects --Organizes--> Demo --HasComponent--> Temperature` to `ns=2;s=Demo.Temperature` (remainingPathIndex=4294967295), return per-result `Bad_NoMatch` (0x806f0000) for `NoSuchNode` and per-result `Bad_NodeIdInvalid` (0x80330000, asyncua 1.1.8's actual code) for an unknown starting node; the server log records the three translations; the CI `live-interop` job adds a `TranslateBrowsePathsToNodeIds against asyncua` step with per-line greps; evidence `docs/evidence/2026-12-31-translate-browse-paths/`. Boundaries: only asyncua 1.1.8 is exercised for this service; `Bad_NodeIdUnknown`/`Bad_BrowseNameInvalid` and remote targets/`Uncertain_ReferenceOutOfServer` are covered by white-box fixtures only; malformed empty arrays/missing targetName are rejected locally; node-opcua/open62541 are not verified for this service.

`0.11.3` was published to Mooncakes on 2026-12-31; verify it with `moon view` at `0.11.3`. `0.11.3` is a documentation-only fix (no library source, public API, example, script, fixture, test, evidence or assertion changes): it corrects the stale `0.11.1` wording left in `docs/ACCEPTANCE.md` and the missing blank line between `CHANGELOG.md` sections, and syncs the version constants and documentation anchors.

`0.11.2` was published to Mooncakes on 2026-12-31; verify it with `moon view` at `0.11.2`. `0.11.2` is a documentation-only clarification (no library source, public API, example, script, fixture, test, evidence or assertion changes): it removes the stale 0.11.0 fragments left in the CONFORMANCE §4.5 TransferSubscriptions boundary cell (`sendInitialValues=true` logged only, same-Session `Bad_NothingToDo` not asserted), aligning it with the 0.11.1 Phase 4 behaviour that is constructed and asserted; fixes the two §4.5/§4.6 table rows that had an extra cell and the unescaped `|Δ|` in the DataChangeFilter row; and syncs the version constants and the proposal reference note in `docs/ACCEPTANCE.md`.

`0.11.1` was published to Mooncakes on 2026-12-31; verify it with `moon view` at `0.11.1`. `0.11.1` adds the §5.14.7 / §6.7 fallback and boundary branches on top of the 0.11.0 §6.7 recovery chain (no protocol implementation change, existing Phase 1–3 assertions untouched): the controlled fixture `OPCUA_RECOVERY_FIXTURE=1` gains `OPCUA_RECOVERY_SEND_INITIAL_VALUES=1` (on a successful transfer with `sendInitialValues=true`, a Reporting data monitored item with no queued value repeats its last sent value on the next Publish, while a queued value is preserved and sent next, per §5.14.7 Table 94) and `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0` (rejects a real subscription owned by another Session with `PublishingInterval=777.0` as a per-result `Bad_SubscriptionIdInvalid` 0x80280000 on a cross-Session transfer), plus server-side observation logs for `CreateSubscription`/`CreateMonitoredItems`/`PublishResult`; `examples/live_recover_67` adds Phase 4: a same-Session TransferSubscriptions returns `Bad_NothingToDo` (0x800F0000, Table 96), the untransferable subscription returns `Bad_SubscriptionIdInvalid` after which §6.7's fallback runs CreateSubscription → CreateMonitoredItems → write 83.5 → Publish receives 83.5 (`PHASE4_FALLBACK_PUBLISH subscription=81 sequence=2 value=83.5`), and `sendInitialValues=true` repeats 84.5 (seq 3) with no queued value and sends 85.5 (seq 4) with a queued value; `scripts/run_recover_67_harness.py` and the CI step assert Phase 4 (CI greps 27 lines); library source, public API and white-box test counts are unchanged (native 267 / others 263); evidence `docs/evidence/2026-12-31-recover-67-branches/`. Boundaries: stock asyncua 1.1.8 has no TransferSubscriptions and the fixture supplies the status codes and replay; the untransferable subscription is marked by the `PublishingInterval=777.0` fixture convention; `sendInitialValues=false` is not constructed separately; only asyncua is exercised.

`0.11.0` was published to Mooncakes on 2026-12-30; verify it with `moon view` at `0.11.0`. `0.11.0` answers the fifth registration review rejection (the permanent scope excluded subscription link-loss recovery, the closed service set lacked `Republish` and `TransferSubscriptions`, and the recovery example rebuilt the Session and Subscription): it adds OPC 10000-4 §6.7 Re-establishing connections and TransferSubscriptions (TypeId 841/844) to the §3 final service set. `services/subscription.mbt` gains `TransferResult`, `TransferSubscriptionsRequest` (validates at least one non-negative subscription id) / `TransferSubscriptionsResponse` with TypeId 841 encoding, TypeId 844 decoding and a response fixture encoder; `clientcore/session.mbt` gains `ClientSession::begin_reactivation` (keeps the Session token in `Active`, moves to `ActivatePending`, used to call ActivateSession with the old token on a new SecureChannel); 3 white-box tests move the counts to native 267 / others 263. The controlled fixture `OPCUA_RECOVERY_FIXTURE=1` (real asyncua 1.1.8 stack, not a UA-TCP stub) adds the three standard behaviours stock asyncua lacks: a lost connection keeps the Session and Subscriptions, ActivateSession on a new connection re-assigns the Session and Subscription callbacks, and TransferSubscriptions moves the real Subscription and reports availableSequenceNumbers (an expired Session reaches the native path and answers `ServiceFault Bad_SessionIdInvalid` 0x80250000). `examples/live_recover_67` + `scripts/run_recover_67_harness.py` run both branches over real UA-TCP: after a link loss, ActivateSession on the new connection returns Good → the Republish loop recovers 79.5 → `Bad_MessageNotAvailable` (0x807b0000) → Publish resumes at 80.5; after the Session expired, ActivateSession returns `ServiceFault Bad_SessionIdInvalid` (0x80250000) → new Session → TransferSubscriptions returns `status=00000000 available=[1,3,4]` (unknown id answers `Bad_SubscriptionIdInvalid` 0x80280000) → Republish recovers 81.5 → Publish resumes at 82.5 → DeleteSubscriptions / CloseSession; evidence `docs/evidence/2026-12-30-recover-67/`, CI step `Re-establishing connections §6.7 (ActivateSession re-assign, TransferSubscriptions, Republish loop)`. Boundaries: `sendInitialValues=true` is logged only (no current-value replay), the `Bad_NothingToDo` branch and the "new Subscription after a failed transfer" fallback are not asserted by the example, and only asyncua is exercised; `live_reconnect`/`live_liveness` stay as the Session-rebuild contrast path.

`0.10.13` was published to Mooncakes on 2026-12-19; verify it with `moon view` at `0.10.13`. `0.10.13` closes five maintenance items: `SequenceState::rejected_inbound_count` (exposed as `ClientHandshake::rejected_inbound_count`) counts rejected duplicate/backwards/skipped/out-of-range inbound SequenceNumbers without advancing the baseline (the UA-TCP stub frames assert count=2); the controlled fixture `OPCUA_REPUBLISH_ERRORS=1` (real asyncua 1.1.8 stack, not a UA-TCP stub) keeps the real subscription/retransmission state and sets Part 4 status codes on real TypeId 835 responses so `examples/live_republish` distinguishes `Bad_MessageNotAvailable` (0x807B0000) from `Bad_SubscriptionIdInvalid` (0x80280000) (the CONFORMANCE §4.5 Republish row moves to Supported; stock asyncua returns Good + empty message, the status codes come from the fixture); `examples/live_queue_overflow` Phase 4 compares `discardOldest=true` (keeps 50.3/50.4 with bit 7) with `discardOldest=false` (keeps the oldest 50.1 and replaces its tail with 50.4 carrying bit 7), then writes 51.5 and all three moved monitored items recover; new chunk-boundary white-box tests reject a continuation without a final chunk and drop a pending partial message on reset; 4 new white-box tests move the counts to native 264 / others 260; evidence `docs/evidence/2026-12-19-republish-errors/`, `docs/evidence/2026-12-19-discard-oldest/`. An overflow bit with `queueSize=1` remains not constructible; BrowseNext, inbound sequence and notification sequence stay Partial for the same documented reasons. `0.10.12` was published to Mooncakes on 2026-12-19; verify it with `moon view` at `0.10.12`. `0.10.12` moves the notification queue Overflow InfoBits (bit 7), drop counts, FailBack entry and recovery onto the live path: the controlled fixture `OPCUA_QUEUE_OVERFLOW=1` (real asyncua 1.1.8 stack, not a UA-TCP stub) counts discards on the real monitored-item enqueue path and sets bit 7 on the new DataValue per OPC 10000-4 §5.13.1.5 / §7.21 Table 140 / §7.38 Table 177 (`queueSize > 1` only; `queueSize = 1` stays clear); `examples/live_queue_overflow` Phase 3 fills both a `queueSize=1` and a `queueSize=2` item with four writes in one publishing interval, prints `value=40.4 overflow_bit=0 dropped=3` and `value=40.3/40.4 overflow_bit=1 dropped=2`, enters FailBack on a real 150 ms socket read timeout (`failed_back=1`, pending=0), consumes the late PublishResponse and writes 41.5 to see both items deliver one recovery notification with `overflow_bit=0`; 1 white-box test is added (PublishResponse round trip preserves DataValue Overflow InfoBits bit 7), moving the counts to native 260 / others 256; evidence `docs/evidence/2026-12-19-queue-overflow/`. Explicitly not covered: **an overflow bit set with `queueSize=1` is not constructible (§7.38 forbids it and stock asyncua never sets the bit)**, only the required clear bit is verified; `discardOldest=false` tail replacement is not measured; `FailBack` is a Publish timeout policy, not a consequence of queue overflow; the CONFORMANCE §4.5 Republish row stays Partial (`Bad_MessageNotAvailable` is not constructible on asyncua 1.1.8) and the §4.6 FailBack row stays Supported. `0.10.11` was published to Mooncakes on 2026-12-18; verify it with `moon view` at `0.10.11`. `0.10.11` adds the subscription Republish service (TypeId 832/835, OPC 10000-4 §5.14.6): `services/subscription.mbt` gains `NotificationMessage`, `RepublishRequest`/`RepublishResponse` with request encoding and response decoding, the NotificationMessage parser shared by Publish and Republish, and a public `publish_time` on `PublishResponse`; 2 white-box tests; counts become native 259 / others 255. `examples/live_republish` + `scripts/run_republish_harness.py` write `Demo.Temperature=77.5` on the controlled asyncua 1.1.8 server to produce a real DataChange, Publish it as sequence 1, and Republish that sequence back with the same sequence number, PublishTime and item count and a Good ServiceResult (`re-publishing ack 1` in the server log); re-fetching the same sequence and fetching an unsent sequence (901) both come back as an empty NotificationMessage with ServiceResult Good on that server (its `republish` pops on hit and returns an empty message on miss), so `Bad_MessageNotAvailable` is not constructible there and the CONFORMANCE §4.5 row stays Partial; evidence `docs/evidence/2026-12-18-republish/`.

`0.10.10` was published to Mooncakes on 2026-12-18; verify it with `moon view` at `0.10.10`. `0.10.10` only fixes the CI assertion script (`grep` fixed-string matching) and keeps the conformance content of `0.10.9`. `0.10.9` closes the subscription loop on a real open62541 v1.3.19 server (`scripts/open62541/demo_server.c` gains read-only `Demo.Pressure` 101.3 and `Demo.Humidity` 45.0): `examples/live_crosscheck` runs CreateSubscription → CreateMonitoredItems (`Demo.Temperature`, 50 ms/QueueSize 1) → write `26.25` triggers a DataChange (Publish receives client_handle=1 Double 26.25) → DeleteMonitoredItems → DeleteSubscriptions, and one `ReadRequest` batch-reads three NodeIds (25.75/101.3/45.0), printing `[crosscheck-sub]` assertion lines that the open62541 CI step greps verbatim. `services/subscription.mbt` adds DeleteMonitoredItems (TypeId 781/784) codecs with 2 white-box tests; evidence `docs/evidence/2026-12-18-open62541-subscription/`. The A abort-chunk attempt found no outbound abort-chunk path in the pinned open62541 source (only inbound parsing), so §4.2 stays Partial and no bytes were fabricated. `0.10.8` was published to Mooncakes on 2026-12-18. `0.10.8` adds the live notification queue overflow and bounded requeue-overflow FailBack path on the unmodified controlled asyncua 1.1.8 stack (`examples/live_queue_overflow` + `scripts/run_queue_overflow_harness.py`): with an 800 ms publishing interval and a `queueSize=1` / `discardOldest=true` monitored item, four writes inside one interval deliver only the newest value 30.4 with Status Good and Overflow bit 0, notification sequence delta=+1 and tracker Accepted; on the same link two 150 ms socket timeouts under `Requeue` capacity 1 requeue the first cycle and turn the second overflow into a FailBack (`failed_back=1`, `clientcore: requeue queue full`) while the queued entry keeps its handle/tag/body and late keep-alives leave the channel usable (`docs/evidence/2026-12-18-queue-overflow/`); the CONFORMANCE §4.6 row moves to Supported, 1 white-box test is added, and test counts become native 255 / others 251. `0.10.7` was published to Mooncakes on 2026-12-17. `0.10.7` closes the DataChangeFilter percent-deadband live path on the controlled asyncua 1.1.8 stack: the `OPCUA_PERCENT_DEADBAND=1` fixture implements PercentDeadband per OPC 10000-8 §7.2 (reading the monitored Variable's EURange Property), and `examples/live_deadband` asserts on `ns=2;s=Analog.PercentTemperature` (EURange 0.0..100.0, deadbandValue=10.0, threshold 10.0) that |Δ|≤threshold writes 55.0/59.0/66.0/52.0 and |Δ|==threshold writes 60.0/51.0 are suppressed while |Δ|>threshold writes 61.0/48.0/95.0 recover delivery (`docs/evidence/2026-12-17-datachange-deadband/`); the CONFORMANCE §4.5 row moves to Supported and test counts stay native 254 / others 250. `0.10.6` was published to Mooncakes on 2026-12-17. `0.10.6` reproduces stale/invalid BrowseNext continuation points on a real open62541 v1.3.19 server: a cursor already released by `BrowseNext(releaseContinuationPoints=true)` and a tampered 16-byte cursor both come back per-result `BadContinuationPointInvalid` (`0x804A0000`), empty/over-limit `continuationPoints` arrays are rejected locally by `BrowseNextRequest::new` (empty array, more than 100000 entries, token over 65535 bytes), and an exhausted session cursor pool (open62541 `UA_MAXCONTINUATIONPOINTS = 5`) returns per-result `BadNoContinuationPoints` (`0x804B0000`); the collected 21 references are kept and the same session channel keeps working (`docs/evidence/2026-12-17-browse-next-stale-cp/`). It adds the request-side caps and 1 white-box test, moving the counts to native 254 / others 250. Timeout expiry is not constructible on open62541 (ContinuationPoint has no TTL), stays unit-test covered, and the §4.5 BrowseNext row stays Partial. This release also absorbs the two unreleased documentation commits after 0.10.5 (DiagnosticInfo §5.2.2.12 reference and the tolerant Variant-carried DiagnosticInfo note). `0.10.5` and `0.10.4` are documentation-only revisions with no code change: `0.10.4` corrects the CHANGELOG release dates and five evidence directory names, `0.10.5` aligns milestone status, historical figures and dates across documents (see CHANGELOG); the code, tests and public API of `0.10.5` are identical to `0.10.3`. `0.10.3` answers the fourth registration review rejection: the recursive Variant nesting cap is raised from 8 levels to the Part 6 §5.1.9 floor of 100 levels (`MAX_VARIANT_NESTING = 100`; the 101st level returns `uabinary: Variant nesting exceeds 100 levels`), with three white-box tests over locally constructed bytes (a 100-level chain decodes, a 101-level chain is rejected by the decoder, a 101-level value is rejected by validation; test counts native 253, other backends 249). The cap is verified by local unit tests only; the live evidence still covers two levels. `0.10.2` was published to Mooncakes on 2026-12-16.
`0.10.2` fixes two regressions from 0.10.0 and keeps the real-server paging evidence: the minimal open62541 oracle exposes a `Paging` object with 21 references (20 children plus one `HasTypeDefinition`); `examples/live_browse_next` walks it with requestedMaxReferencesPerNode=5 over 5 pages and asserts page count, accumulated references, non-empty continuation points on non-final pages, an empty final continuation point, and keyed set equality (NodeId + ReferenceType) with a single full Browse. `BrowsePaginator` keeps exact-error safe failures for continuation points over 65535 bytes, an empty point with results, and accept_next without a pending point; a byte-identical point on consecutive pages is legal (the token is an opaque server handle, not a page number) and the walk stays bounded by the page and reference caps. 9 white-box tests; counts are native 251 and others 247. `0.9.0` was published to Mooncakes on 2026-12-16.
`0.9.0` adds DataChangeFilter (MonitoringFilter binary encoding id 724, absolute/percent deadband): `services/subscription.mbt` adds `DataChangeTrigger`, `DeadbandType`, `DataChangeFilter` (with validation), `encode_data_change_filter` / `decode_data_change_filter`, and `encode_create_monitored_items_request_with_data_change_filters` (the existing `encode_create_monitored_items_request` and `MonitoredItem` signature are unchanged); 16 new white-box tests (including exact-error assertions for negative values, out-of-range percent, non-finite values and malformed encodings) move the four-backend counts from native 226 / others 222 to native 242 / others 238; new `examples/live_deadband` + `scripts/run_deadband_harness.py` verify suppression inside and recovery outside an absolute deadband of 2.0 on the controlled asyncua 1.1.8 fixture (`docs/evidence/2026-12-16-deadband-filter/`); percent deadband is not implemented by asyncua 1.1.8 and is covered by codec/white-box tests only, so the CONFORMANCE §4.5 row stays Partial. `0.8.0` was published to Mooncakes on 2026-12-15.
`0.8.0` closes the remaining pure-silent and exhaustion/cancellation evidence for §4.6 `Publish deadline and KeepAlive idle window` / `KeepAlive timeout driving the reconnect supervisor`: new `examples/live_silent_publish` plus `scripts/run_silent_publish_harness.py` drive the controlled asyncua 1.1.8 fixture with `OPCUA_SILENT_PUBLISH=1`, which consumes every PublishRequest without a response while keeping the TCP link open; on the real clock the client asserts the armed Publish deadline, KeepAlive idle-window expiry, `ReconnectScheduled` backoff retries, `ReconnectExhausted` and `ReconnectCancelled` terminal states (evidence `docs/evidence/2026-12-15-silent-publish-liveness/`). It adds 20 white-box tests (including Publish codec and exact-error invalid-input assertions), moving the four-backend counts from native 206 / others 202 to native 226 / others 222, plus `docs/ACCEPTANCE.md`, the `.mbti` rationale, and number reconciliation.
`0.7.9` was published to Mooncakes on 2026-12-15.
`0.7.9` only adds unit tests and documentation: the behaviours verified in 0.7.8 by the UA-TCP stub and
the resident receive loop are now guarded by `moon test` (`securechannel/sequence_test.mbt`,
`clientcore/notification_tracker_test.mbt`, `clientcore/notification_queue_test.mbt`,
`uatcp/chunk_assembler_test.mbt`), moving the four-backend counts from native 191 / others 187 to
native 206 / others 202. `0.7.8` closes the four remaining §8 item 4 evidence gaps: a programmable UA-TCP stub
(`scripts/ua_tcp_stub.py`, Python standard library) plus `examples/live_stub_guard` drive real frames
for inbound SequenceNumber skip/replay rejection without advancing the baseline, stale/skipped
notification sequence numbers, `C`-then-`A` abort chunk buffer release with the channel still usable,
and the `Bad_SequenceNumberInvalid` (0x80880000) drop branch; `examples/live_subscription` now feeds
the bounded queue from a `resident_receive_loop` and checks whole-batch rejection above the per-Publish
cap. `0.7.7` closes the last two BuiltInType families with live evidence: `Null` (0) is published by the asyncua 1.1.8
controlled server and decodes back as `null` (`examples/live_read_builtin_types` is now 25 rows, asserted line by
line in CI), and `XmlElement` (16) is published by the node-opcua 2.191.0 oracle and decodes back as
`<Demo><v>7</v></Demo>` (new `examples/live_read_xml_element`). All 26 families of 0–25 now have per-family
interoperability evidence (`docs/evidence/2026-12-15-null-xmlelement/`); library source and public API are identical
to `0.7.4`.
`0.7.6` is a documentation revision: it calibrates the measured numbers and the reuse boundary in `README.md` and in
`README_EN.md` (tests 191/187, the `uabinary` codec layer at 1699 lines ≈ 17.5%, the package map noting the local
NodeId and BuiltInType 23–25 work); library source and public API are identical to `0.7.4`. `0.7.5` corrected
`CONTRIBUTION.md`, which still listed recursive nested Variants as a permanent non-goal.
`0.7.4` completes BuiltInType 23/24/25 on top of `0.7.3`: DataValue, Variant, and DiagnosticInfo can appear as
Variant values, `element_type=24` arrays hold heterogeneous elements (a true `Variant[]`), and an element may itself
be a Variant array (recursive nesting; 8 levels at 0.7.4, raised to the Part 6 §5.1.9 floor of 100 levels in 0.10.3). `examples/live_read_builtin_types` now reads two extra
nodes from the same controlled server and compares them line by line
(`Demo.BuiltinVariantArray` = `array[7,"hi",true]`, `Demo.BuiltinVariantNested` = `array[array[7,8] element_type=24]`),
asserted in CI.
`0.7.3` adds, on top of `0.7.0`: per-family live reads of 21 BuiltInType scalar families
(`examples/live_read_builtin_types`, asserted line by line in CI) and a measured acknowledgment range for Publish results
(`examples/live_publish_results`: Good advances `acknowledged_through` to 1, `Bad_SequenceNumberUnknown 0x807A0000`
does not); it also fixes the live read hitting the page limit of 8 by moving the nodes under a separate `DemoBuiltin`
object, NodeIds unchanged. `0.7.0` adds, on top of
`0.6.1`: event monitoring (EventFilter encoding and the real EventNotificationList chain), live probes for the
four non-numeric scalars (NodeId / StatusCode / LocalizedText / QualifiedName), and the real
StatusChangeNotification chain. `0.6.1` already carried the 0.5.0 data range (BuiltInType 0–22 scalars,
homogeneous one-dimensional arrays including explicitly typed empty arrays, validated multidimensional matrices),
Read metadata, OpenSecureChannel Renew, response diagnostic arrays for six services, and live assertions for the
bucketed queue and FailBack.

**`0.6.1` and earlier do not contain event monitoring, the four-scalar probe, or status changes** (they shipped
starting with `0.7.0`); **releases before `0.7.3` do not contain the per-family BuiltInType reads or the measured
acknowledgment range**; **releases before `0.7.4` exclude BuiltInType 23–25 and recursive nested Variants**.

### Quick review entry points

- Package: `moon add Duckweed/moon-opcua-client@0.12.0` and `moon view Duckweed/moon-opcua-client@0.12.0`
- Automated tests: 273 Native; 269 each on JavaScript, Wasm, and Wasm-GC (measured locally on 2026-12-31, zero failures)
- Live peers: asyncua 1.1.8, node-opcua 2.191.0, open62541 v1.3.19; all 26 BuiltInType families of 0–25 have per-family live evidence (`Null` via asyncua, `XmlElement` via node-opcua)
- CI: repeated green five-job runs on main and tags; the number-reconciliation baseline is `#85 @ a9de4ac` (verified 2026-12-15) with all five jobs successful (including `live OPC UA …`, `open62541 third-implementation cross-check` and `release metadata`), and the 0.8.0 release commit's run `#86 @ a2d88a7` is also green across all five jobs (see `docs/ACCEPTANCE.md`); earlier runs are on the [Actions](https://github.com/Duckweed-yhb/moon-opcua-client/actions) page

**Two breaking changes when upgrading from `0.3.0`**: `ResponseHeader` gains
`string_table : Array[String]` and `CreateSessionResponse` gains
`anonymous_policy_id : String?`; code constructing either struct must supply the
new field. The earlier `0.2.0` (2026-12-07) lacks chunk reassembly, reconnect,
subscription-lifecycle and response `RequestHandle` correlation; when using an
older release, follow that version's documentation and API. The project requires
`moonc` 1.0.0-rc1 or newer.

## Live controlled-server read and write

```bash
python -m pip install -r scripts/requirements-interop.txt
python scripts/run_test_server.py
# In another terminal:
moon run examples/live_read --target native
```

The Native client performs `HEL/ACK -> OpenSecureChannel -> CreateSession ->
ActivateSession -> Browse -> BrowseNext -> Read -> Write -> Read back ->
CloseSession` over a real TCP connection. It walks the Demo branch through
continuation-point paging, discovers Temperature under Objects/Demo, reads the
Double value `23.5` on `ns=2;s=Demo.Temperature`, writes `25.75`, reads it back to
verify consistency, and closes the Session cleanly.

`moon run examples/live_subscription --target native` exercises the
CreateSubscription → CreateMonitoredItems → Publish (DataChange decoding) →
DeleteSubscriptions loop on the controlled server. `moon run
examples/live_reconnect --target native`, driven by
`scripts/run_reconnect_harness.py`, reproduces reconnect and Session rebuild
after the controlled server is killed and restarted. `moon run
examples/live_liveness --target native`, driven by
`scripts/run_liveness_harness.py`, reproduces a KeepAlive idle timeout that
triggers backoff reconnect, subscription and monitored-item rebuild, and
resumed DataChange delivery after the link recovers. `moon run
examples/live_requeue --target native`, driven by
`scripts/run_requeue_harness.py`, reproduces a request that times out on the
old channel being moved into the ordered requeue queue, then after reconnect
and Session rebuild the host assigns a fresh handle and request header,
re-encodes the retained body, re-arms the deadline, and attributes the
response back through the ownership tag to the original timed-out request.
`moon run examples/live_silent_publish --target native`, driven by
`scripts/run_silent_publish_harness.py`, exercises the pure-silent Publish case
against the controlled asyncua 1.1.8 fixture `OPCUA_SILENT_PUBLISH=1`: the TCP
link stays open while the server consumes Publish without answering, and the
client asserts the armed Publish deadline, KeepAlive idle-window expiry,
backoff retries, retry-budget exhaustion and cancel terminal states on the real
clock (evidence `docs/evidence/2026-12-15-silent-publish-liveness/`).

`moon run examples/live_recover_67 --target native -- 127.0.0.1 4840 <namespace>`, driven by `scripts/run_recover_67_harness.py` (fixtures `OPCUA_RECOVERY_FIXTURE=1`, `OPCUA_REPUBLISH_ERRORS=1`, `OPCUA_REPUBLISH_TRACE=1`, `OPCUA_RECOVERY_SEND_INITIAL_VALUES=1`, `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0`), walks the two branches of OPC 10000-4 §6.7 over real dropped connections: (1) after a link loss, ActivateSession on a new SecureChannel with the existing Session token (re-assigns the Session and Subscription callbacks, no rebuild) → the Republish loop recovers the sequence left pending by an unread Publish → Publish resumes; (2) after the link loss outlasts the Session, ActivateSession answers `ServiceFault Bad_SessionIdInvalid` → new Session → TransferSubscriptions moves the Subscription (reporting availableSequenceNumbers; an unknown id answers `Bad_SubscriptionIdInvalid`) → Republish recovers → Publish resumes (evidence `docs/evidence/2026-12-30-recover-67/`). Phase 4 (0.11.1) adds the §5.14.7/§6.7 fallback and boundary branches: a same-Session TransferSubscriptions returns `Bad_NothingToDo` (0x800f0000), an untransferable subscription returns `Bad_SubscriptionIdInvalid` (0x80280000) followed by the §6.7 fallback CreateSubscription → CreateMonitoredItems → write 83.5 → Publish receives 83.5, and `sendInitialValues=true` repeats 84.5 (seq 3) with no queued value and sends 85.5 (seq 4) with a queued value; the server log records the refusal, fallback creation, `PublishResult` and `sendInitialValues` (evidence `docs/evidence/2026-12-31-recover-67-branches/`).

`moon run examples/live_translate_browse_paths --target native -- 127.0.0.1 4840 <namespace>`, driven by `scripts/run_translate_harness.py`, connects to the controlled asyncua 1.1.8 stack (`PagedViewService` delegates `translate_browsepaths_to_nodeids` to the stock `ViewService`; `OPCUA_TRANSLATE_TRACE=1` only logs the server-side translations, not a UA-TCP stub) and sends one TypeId 554 request with three BrowsePaths: `Objects --Organizes--> Demo --HasComponent--> Temperature` resolves to `ns=2;s=Demo.Temperature` with remainingPathIndex=4294967295, `NoSuchNode` returns per-result `Bad_NoMatch` (0x806f0000), and an unknown starting node returns per-result `Bad_NodeIdInvalid` (0x80330000, asyncua 1.1.8's actual code; `Bad_NodeIdUnknown` 0x80340000 is covered by the white-box fixture); evidence `docs/evidence/2026-12-31-translate-browse-paths/`.

`moon run examples/live_deadband --target native`, driven by
`scripts/run_deadband_harness.py`, starts the controlled asyncua 1.1.8 server
with `OPCUA_DEADBAND_TRACE=1` and `OPCUA_PERCENT_DEADBAND=1` (a real asyncua
stack; the absolute filter adds decision trace logging and the percent fixture
implements PercentDeadband per OPC 10000-8 §7.2 from the monitored Variable's
EURange Property; not a UA-TCP stub). It verifies a DataChangeFilter with
absolute deadband 2.0 (writes inside the deadband 25.0, 25.8, 26.5 are
suppressed while 28.0, 24.0 recover delivery, matching the server's logged
old/new decisions, `docs/evidence/2026-12-16-deadband-filter/`) and with
percent deadband 10.0 on `Analog.PercentTemperature` (EURange 0.0..100.0,
threshold 10.0: 55.0, 59.0, 66.0, 52.0 and boundary 60.0, 51.0 are suppressed
while 61.0, 48.0, 95.0 recover delivery, matching the server's logged
decisions, `docs/evidence/2026-12-17-datachange-deadband/`).

`moon run examples/live_crosscheck --target native` runs the same
Browse → Read → Write → Read-back → CloseSession closed loop against a second,
independent implementation stack: node-opcua 2.191.0 (`scripts/node-opcua/`,
server at `opc.tcp://127.0.0.1:4841` by default). `moon run
examples/live_badcode --target native`, driven by
`scripts/run_read_write_badcode_harness.py`, reproduces three real bad
StatusCodes on the controlled asyncua server: BadNodeIdUnknown `0x80340000`
for a missing node (session remains reusable), BadUserAccessDenied
`0x801F0000` for a read-only write with per-node results kept in order, and
BadSubscriptionIdInvalid `0x80280000` for an unknown subscription id, with the
bad code preserved in the result array.

## Implemented scope

- bounded UA-TCP framing and Secure Conversation chunk reassembly;
- HEL/ACK/ERR plus OPN/MSG/CLO message handling;
- independent SequenceNumber and RequestId correlation;
- local NodeId codecs covering Numeric / String / Guid / ByteString identifiers and compact encodings; MoonUA-backed Variant codecs for BuiltInType 0–22 scalars and homogeneous arrays, with local codecs for BuiltInType 23/24/25 (DataValue / Variant / DiagnosticInfo as Variant values; §5.1.9 says Variants should not carry DiagnosticInfo, and the decoder accepts encoding byte 25 tolerantly and preserves it), heterogeneous `Variant[]` (`element_type=24`), recursive nested Variants (100-level cap, meeting the Part 6 §5.1.9 requirement that decoders support at least 100 nesting levels; the 101st level is rejected explicitly; this bound is verified by locally constructed bytes in white-box tests, the live evidence covers two levels) and the DataValue container, plus validated multidimensional matrices; DataValue exposes the value, StatusCode, source/server timestamps and picosecond fractions; DiagnosticInfo decodes all seven fields with an 8-level cap on its own InnerDiagnosticInfo chain (a separate limit; Part 6 v105 §5.2.2.12 requires decoders to support at least 4 recursion levels and does not expect more than 10);
- OpenSecureChannel and anonymous Create/Activate/Close Session flows;
- Browse requests, BrowseResponse/ReferenceDescription decoding, indexed continuation points, BrowseNextRequest encoding, and typed Read request/response handling;
- BrowseNextResponse (TypeId 536) decoding with result, reference, and continuation-point byte caps; `BrowseNextRequest::new` rejects an empty array, an array over 100000 entries, and a token over 65535 bytes; a transport-independent paging planner that keeps the original result index per cursor, supports continue and explicit release, enforces max pages and max references, and fails safely on invalid or expired cursors without dropping collected references (a released cursor and a tampered cursor were reproduced returning `BadContinuationPointInvalid` on a real open62541 server, `docs/evidence/2026-12-17-browse-next-stale-cp/`);
- TranslateBrowsePathsToNodeIds (TypeId 554/557): `services/translate_browse_paths.mbt` encodes/decodes `TranslateBrowsePathsToNodeIdsRequest`/`Response` (BrowsePath/RelativePath/RelativePathElement/BrowsePathResult/BrowsePathTarget); the constructor validates at least one browse path, non-empty relativePath elements, non-null targetName, UInt16 namespace indices and 100000 caps while a null `referenceTypeId` is legal; decoding preserves per-result StatusCode/Targets and DiagnosticInfos; live evidence is `examples/live_translate_browse_paths` (`docs/evidence/2026-12-31-translate-browse-paths/`);
- WriteRequest (TypeId 673) / WriteResponse (TypeId 676) codecs, with `WriteRequest::pair_response` checking result count and pairing per-node StatusCodes to the original write items;
- cardinality-checked `ReadRequest::pair_response` mapping from ordered values back to their exact NodeId and AttributeId, with source/server timestamps and picoseconds on every result and a decoded diagnostic array on the response (4096 entries per response cap);
- connection-stage non-blocking connect with deadline mapped to a distinct error; transport-independent backoff reconnect policy (max attempts, exponential backoff, cancellable) that rebuilds the SecureChannel and Session after reconnect;
- CreateSubscription (TypeId 787/790), CreateMonitoredItems (751/754), DeleteMonitoredItems (781/784), Republish (832/835), TransferSubscriptions (841/844), all three Publish notification bodies — DataChange (811), EventNotificationList (916), StatusChangeNotification (820) — and DeleteSubscriptions (847/850) codecs; `PublishResponse::matches_subscription` verifies the subscription id, monitored-item results pair with the request, bad StatusCodes are preserved verbatim, and an unknown NotificationData type is rejected explicitly; open62541 third-implementation verification: `examples/live_crosscheck` runs CreateSubscription → CreateMonitoredItems → write-triggered DataChange → DeleteMonitoredItems → DeleteSubscriptions on the real open62541 v1.3.19 server and batch-reads three NodeIds in one `ReadRequest` (`docs/evidence/2026-12-18-open62541-subscription/`);
- DataChangeFilter (MonitoringFilter id 724): `DataChangeFilter::new` validates trigger, deadband type and value (finite, non-negative, Percent 0..100, NoDeadband must be 0); `encode_data_change_filter` / `decode_data_change_filter` roundtrip; `encode_create_monitored_items_request_with_data_change_filters` carries one optional filter per monitored item (count mismatch or EventFilter plus DataChangeFilter is rejected explicitly), while the legacy `encode_create_monitored_items_request` and `MonitoredItem` signatures stay unchanged; live evidence is `examples/live_deadband` + `scripts/run_deadband_harness.py`: absolute deadband 2.0 (`docs/evidence/2026-12-16-deadband-filter/`) and percent deadband 10.0 (controlled asyncua 1.1.8 fixture `OPCUA_PERCENT_DEADBAND=1` implementing the OPC 10000-8 §7.2 rule from the monitored Variable's EURange Property, `docs/evidence/2026-12-17-datachange-deadband/`); the Percent/NoDeadband parameter validation is covered by the 16 white-box tests;
- notification sequence tracker: duplicate numbers are dropped, lower-than-delivered numbers are stale, ahead-of-sequence jumps report the missed gap; Publish deadline and KeepAlive idle-window checks; a UA-TCP stub checks 5→accepted, 5→duplicate, 4→`Stale(5)` (high-water mark unchanged), 8→`SkippedAhead(2)`, 9→accepted on real PublishResponse frames (`docs/evidence/2026-12-15-notification-sequence/`);
- acknowledgement ledger: `AcknowledgementLedger` keeps unconfirmed sequence numbers, carries them on the next Publish, resends them after a reconnect, and never hands a server-confirmed number to the caller again; when a server returns no per-acknowledgement result the entry stays pending instead of being reported as confirmed;
- KeepAlive timeout drives the reconnect supervisor: an idle gap records one failure and schedules a backoff retry; another expiry while waiting counts against the retry budget, exhaustion and cancellation are terminal, and a recovered link resets the budget and admits requests; the pure-silent, exhaustion and cancellation paths run on the real clock in `examples/live_silent_publish` + `scripts/run_silent_publish_harness.py` (`docs/evidence/2026-12-15-silent-publish-liveness/`);
- bounded notification queue bucketed per monitored item: a full bucket discards only its own oldest item (matching `discardOldest=true`) and does not evict other buckets; a Publish batch above the per-Publish cap is rejected whole instead of silently dropping cross-item events;
- Publish timeout disposition policy: `Requeue` moves the pending request with its original body and ownership tag into an ordered bounded requeue queue that the host replays in order after reconnect; `FailBack` drops it and returns an explicit failure to the caller. The registry rejects negative, duplicate, and unknown request handles; when the requeue queue is full the excess cycle is removed from the outstanding set, counted as a FailBack, and returns a capacity error while queued entries keep their order, tags and bodies. The core preserves order, body, and ownership tag only; new handle allocation, request-header rebuild, re-encoding, and deadline re-arming belong to the host; the `live_requeue` example wires that host-side replay onto the real reconnect path: after draining the queue it assigns a fresh RequestHandle, rebuilds the header, re-encodes the old body, re-arms the deadline, and attributes the response through `entry_tag` on the new handle;
- The Session lifecycle records the expected `RequestHandle` for CreateSession, ActivateSession, and CloseSession, and fails explicitly on a mismatched or late response. The legacy `begin_create()` remains compatible; strict correlation uses `begin_create_with_handle(handle)`;
- socket edge cases driven by a local stub: mid-handshake peer close, half-frame truncation, and a non-routable connect-deadline timeout; plus socket-level unit tests on a real loopback that cover receive timeout, peer close, and half-frame truncation without the stub;
- 10 s socket receive/send timeouts mapped to distinct errors, mid-frame peer-close detection, and rejection of headers below the minimum frame size or with an unknown message type;
- Windows/Linux Native TCP complete-frame transport;
- deterministic protocol examples and real-server handshake/read examples;
- 273 Native tests and 269 tests on each JS, Wasm, and Wasm-GC backend (measured locally on 2026-12-31, zero failures);
- Ubuntu/Windows CI; the `live-interop` job runs the serial real-server chains on Ubuntu: read/write, reconnect, requeue, subscription lifecycle, bad-code, KeepAlive liveness, pure-silent Publish deadline/exhaustion/cancel, DataChangeFilter absolute and percent deadband suppression/recovery, notification queue overflow/requeue-overflow FailBack, queue overflow InfoBits and FailBack recovery (`Queue overflow InfoBits and FailBack recovery`), bucket/FailBack, and outbound/inbound multi-chunk SecureConversation. **It has run green on a GitHub runner**: the number-reconciliation baseline is `#85 @ a9de4ac` (verified 2026-12-15) with all five jobs successful, and the 0.8.0 release commit's run `#86 @ a2d88a7` is also green across all five jobs, including `live OPC UA …` and `release metadata` (see `docs/ACCEPTANCE.md`); earlier green runs are recorded in CONFORMANCE.md §8. A separate `Negative-path UA-TCP stub scenarios` step drives the programmable stub (`scripts/ua_tcp_stub.py`) through inbound sequence skip/replay, notification sequence stale/skipped, the `A` abort chunk and the `Bad_SequenceNumberInvalid` drop branch, grepping 15 markers. The open62541 job's cross-check step also greps 7 `[crosscheck-sub]` subscription/batch-Read markers (`docs/evidence/2026-12-18-open62541-subscription/`). The 0.12.0 `TranslateBrowsePathsToNodeIds against asyncua` step greps the six translate markers.

### Known boundary (caller precondition violation)

Encoders `abort` directly on out-of-range UInt32 fields and illegal
ByteString/string lengths. This is documented behavior for a caller violating a
precondition, not a handled runtime error path returned to the caller; the
library does not silently truncate out-of-range values. Within legal ranges,
truncated payloads, wrong TypeIds, illegal array lengths, and resource caps are
rejected explicitly by the decoders.

The project's **final protocol scope** is fixed in [CONFORMANCE.md](CONFORMANCE.md) §3: the
service set is a closed list, and the security configuration is permanently `SecurityPolicy None`
+ `MessageSecurityMode None` + anonymous. Later versions only deepen that scope; they do not add
services or security policies. The §8 milestones inside that scope (stub-injected out-of-order/replay,
stale or skipped notification sequence numbers, feeding the bucketed queue from a resident receive loop,
and the `A` abort chunk) were closed on 2026-12-15 by the programmable UA-TCP stub and the resident
receive loop, and are listed in [CONFORMANCE.md](CONFORMANCE.md) §8. The notification queue overflow
and bounded requeue-overflow FailBack live path was closed on 2026-12-18 on the controlled asyncua
1.1.8 stack (CONFORMANCE §4.6 row now Supported, `docs/evidence/2026-12-18-queue-overflow/`), and 0.10.12
added the queue overflow InfoBits (bit 7 set for queueSize=2, clear for queueSize=1 per §7.38), drop counts
and FailBack recovery (`docs/evidence/2026-12-19-queue-overflow/`; an overflow bit with queueSize=1 is not
constructible and is not claimed as covered). Republish error codes were constructed on 2026-12-19 via the controlled fixture `OPCUA_REPUBLISH_ERRORS=1` (CONFORMANCE §4.5 row now Supported, `docs/evidence/2026-12-19-republish-errors/`), and the `discardOldest=false` queue policy is covered by `docs/evidence/2026-12-19-discard-oldest/`; 0.11.0 adds `Republish` and `TransferSubscriptions` to the §3 final service set and closes the OPC 10000-4 §6.7 link-recovery path (ActivateSession re-assignment, TransferSubscriptions, Republish loop, resumed Publish; `docs/evidence/2026-12-30-recover-67/`, §4.4/§4.5/§4.6 rows Supported); the remaining open §4 Partial item is the real-peer `A` abort chunk trigger. The open62541 subscription chain and multi-node batch Read were closed on 2026-12-18 on the real open62541 v1.3.19 server (`docs/evidence/2026-12-18-open62541-subscription/`), and the A abort chunk remains not constructible (the pinned open62541 source has only inbound abort parsing). Read metadata and the Publish
acknowledgement send landed in 0.5.0; Renew, the response diagnostic arrays for six services, the bucketed
queue and FailBack landed in 0.6.0 with real-link evidence; event monitoring (EventFilter encoding and the
real event-notification chain) and the StatusChangeNotification chain shipped in 0.7.0. The open62541 third-implementation
cross-check is **done**: CI builds `v1.3.19` from source and runs the same
assertions; see `scripts/open62541/README.md`. The `docker/` path uses the
bundled example server, whose node set does not match the assertions, and
remains unexecuted fallback material. Permanent non-goals (full SDK, PubSub,
Companion Specifications, CTT certification, **signed/encrypted channels, certificate-chain
validation, username/password and X.509 identity tokens**, endpoint discovery
GetEndpoints/FindServers) are in
§9 — these are not "later work", this project will never do them, and the entry materials use the
same wording. The project has not taken an OPC Foundation official certification test and
does not claim CTT compliance. SecurityPolicy None with anonymous identity is
intended only for local or controlled development/test networks, not as a
production security deployment.

Second-implementation status: node-opcua 2.191.0 was installed and executed
locally as an independent implementation stack; the MoonBit client ran
Browse → Read → Write → Read-back → CloseSession against it (`live_crosscheck`).
The asyncua 1.1.8 controlled-server chain remains reproducible.

Third-implementation status: open62541 `v1.3.19` (MPL-2.0, endpoint
`opc.tcp://127.0.0.1:4842`, None policy, anonymous) **has been executed and
passed in public CI**. The `open62541 third-implementation cross-check` job
builds it from source via `scripts/open62541/build_and_run.sh` (amalgamation) on
an ubuntu runner and starts `scripts/open62541/demo_server.c`, a minimal oracle
written in this repo whose node set matches the node-opcua oracle. First green
run `48308550400`; after merging to main, run `48309399844` passed all five jobs,
with logs uploaded as the `open62541-crosscheck-log` artifact. Earlier the development
machine had no cmake/MSVC `cl`, so the first evidence came from publicly re-runnable
CI; since 2026-12-17 the same pinned source is also built and run locally with the
VS 2022 BuildTools `cl.exe` + portable CMake 3.31.6 in an ASCII work directory
(`docs/evidence/2026-12-17-browse-next-stale-cp/`). On 2026-12-18 the same oracle gained read-only `Demo.Pressure`/`Demo.Humidity` nodes and the same real server ran the subscription loop (CreateSubscription → CreateMonitoredItems → write-triggered DataChange → DeleteMonitoredItems → DeleteSubscriptions) plus a 3-node batch `Read` (`docs/evidence/2026-12-18-open62541-subscription/`). Connect with
`moon run examples/live_crosscheck --target native 127.0.0.1 4842`.

### Outstanding-flag note (`one service request is already outstanding`)

Only one service request may be in flight at a time. `send_service` records the
RequestId as outstanding; the flag is cleared only when a correlated response is
consumed by `accept_service_response`, or by `channel.reset()`. If a write or
read fails before a response arrives, the flag stays set on that channel
instance; issuing another `send_service` on the **same** instance then returns
`clientcore: one service request is already outstanding`. The reconnect paths
(`live_reconnect`, `live_liveness`, `live_requeue`) call `channel.reset()`
before rebuilding the channel, so this path is covered. A non-reconnecting
caller that reuses the same channel after a failure without resetting it is not
auto-recovered: the caller must reset/rebuild the channel or create a new
instance. A probe sent on the old channel before `reset()` may surface this error
once; the reconnect planner records it as one failure and retries.

## Layout

- `uatcp/`: transport messages, framing, and chunk assembly;
- `securechannel/`: channel headers, sequencing, and correlation;
- `uabinary/`: NodeId, Variant, DataValue and DiagnosticInfo codecs — all four NodeId encodings, BuiltInType 23/24/25 and recursive nested Variants are implemented locally, while BuiltInType 0–22 scalars and homogeneous arrays are delegated to MoonUA;
- `services/`: channel, Session, Browse/BrowseNext, TranslateBrowsePathsToNodeIds, Read/Write, and subscription service models;
- `clientcore/`: deterministic handshake and Session orchestration;
- `transport/`: Native TCP transport;
- `examples/live_read/`: reproducible live Session, Read, and clean-close acceptance case;
- `examples/live_reconnect/`: backoff reconnect and Session rebuild after the controlled server drops;
- `examples/live_subscription/`: subscription, monitored item, DataChange notification, and delete-subscription closed loop;
- `examples/live_subscription_lifecycle/`: subscription creation, monitored item, DataChange, and deletion lifecycle harness;
- `examples/handshake/`: scripted socket-free handshake timeline;
- `examples/live_handshake/`: live HEL/ACK/OPN diagnostics;
- `examples/live_liveness/`: KeepAlive idle timeout triggering backoff reconnect, subscription and monitored-item rebuild, and resumed delivery;
- `examples/live_silent_publish/`: pure-silent Publish deadline, KeepAlive idle-window exhaustion and cancel terminal states against the controlled asyncua fixture `OPCUA_SILENT_PUBLISH=1`;
- `examples/live_recover_67/`: OPC 10000-4 §6.7 link recovery (ActivateSession re-assigns the existing Session on a new SecureChannel → Republish loop → Publish resumes; after Session expiry a new Session → TransferSubscriptions moves the Subscription → Republish loop → Publish resumes), plus the 0.11.1 Phase 4 fallback branches (same-Session `Bad_NothingToDo`, untransferable subscription `Bad_SubscriptionIdInvalid` → new Subscription → Publish new value, and `sendInitialValues=true` repeat/preserve-queue branches), driven by `scripts/run_recover_67_harness.py` with fixture `OPCUA_RECOVERY_FIXTURE=1` (knobs `OPCUA_RECOVERY_SEND_INITIAL_VALUES=1`, `OPCUA_RECOVERY_REFUSE_TRANSFER_INTERVAL=777.0`);
- `examples/live_republish/`: Publish then Republish by sequence number, distinguishing `Bad_MessageNotAvailable` from `Bad_SubscriptionIdInvalid` (fixture `OPCUA_REPUBLISH_ERRORS=1`);
- `examples/live_deadband/`: DataChangeFilter absolute deadband 2.0 and percent deadband 10.0 (`Analog.PercentTemperature`, EURange 0.0..100.0) suppression and recovery timing against the controlled asyncua fixtures `OPCUA_DEADBAND_TRACE=1` and `OPCUA_PERCENT_DEADBAND=1`;
- `examples/live_queue_overflow/`: notification queue overflow (`queueSize=1` newest-only value, Overflow bit 0, sequence delta=+1), bounded requeue overflow turning into FailBack (Requeue capacity 1, queued entry order/tag/body preserved), the 0.10.12 Phase 3 path (`queueSize=2` InfoBits bit 7 set, drop counts 3/2, real-timeout FailBack entry and recovery after one server drain and a 41.5 write), and the 0.10.13 Phase 4 path (one 4-write burst contrasts `discardOldest=true` keeping 50.3/50.4 with `discardOldest=false` keeping 50.1 and replacing its tail with 50.4 carrying bit 7, then 51.5 recovers all three items);
- `examples/live_browse_next/`: BrowseNext multi-page walk over the open62541 oracle's 21-reference `Paging` object (20 children plus one `HasTypeDefinition`; maxReferencesPerNode=5, 5 pages) with paged-vs-full keyed set comparison; on the same real server it also runs the four stale/invalid continuation-point safe-failure scenarios (released cursor, tampered cursor, empty/over-limit arrays, exhausted session cursor pool);
- `examples/live_translate_browse_paths/`: OPC 10000-4 §5.8.4 TranslateBrowsePathsToNodeIds (TypeId 554/557) on the controlled asyncua 1.1.8 stack; one request with three BrowsePaths verifies relative-path resolution, `Bad_NoMatch`, and `Bad_NodeIdInvalid`, driven by `scripts/run_translate_harness.py` (`PagedViewService` delegates to the stock `ViewService`);
- `examples/live_requeue/`: timed-out request queued for replay; after reconnect a fresh handle/header are assigned, the body is re-encoded, the deadline re-armed, and the response attributed by tag;
- `examples/live_socket_edge/`: connect-deadline, mid-handshake close, and half-frame truncation socket probe;
- `examples/live_crosscheck/`: Browse/Read/Write/read-back/close closed loop against the node-opcua and open62541 independent implementation servers; since 0.10.9 it also runs a 3-node batch Read in one request and the subscription loop (CreateSubscription → CreateMonitoredItems → write-triggered DataChange → DeleteMonitoredItems → DeleteSubscriptions);
- `examples/live_read_builtin_types/`: one Read returning 25 BuiltInType nodes (including `Null`), each compared with the published value;
- `examples/live_read_xml_element/`: reads the `XmlElement` (16) family from the node-opcua oracle and compares the XML text;
- `examples/live_badcode/`: real-link rejection paths for three bad StatusCodes (unknown node, read-only node, unknown subscription id);
- `scripts/node-opcua/`: node-opcua local oracle server script and reproducible `package.json` (`node_modules/` is not committed).

## Development

```bash
moon fmt --check
moon check --target native --deny-warn
moon check --target js --deny-warn
moon check --target wasm --deny-warn
moon check --target wasm-gc --deny-warn
moon test --target native
moon test --target js
moon test --target wasm
moon test --target wasm-gc
```

Native currently runs 273/273; JS, Wasm and Wasm-GC each run 269/269 (measured locally on 2026-12-31, zero failures).

See [docs/ACCEPTANCE.md](docs/ACCEPTANCE.md) for the acceptance and submission-material self-check, [DELIVERY.md](DELIVERY.md) for reproduction steps and
[PROVENANCE.md](PROVENANCE.md) for dependency, adaptation, and license
boundaries.

## Why the generated `.mbti` files are committed

Six `pkg.generated.mbti` files are kept in the repository: `clientcore/pkg.generated.mbti`, `securechannel/pkg.generated.mbti`, `services/pkg.generated.mbti`, `uabinary/pkg.generated.mbti`, `uatcp/pkg.generated.mbti`, and `examples/handshake/pkg.generated.mbti`. They are generated by `moon check` / `moon info` (the file header says `// Generated using moon info, DON'T EDIT IT` and itself has no moonc version string; this round's toolchain is `moon 0.1.20261126 (ccd306a 2026-11-26)`) and pin the cross-package API contract so reviewers and callers can see public signature changes directly. If they were untracked, every `moon check` would regenerate them and drown review diffs in generated noise while making accidental public API changes easy to miss. Change public API in source and let `moon check` regenerate; do not edit these files by hand.

### Original work vs reused dependency

Measured by source lines in this tree (`_build` and `.mooncakes` excluded): UA-TCP framing 878, SecureChannel 438, service messages 3961, client orchestration 2477, native transport 248 — 8002 lines in total; the `uabinary` codec layer is 1701 lines (`variant.mbt` 1092, `diagnostic_info.mbt` 316, `node_id.mbt` 293), about 17.5% of the MoonBit source.

Exactly one thing is reused: binary encoding of BuiltInType 0–22 scalars and homogeneous arrays plus StatusCode (`uabinary/variant.mbt` delegates to `@moonua.UaWriter` / `UaReader`, with local conversion and boundary checks on top). BuiltInType 23/24/25 as Variant values, heterogeneous `element_type=24` arrays, recursive nested Variants (100-level cap, meeting the Part 6 §5.1.9 requirement that decoders support at least 100 nesting levels; the 101st level is rejected explicitly; this bound is verified by locally constructed bytes in white-box tests, the live evidence covers two levels) and the DataValue container are encoded and decoded locally, because `moonua@0.3.0` has no `Variant` case in `VariantValue` and `VariantArray::from_values` rejects nested arrays. Everything else is local: all four NodeId encodings (`uabinary/node_id.mbt`, implemented here for the Part 6 byte lengths rather than reused), UA-TCP frame headers and chunk reassembly, SecureChannel sequencing and message security headers, every service request/response structure, and the session/connection state machines behind Browse, Read, Write and Subscription.

The split is defensible: codecs are a replaceable pure-function layer whose reuse does not carry away protocol understanding, while framing, sequencing and service orchestration are the protocol behavior the project exists to demonstrate.

## License

MIT
