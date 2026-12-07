# moon-opcua-client

[简体中文](README.md) | English

`moon-opcua-client` is a MoonBit-native OPC UA client core for industrial
devices, gateways, simulators, and data-acquisition applications. It provides
UA-TCP transport, SecurityPolicy None SecureChannel/Session orchestration, and
focused service codecs without claiming complete OPC UA coverage.

## Installation

```bash
moon add Duckweed/moon-opcua-client@0.1.0
```

Mooncakes `0.1.0` is the published protocol-core release. The live Native MVP
described below is complete on GitHub `main` and will be included in the next
release. The project requires `moonc` 1.0.0-rc1 or newer.

## Live controlled-server read

```bash
python -m pip install -r scripts/requirements-interop.txt
python scripts/run_test_server.py
# In another terminal:
moon run examples/live_read --target native
```

The Native client performs `HEL/ACK -> OpenSecureChannel -> CreateSession ->
ActivateSession -> Browse -> Read -> CloseSession` over a real TCP connection, discovers the Temperature node under Objects/Demo, and reads
`ns=2;s=Demo.Temperature` as the Double value `23.5`, and closes the Session
cleanly.

## Implemented scope

- bounded UA-TCP framing and Secure Conversation chunk reassembly;
- HEL/ACK/ERR plus OPN/MSG/CLO message handling;
- independent SequenceNumber and RequestId correlation;
- MoonUA-backed NodeId, Variant, and DataValue codecs;
- OpenSecureChannel and anonymous Create/Activate/Close Session flows;
- Browse requests, BrowseResponse/ReferenceDescription decoding, indexed continuation points, BrowseNextRequest encoding, and typed Read request/response handling;
- cardinality-checked `ReadRequest::pair_response` mapping from ordered values back to their exact NodeId and AttributeId;
- Windows/Linux Native TCP complete-frame transport;
- deterministic protocol examples and real-server handshake/read examples;
- 66 Native tests and 65 tests on each JS, Wasm, and Wasm-GC backend;
- Ubuntu/Windows CI, including a controlled-server live read on Ubuntu.

Not yet implemented: BrowseNextResponse and live paged browsing, Write, Subscription, encrypted security
policies, reconnection, and production-grade timeout recovery. SecurityPolicy
None is intended only for local or controlled test networks.

## Layout

- `uatcp/`: transport messages, framing, and chunk assembly;
- `securechannel/`: channel headers, sequencing, and correlation;
- `uabinary/`: focused MoonUA compatibility facade;
- `services/`: channel, Session, Browse, and Read service models;
- `clientcore/`: deterministic handshake and Session orchestration;
- `transport/`: Native TCP transport;
- `examples/live_read/`: reproducible live Session, Read, and clean-close acceptance case.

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

See [DELIVERY.md](DELIVERY.md) for reproduction steps and
[PROVENANCE.md](PROVENANCE.md) for dependency, adaptation, and license
boundaries.

## License

MIT
