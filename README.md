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
- OpenSecureChannel request encoding for issue and renewal;
- malformed-frame rejection;
- 26 tests on native, JavaScript, Wasm, and Wasm-GC backends;
- Ubuntu and Windows CI for formatting, warning-free checks, builds, and tests.

This is intentionally a protocol foundation rather than a claim of complete
OPC UA support.

## Planned layers

1. OpenSecureChannel response and channel-token handling.
2. Native TCP Hello/Acknowledge/OpenSecureChannel interoperability.
3. Session creation, activation, and closure.
4. Browse and Read service calls.
5. Reconnection, diagnostics, and open62541 interoperability tests.
6. Write and subscriptions as follow-up milestones.

## Package layout

- `uatcp/`: transport headers, handshake messages, framing, and chunks;
- `securechannel/`: channel-local sequence and request correlation state;
- `uabinary/`: NodeId, Variant, and DataValue binary encoding;
- `services/`: common request headers and service request models.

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
