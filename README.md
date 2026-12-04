# moon-opcua-client

`moon-opcua-client` is a MoonBit-native OPC UA client core. The project aims to
provide reusable UA-TCP transport, secure-channel/session state machines, and
common service calls for industrial devices, gateways, simulators, and data
acquisition applications.

## Current implementation

The repository currently provides the deterministic, cross-platform foundations
needed before a real socket client is introduced:

- the 8-byte UA-TCP message header;
- `HEL` (Hello) encoding and decoding;
- `ACK` (Acknowledge) encoding and decoding;
- `ERR` (Error) encoding and decoding;
- strict little-endian and UTF-8 primitives;
- a bounded incremental framer for partial and sticky TCP reads;
- bounded `C`/`F` secure-conversation chunk reassembly and `A` abort handling;
- independent SequenceNumber and RequestId state with rollover checks;
- compact numeric and string NodeId encoding;
- scalar Boolean, Int32, UInt32, Double, and String Variants;
- DataValue value/status decoding;
- common service RequestHeader encoding;
- OpenSecureChannel request/response encoding, channel tokens, and renewal;
- complete final `OPN`, `MSG`, and `CLO` Secure Conversation framing;
- anonymous SecurityPolicy None CreateSession request encoding;
- default-view Browse and typed Read request encoding;
- a socket-independent `HEL -> ACK -> OPN -> ChannelOpen` state machine;
- malformed-frame rejection;
- 44 tests on native, JavaScript, Wasm, and Wasm-GC backends;
- Ubuntu and Windows CI for formatting, warning-free checks, builds, and tests.

This is intentionally a protocol foundation rather than a claim of complete
OPC UA support.

## Planned layers

1. CreateSession response and anonymous ActivateSession request/response.
2. Browse and Read response decoding.
3. Native TCP Hello/Acknowledge/OpenSecureChannel interoperability.
4. Session activation, closure, and reconnect handling.
5. open62541 interoperability tests and diagnostics.
6. Write and subscriptions as follow-up milestones.

## Package layout

- `uatcp/`: transport headers, handshake messages, framing, and chunks;
- `securechannel/`: channel-local sequence and request correlation state;
- `uabinary/`: NodeId, Variant, and DataValue binary encoding;
- `services/`: channel, session, Browse, and Read service models;
- `clientcore/`: deterministic connection orchestration without socket I/O;
- `examples/handshake/`: scripted end-to-end handshake timeline.

## Non-goals for v0.1

- implementing every OPC UA service;
- replacing a full OPC UA server SDK;
- claiming secure production deployment with `SecurityPolicy None`;
- duplicating existing OPC UA binary-codec work without an interoperability
  reason.

## Development

```bash
moon check
moon test
moon test --target js
moon test --target wasm
moon test --target wasm-gc
```

Run the socket-free handshake timeline:

```bash
moon run examples/handshake --target native
```

The example scripts a server peer and exercises HEL, ACK, OPN correlation, and
channel-token installation. It does not claim live network interoperability;
that remains a separate Native transport milestone.

## License

MIT
