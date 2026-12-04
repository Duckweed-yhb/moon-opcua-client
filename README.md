# moon-opcua-client

`moon-opcua-client` is a MoonBit-native OPC UA client core. The project aims to
provide reusable UA-TCP transport, secure-channel/session state machines, and
common service calls for industrial devices, gateways, simulators, and data
acquisition applications.

## Current milestone

The first milestone implements the deterministic, cross-platform UA-TCP layer:

- the 8-byte UA-TCP message header;
- `HEL` (Hello) encoding and decoding;
- `ACK` (Acknowledge) encoding and decoding;
- strict little-endian and UTF-8 primitives;
- partial-frame and sticky-packet splitting;
- malformed-frame rejection;
- tests on native, JavaScript, Wasm, and Wasm-GC backends.

This is intentionally a protocol foundation rather than a claim of complete
OPC UA support.

## Planned layers

1. UA-TCP handshake and framing.
2. SecureChannel with `SecurityPolicy None` for local interoperability.
3. Session creation, activation, and closure.
4. Browse and Read service calls.
5. Reconnection, diagnostics, and open62541 interoperability tests.
6. Write and subscriptions as follow-up milestones.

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

## License

MIT
