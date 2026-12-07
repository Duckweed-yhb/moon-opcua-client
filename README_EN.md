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

Publish state must be verified live with `moon view Duckweed/moon-opcua-client@0.2.0`.
The source `moon.mod` is prepared as `0.2.0`, but the Mooncakes registry currently
publishes only `0.1.0` (released 2026-12-05). The install command above refers to the
published version; the live Native chain described below is complete on GitHub `main`
and has not been packaged yet. The project requires `moonc` 1.0.0-rc1 or newer.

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

## Implemented scope

- bounded UA-TCP framing and Secure Conversation chunk reassembly;
- HEL/ACK/ERR plus OPN/MSG/CLO message handling;
- independent SequenceNumber and RequestId correlation;
- MoonUA-backed NodeId, Variant, and DataValue codecs;
- OpenSecureChannel and anonymous Create/Activate/Close Session flows;
- Browse requests, BrowseResponse/ReferenceDescription decoding, indexed continuation points, BrowseNextRequest encoding, and typed Read request/response handling;
- BrowseNextResponse (TypeId 536) decoding with result, reference, and continuation-point byte caps; a transport-independent paging planner that keeps the original result index per cursor, supports continue and explicit release, enforces max pages and max references, and fails safely on invalid or expired cursors without dropping collected references;
- WriteRequest (TypeId 673) / WriteResponse (TypeId 676) codecs, with `WriteRequest::pair_response` checking result count and pairing per-node StatusCodes to the original write items;
- cardinality-checked `ReadRequest::pair_response` mapping from ordered values back to their exact NodeId and AttributeId;
- 10 s socket receive/send timeouts mapped to distinct errors, mid-frame peer-close detection, and rejection of headers below the minimum frame size or with an unknown message type;
- Windows/Linux Native TCP complete-frame transport;
- deterministic protocol examples and real-server handshake/read examples;
- 87 Native tests and 86 tests on each JS, Wasm, and Wasm-GC backend;
- Ubuntu/Windows CI, including a controlled-server live browse, read, write, and close on Ubuntu.

Not yet implemented: Subscription, response RequestHandle correlation, read
response timestamps/diagnostics, encrypted/signed security policies, certificates,
reconnection, and connection-stage timeout recovery. SecurityPolicy None is
intended only for local or controlled test networks.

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
