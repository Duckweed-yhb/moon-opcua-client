// Raw UA-TCP probe: determine what frame a node-opcua 2.191.0 server writes
// back when the client feeds it messages the server cannot reassemble.
//
// This harness speaks only the bare transport layer by hand. It performs a
// HEL -> ACK handshake, then pushes one of:
//   PROBE_MODE=single    a single MSG/F chunk with an unknown secure token;
//   PROBE_MODE=oversize  a single MSG/F chunk whose frame size already exceeds
//                        the server's clamped maxMessageSize, so the size guard
//                        fires before header/token validation;
//   PROBE_MODE=overflow  a MSG/C chunk followed by a MSG/F chunk whose combined
//                        assembled size exceeds the server's clamped
//                        maxMessageSize (server started with
//                        OPCUA_MAX_MESSAGE_SIZE small).
//
// Every server -> client frame is parsed far enough to record the three-byte
// message type, the fourth chunk byte, the declared message size, and for ERR
// frames the raw StatusCode and UTF-8 reason verbatim. The probe reports
// whether any frame carried chunk type 0x41 ("A", Abort).
//
// Reproduce:
//   cd scripts/node-opcua
//   node probe_abort_frames.mjs
//
// This script is not part of the MoonBit package and its dependencies are not
// committed to the repository.

import net from "node:net";

const HOST = process.env.OPCUA_HOST || "127.0.0.1";
const PORT = Number(process.env.OPCUA_PORT || 4841);
const MODE = process.env.PROBE_MODE || "single";
const REPLY_WAIT_MS = Number(process.env.PROBE_WAIT_MS || 1500);

function u32(buf, off) {
  return buf.readUInt32LE(off);
}

function putU32(buf, off, value) {
  buf.writeUInt32LE(value >>> 0, off);
}

function encodeHello() {
  const url = `opc.tcp://${HOST}:${PORT}`;
  const urlBuf = Buffer.from(url, "utf8");
  const body = Buffer.alloc(20 + 4 + urlBuf.length);
  let o = 0;
  putU32(body, o, 0); // protocolVersion
  o += 4;
  putU32(body, o, 65536); // receiveBufferSize
  o += 4;
  putU32(body, o, 65536); // sendBufferSize
  o += 4;
  putU32(body, o, 65536); // maxMessageSize
  o += 4;
  putU32(body, o, 256); // maxChunkCount
  o += 4;
  putU32(body, o, urlBuf.length);
  o += 4;
  urlBuf.copy(body, o);
  const frame = Buffer.alloc(8 + body.length);
  frame.write("HEL", 0, "ascii");
  frame[3] = 0x46; // 'F'
  putU32(frame, 4, frame.length);
  body.copy(frame, 8);
  return frame;
}

function encodeMsgChunk(chunkChar, sequenceNumber, requestId, body) {
  const header = Buffer.alloc(24);
  header.write("MSG", 0, "ascii");
  header[3] = chunkChar.charCodeAt(0);
  putU32(header, 4, 24 + body.length);
  putU32(header, 8, 0); // secureChannelId
  putU32(header, 12, 0); // tokenId
  putU32(header, 16, sequenceNumber);
  putU32(header, 20, requestId);
  return Buffer.concat([header, body]);
}

function parseFrame(frame) {
  const type = frame.subarray(0, 3).toString("ascii");
  const chunk = frame[3];
  const size = u32(frame, 4);
  const chunkChar = String.fromCharCode(chunk);
  const record = { type, chunk: chunkChar, chunkHex: "0x" + chunk.toString(16), size };
  if (type === "ERR") {
    record.status = u32(frame, 8);
    const reasonLen = u32(frame, 12);
    record.reason = frame.subarray(16, 16 + reasonLen).toString("utf8");
  } else if (type === "ACK") {
    record.ack = {
      protocolVersion: u32(frame, 8),
      receiveBufferSize: u32(frame, 12),
      sendBufferSize: u32(frame, 16),
      maxMessageSize: u32(frame, 20),
      maxChunkCount: u32(frame, 24),
    };
  }
  record.hex = frame.subarray(0, Math.min(40, frame.length)).toString("hex");
  return record;
}

const frames = [];
let buffer = Buffer.alloc(0);
let sawAck = false;
let sawAbort = false;
let socketClosed = false;

function drain() {
  for (;;) {
    if (buffer.length < 8) return;
    const size = u32(buffer, 4);
    if (size < 8 || size > 16 * 1024 * 1024) {
      console.log(`parse: invalid declared frame size=${size}`);
      return;
    }
    if (buffer.length < size) return;
    const frame = buffer.subarray(0, size);
    const record = parseFrame(Buffer.from(frame));
    frames.push(record);
    if (record.chunkHex === "0x41") sawAbort = true;
    if (record.type === "ACK") sawAck = true;
    buffer = buffer.subarray(size);
  }
}

const socket = net.connect(PORT, HOST, () => {
  console.log(`probe: connected to ${HOST}:${PORT} mode=${MODE}`);
  socket.write(encodeHello());
});

socket.on("data", (chunk) => {
  buffer = Buffer.concat([buffer, chunk]);
  drain();
  if (sawAck && MODE === "single") {
    socket.write(encodeMsgChunk("F", 1, 1, Buffer.alloc(16, 0)));
  } else if (sawAck && MODE === "oversize") {
    socket.write(encodeMsgChunk("F", 1, 1, Buffer.alloc(400, 0)));
  } else if (sawAck && MODE === "overflow") {
    socket.write(encodeMsgChunk("C", 1, 1, Buffer.alloc(200, 0)));
    socket.write(encodeMsgChunk("F", 2, 1, Buffer.alloc(200, 0)));
  }
});

socket.on("close", () => {
  socketClosed = true;
});

socket.on("error", (err) => {
  console.log(`probe: socket error: ${err.message}`);
});

setTimeout(() => {
  for (const [i, record] of frames.entries()) {
    let line = `reply#${i + 1} type=${record.type} chunk=${record.chunk}(${record.chunkHex}) size=${record.size}`;
    if (record.ack) {
      line += ` ack=${JSON.stringify(record.ack)}`;
    }
    if (record.status !== undefined) {
      line += ` status=0x${record.status.toString(16).padStart(8, "0")} reason="${record.reason}"`;
    }
    line += ` hex=${record.hex}`;
    console.log(line);
  }
  console.log(`abort_chunk_seen=${sawAbort ? "yes" : "no"}`);
  console.log(`socket_closed=${socketClosed ? "yes" : "no"}`);
  const errFrames = frames.filter((f) => f.type === "ERR");
  if (errFrames.length > 0) {
    console.log(`verdict: server replied ${errFrames.length} ERR frame(s); no A abort chunk was observed on the wire`);
  } else if (frames.length === 0) {
    console.log("verdict: no server frame captured");
  } else {
    console.log("verdict: other frame types observed; see reply lines above");
  }
  socket.destroy();
  process.exit(frames.length > 0 ? 0 : 2);
}, REPLY_WAIT_MS);
