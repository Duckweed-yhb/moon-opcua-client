# Provenance and ecosystem relationship

## Native TCP transport

`transport/tcp_stub.c` and its MoonBit FFI boundary are adapted from the
author's `Duckweed-yhb/moon-mqtt` native transport. The OPC UA version uses
project-specific symbols and adds UA-TCP frame validation and reassembly; it
does not copy MQTT protocol or client logic.

`moon-opcua-client` is an original MoonBit implementation of the client-side
layers that sit above OPC UA Binary Encoding: UA-TCP framing and chunking,
SecureChannel sequencing, service messages, and connection state machines.

## Reused MoonBit dependency

- [`oilleelssq-wq/moonua`](https://github.com/oilleelssq-wq/MoonUA), version
  `0.3.0`, Apache-2.0: OPC UA Binary Encoding primitives and data-model codecs.

The `uabinary` package is a narrow compatibility facade over MoonUA. It keeps
the project's focused API while delegating BuiltInType 0–22 Variant scalars,
homogeneous arrays and StatusCode work to MoonUA. BuiltInType 23 (DataValue),
24 (Variant) and 25 (DiagnosticInfo) as Variant values, `element_type=24` arrays
with heterogeneous elements, recursive nested Variants and the DataValue
container are encoded and decoded locally in `uabinary/variant.mbt`, because
MoonUA 0.3.0 has no branches for them (`VariantValue` lacks a Variant case and
`VariantArray::from_values` rejects nested arrays). NodeId wire encoding and
decoding is implemented locally to
enforce the exact Part 6 byte lengths needed by real Session tokens, covering
Numeric, String, Guid, and ByteString identifiers with TwoByte / FourByte /
Numeric / String compact forms. The facade deliberately exposes only the
subset required by the current Browse, Read, Write, and Subscription client
milestone.

## Specifications and behavioral references

- OPC UA Parts 2/3/4/6 define security terminology, address-space data model,
  service parameters, and wire behavior; the per-Part release versions are fixed
  in CONFORMANCE.md §2. Specifications are used as documentation, not copied code.
- Service TypeIds (CreateSubscription 787/790, CreateMonitoredItems 751/754,
  Publish 826/829, DeleteSubscriptions 847/850, DataChangeNotification 809)
  are cross-checked against asyncua `ua/object_ids.py`; field order follows
  Part 4 service parameters.
- The OPC UA Core baseline (Part 2/3/4/6 release versions and access date) and
  the conformance endpoint are recorded in [CONFORMANCE.md](CONFORMANCE.md) §2.
- Controlled-server interoperability runs against three independent stacks:
  asyncua 1.1.8 (`opc.tcp://127.0.0.1:4840`), node-opcua 2.191.0
  (`opc.tcp://127.0.0.1:4841`) and open62541 v1.3.19 (`opc.tcp://127.0.0.1:4842`),
  all with `SecurityPolicy None` and anonymous identity.
- The socket-edge harness uses a local Python stub that only drives transport-layer
  close, half-frame truncation, and connect-deadline paths; it does not negotiate a
  security policy or reply OPN, so TLS/policy-failure modes are out of its scope.
- Second independent implementation: [node-opcua](https://github.com/node-opcua/node-opcua)
  2.191.0 (npm) was installed and executed locally as an independent oracle stack;
  the MoonBit client ran Browse → Read → Write → Read-back → CloseSession against it
  (`scripts/node-opcua/`, `node_modules/` is not committed). [open62541](https://github.com/open62541/open62541)
  `v1.3.19`, MPL-2.0, is the third independent stack and **has been built from source
  and run in public CI**: the `open62541 third-implementation cross-check` job builds
  the amalgamation via `scripts/open62541/build_and_run.sh`, starts this repository's
  own minimal oracle `scripts/open62541/demo_server.c` (endpoint
  `opc.tcp://127.0.0.1:4842`, None policy, anonymous), and `examples/live_crosscheck`
  passes the same assertions (first green run `48308550400` @ `e4fe801`, log uploaded
  as artifact `open62541-crosscheck-log`). The Windows development machine has neither
  docker, cmake, nor an MSVC `cl`, so it was **not built locally**; the evidence comes
  from publicly reproducible CI. The `docker/` path uses open62541's bundled example
  server whose node set does not match the assertions and remains unexecuted.
  Node v22.23.2 and npm 10.9.8 are available locally.
- [Eclipse Milo](https://github.com/eclipse/milo), EPL-2.0, is a behavioral
  reference for client concepts. No Milo source code is copied or translated.

No source from open62541 or Eclipse Milo is included in this repository. The
project itself is distributed under MIT; third-party dependencies retain their
own licenses.
