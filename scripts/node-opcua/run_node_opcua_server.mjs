// Independent OPC UA server built on node-opcua (a stack completely separate from
// the asyncua reference server used elsewhere in this repository). It exists
// only as a second-implementation cross-check oracle for the MoonBit client:
// Browse -> Read -> Write -> Read back -> CloseSession against this process.
//
// Reproduce:
//   cd scripts/node-opcua
//   npm install node-opcua@2.191.0 --no-audit --no-fund
//   node run_node_opcua_server.mjs
//
// This script is not part of the MoonBit package and its dependencies are not
// committed to the repository.

import { OPCUAServer, DataType, Variant } from "node-opcua";

const PORT = Number(process.env.OPCUA_PORT || 4841);
const HOST = process.env.OPCUA_HOST || "127.0.0.1";

// Optional transport-limit overrides, used only by the abort-chunk probe.
// Unset by default; the oracle keeps stock node-opcua limits for cross-checking.
// The hook replaces the default adjustLimitsWithParameters clamp and returns
// the server-side inbound ceilings announced back in the ACK.
function envInt(name) {
  const raw = process.env[name];
  return raw === undefined || raw === "" ? null : Number(raw);
}
const overrideLimits = {
  maxMessageSize: envInt("OPCUA_MAX_MESSAGE_SIZE"),
  maxChunkCount: envInt("OPCUA_MAX_CHUNK_COUNT"),
  receiveBufferSize: envInt("OPCUA_RECEIVE_BUFFER_SIZE"),
  sendBufferSize: envInt("OPCUA_SEND_BUFFER_SIZE"),
};
const hasOverride = Object.values(overrideLimits).some((v) => v !== null);
const transportSettings = hasOverride
  ? {
      adjustTransportLimits: (hello) => ({
        receiveBufferSize:
          overrideLimits.receiveBufferSize ?? hello.receiveBufferSize ?? 65536,
        sendBufferSize:
          overrideLimits.sendBufferSize ?? hello.sendBufferSize ?? 65536,
        maxMessageSize:
          overrideLimits.maxMessageSize ?? hello.maxMessageSize ?? 16_777_216,
        maxChunkCount:
          overrideLimits.maxChunkCount ?? hello.maxChunkCount ?? 256,
      }),
    }
  : undefined;

// Persisted source values; only Temperature is writable on the server side.
const source = {
  Temperature: 23.5,
  Pressure: 101.3,
  Humidity: 45.0,
  Level: 0.62,
  Flow: 12.4,
};

const server = new OPCUAServer({
  port: PORT,
  hostname: HOST,
  serverInfo: {
    applicationUri: "urn:moonbit:moon-opcua-client:node-opcua-oracle",
    applicationName: { text: "moon-opcua-client node-opcua oracle" },
  },
  buildInfo: {
    productName: "moon-opcua-client",
    manufacturerName: "moonbit local oracle",
    buildNumber: "0",
    versionString: "0.2.0",
  },
  // Anonymous + SecurityPolicy.None are the only profiles exercised by the
  // MoonBit client in this repository; the security stack itself is out of scope.
  defaultSecureTokenLifetime: 60000,
  transportSettings,
});

await server.initialize();

const addressSpace = server.engine.addressSpace;
if (!addressSpace) throw new Error("addressSpace not initialized");

const namespace = addressSpace.getOwnNamespace();

const demo = namespace.addObject({
  browseName: "Demo",
  organizedBy: addressSpace.rootFolder.objects,
});

function addSensor(name, initialValue, writable) {
  const variable = namespace.addVariable({
    browseName: name,
    componentOf: demo,
    dataType: DataType.Double,
    minimumSamplingInterval: 100,
    accessLevel: writable ? "CurrentRead | CurrentWrite" : "CurrentRead",
    value: {
      get: () => new Variant({ dataType: DataType.Double, value: source[name] }),
      set: (variant) => {
        if (variant && typeof variant.value === "number") {
          source[name] = variant.value;
        }
      },
    },
  });
  return variable;
}

addSensor("Temperature", source.Temperature, true);
addSensor("Pressure", source.Pressure, false);
addSensor("Humidity", source.Humidity, false);
addSensor("Level", source.Level, false);
addSensor("Flow", source.Flow, false);

// Publishes on a fixed string NodeId so the acknowledgement-interval probe
// (examples/live_publish_results) can subscribe to it without a Browse step.
// node-opcua returns a per-acknowledgement PublishResult for Publish requests
// that carry SubscriptionAcknowledgements, which the asyncua reference server
// never does; that is the whole reason this second implementation is used here.
const ackProbe = namespace.addVariable({
  nodeId: "ns=1;s=Demo.AckProbe",
  browseName: "AckProbe",
  componentOf: demo,
  dataType: DataType.Double,
  accessLevel: "CurrentRead",
  value: {
    get: () => new Variant({ dataType: DataType.Double, value: source.Temperature }),
  },
});

// BuiltInType 16 (XmlElement). asyncua 1.1.8 has no XmlElement variant encoder
// at all (scripts/preflight_asyncua_xmlelement.py records the TypeError), so
// the only independent stack that can publish one is node-opcua. The value is
// carried as a UTF-8 String on the wire, which is what the client decodes and
// what examples/live_read_xml_element compares against.
const xmlElementText = "<Demo><v>7</v></Demo>";
const xmlElementProbe = namespace.addVariable({
  nodeId: "ns=1;s=Demo.XmlElement",
  browseName: "XmlElement",
  componentOf: demo,
  dataType: DataType.XmlElement,
  accessLevel: "CurrentRead",
  value: {
    get: () =>
      new Variant({
        dataType: DataType.XmlElement,
        // node-opcua keeps an XmlElement as the XML text itself; its encoder
        // hands that string straight to encodeString.
        value: xmlElementText,
      }),
  },
});

await server.start();

const endpointUrl = server.getEndpointUrl();
console.log(`OPC UA node-opcua oracle server ready: ${endpointUrl}`);
console.log("node-opcua version: 2.191.0");

for (const name of Object.keys(source)) {
  const node = demo.getComponentByName(name);
  if (node) {
    console.log(`  node ${node.nodeId.toString()} browseName=${name}`);
  }
}
console.log(`  node ${ackProbe.nodeId.toString()} browseName=AckProbe`);
console.log(`  node ${xmlElementProbe.nodeId.toString()} browseName=XmlElement`);

function shutdown(signal) {
  console.log(`\nreceived ${signal}, shutting down node-opcua oracle`);
  server.shutdown(0).then(() => process.exit(0));
}
process.on("SIGINT", () => shutdown("SIGINT"));
process.on("SIGTERM", () => shutdown("SIGTERM"));
