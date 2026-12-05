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
the project's existing focused API while delegating NodeId, Variant, DataValue,
and StatusCode wire encoding and decoding to MoonUA. It deliberately exposes
only the subset required by the current Browse and Read client milestone.

MoonUA 0.3.0 currently emits and expects an additional zero namespace byte for
TwoByte NodeIds. `uabinary/node_id.mbt` normalizes that representation to OPC UA
Part 6 (`encoding byte + UInt8 identifier`). The behavior is covered by the
repository's protocol vectors and all four MoonBit targets. This compatibility
work is kept explicit so it can be removed after the upstream behavior changes.

## Specifications and behavioral references

- OPC UA Part 4 (Services) and Part 6 (Mappings) define protocol fields and
  wire behavior. Specifications are used as documentation, not copied code.
- [open62541](https://github.com/open62541/open62541), MPL-2.0, is planned as
  an independent interoperability oracle and test server.
- [Eclipse Milo](https://github.com/eclipse/milo), EPL-2.0, is a behavioral
  reference for client concepts. No Milo source code is copied or translated.

No source from open62541 or Eclipse Milo is included in this repository. The
project itself is distributed under MIT; third-party dependencies retain their
own licenses.
