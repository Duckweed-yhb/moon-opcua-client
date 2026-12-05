# moon-opcua-client

[简体中文](README.md) | English

`moon-opcua-client` is a MoonBit-native OPC UA client core. It provides reusable UA-TCP transport, secure-channel/session state machines, and common service calls for industrial devices, gateways, simulators, and data-acquisition applications.

## Installation

```bash
moon add Duckweed/moon-opcua-client@0.1.0
```

The module uses the MoonBit 1.0 `moon.pkg` package format and requires `moonc` 1.0.0-rc1 or newer.

## Current implementation

- UA-TCP 8-byte message headers and `HEL`, `ACK`, and `ERR` codecs;
- strict little-endian and UTF-8 primitives;
- bounded incremental framing for partial and sticky TCP reads;
- bounded `C`/`F` chunk reassembly and `A` abort handling;
- independent SequenceNumber and RequestId state with rollover checks;
- MoonUA-backed NodeId, scalar Variant, and DataValue codecs;
- common service RequestHeader encoding;
- OpenSecureChannel request/response, channel tokens, and renewal;
- final `OPN`, `MSG`, and `CLO` Secure Conversation framing;
- anonymous SecurityPolicy None CreateSession request encoding;
- anonymous ActivateSession requests plus server-nonce and certificate-result response decoding;
- CloseSession request/response support with optional subscription deletion;
- default-view Browse requests, typed Read requests, and ordered Read response/DataValue decoding;
- a socket-independent `HEL -> ACK -> OPN -> ChannelOpen` state machine;
- a transport-independent `Create -> Activate -> Active -> Close` Session lifecycle;
- malformed-frame rejection;
- 54 tests on each of the native, JavaScript, Wasm, and Wasm-GC backends;
- Ubuntu and Windows CI for formatting, warning-free checks, builds, and tests.

This is a protocol foundation, not a claim of complete OPC UA support.

## Planned layers

1. CreateSession response decoding and direct Session-state integration.
2. Browse response decoding, plus timestamp and diagnostic support for Read responses.
3. Native TCP Hello/Acknowledge/OpenSecureChannel interoperability.
4. Integrate the existing Session lifecycle with request correlation, reconnect, and abnormal-close recovery.
5. open62541 interoperability tests and diagnostics.
6. Write and subscriptions as follow-up milestones.

## Package layout

- `uatcp/`: transport headers, handshake messages, framing, and chunks;
- `securechannel/`: sequence and request-correlation state;
- `uabinary/`: focused NodeId/Variant/DataValue facade over MoonUA;
- `services/`: channel, session, Browse, and Read service models;
- `clientcore/`: deterministic channel-handshake and Session-lifecycle orchestration without socket I/O;
- `examples/handshake/`: scripted end-to-end handshake timeline.

## Non-goals for v0.1

- implementing every OPC UA service;
- replacing a complete OPC UA server SDK;
- claiming secure production deployment with `SecurityPolicy None`;
- duplicating existing binary-codec work without an interoperability reason.

## Ecosystem reuse and provenance

The project depends on `oilleelssq-wq/moonua@0.3.0` (Apache-2.0) for shared OPC UA Binary Encoding primitives. The local `uabinary` package adapts MoonUA's complete model to the smaller client-facing surface and normalizes a documented TwoByte NodeId compatibility difference. UA-TCP, SecureChannel, service messages, and client orchestration remain original implementations in this project.

See [PROVENANCE.md](PROVENANCE.md) for dependency boundaries, specifications, behavioral references, and license notes.

## Development

```bash
moon check --target native --deny-warn
moon check --target js --deny-warn
moon check --target wasm --deny-warn
moon check --target wasm-gc --deny-warn
moon test --target native
moon test --target js
moon test --target wasm
moon test --target wasm-gc
```

All four targets currently pass 54/54 tests. GitHub Actions runs the same formatting, checking, building, testing, and handshake-example workflow on Ubuntu and Windows.

Run the socket-free handshake timeline:

```bash
moon run examples/handshake --target native
```

The example scripts a server peer and exercises HEL, ACK, OPN correlation, and channel-token installation. It does not claim live network interoperability; that remains a separate Native transport milestone.

See [DELIVERY.md](DELIVERY.md) for the release and acceptance reproduction checklist, and [CHANGELOG.md](CHANGELOG.md) for version history.

## License

MIT
