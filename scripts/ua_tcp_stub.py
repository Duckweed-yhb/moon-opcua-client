"""Minimal programmable UA-TCP stub for negative-path evidence.

Standard library only. It speaks just enough OPC UA binary to bring a client
to ``ChannelOpen`` (HEL -> ACK, OPN(SecurityPolicy None) -> OPN response), then
hands every subsequent MSG frame to a scenario callback. That lets a harness
inject frames none of the three reference servers will ever send:

* out-of-order and replayed inbound SequenceNumbers (Part 4 strict order);
* stale and skipped Publish notification sequence numbers;
* an ``A`` abort chunk in the middle of a ``C``/``F`` reassembly;
* a ``Bad_SequenceNumberInvalid`` (0x80880000) per-acknowledgement result.

The stub is a test fixture, not a server implementation: it decodes only the
fixed headers it needs, echoes the client's RequestId, and takes channel id,
token id and every response body from the scenario. Nothing here is shipped in
the MoonBit package, and the client never treats the stub as an interoperability
peer: the three real stacks (asyncua, node-opcua, open62541) stay the only
interoperability evidence elsewhere in the repository.
"""

import socket
import struct
import threading

POLICY_NONE = "http://opcfoundation.org/UA/SecurityPolicy#None"
DEFAULT_CHANNEL_ID = 1
DEFAULT_TOKEN_ID = 1
BAD_SEQUENCE_NUMBER_INVALID = 0x80880000


def u32(value: int) -> bytes:
    return struct.pack("<I", value & 0xFFFFFFFF)


def i64(value: int) -> bytes:
    return struct.pack("<q", value)


def ua_string(text: str) -> bytes:
    raw = text.encode("utf-8")
    return u32(len(raw)) + raw


def ua_bytes(raw) -> bytes:
    if raw is None:
        return u32(0xFFFFFFFF)
    return u32(len(raw)) + raw


def node_id_numeric(identifier: int, namespace: int = 0) -> bytes:
    if namespace == 0 and identifier <= 0xFF:
        return b"\x00" + bytes([identifier])
    if namespace <= 0xFF and identifier <= 0xFFFF:
        return b"\x01" + bytes([namespace]) + struct.pack("<H", identifier)
    return b"\x02" + struct.pack("<H", namespace) + u32(identifier)


def response_header(handle: int = 1, result: int = 0) -> bytes:
    """ResponseHeader with an empty ServiceDiagnostics, an empty StringTable
    (length 0) and a null AdditionalHeader."""
    return (
        i64(0)
        + u32(handle)
        + u32(result)
        + b"\x00"
        + u32(0)
        + node_id_numeric(0)
        + b"\x00"
    )


def data_value_double(value: float) -> bytes:
    return b"\x01" + b"\x0b" + struct.pack("<d", value)


def read_response_body(value: float = 23.5, handle: int = 1) -> bytes:
    return (
        node_id_numeric(634)
        + response_header(handle)
        + u32(1)
        + data_value_double(value)
        + u32(0)
    )


def data_change_notification_body(client_handle: int = 1, value: float = 42.5) -> bytes:
    return u32(1) + u32(client_handle) + data_value_double(value) + u32(0)


def extension_object(type_id: int, body: bytes) -> bytes:
    return node_id_numeric(type_id) + b"\x01" + u32(len(body)) + body


def publish_response_body(
    subscription_id: int,
    sequence: int,
    results=(),
    with_notification: bool = True,
    client_handle: int = 1,
    value: float = 42.5,
    handle: int = 1,
) -> bytes:
    """PublishResponse (TypeId 829) with one DataChangeNotification whose
    NotificationMessage.SequenceNumber is the value under test."""
    body = node_id_numeric(829) + response_header(handle)
    body += u32(subscription_id)
    body += u32(0)                       # availableSequenceNumbers
    body += b"\x00"                      # moreNotifications
    body += u32(sequence) + i64(0)       # NotificationMessage: sequence, publishTime
    if with_notification:
        change = data_change_notification_body(client_handle, value)
        body += u32(1) + extension_object(811, change)
    else:
        body += u32(0)
    body += u32(len(results))
    for code in results:
        body += u32(code)
    body += u32(0)                       # diagnosticInfos
    return body


def frame(message_type: bytes, chunk_type: bytes, payload: bytes) -> bytes:
    return message_type + chunk_type + u32(len(payload) + 8) + payload


def ack_frame() -> bytes:
    return b"ACKF" + u32(28) + u32(0) + u32(65536) + u32(65536) + u32(0) + u32(0)


def symmetric_chunk(
    chunk_type: bytes,
    channel_id: int,
    token_id: int,
    sequence: int,
    request_id: int,
    body: bytes,
) -> bytes:
    payload = (
        u32(channel_id)
        + u32(token_id)
        + u32(sequence)
        + u32(request_id)
        + body
    )
    return frame(b"MSG", chunk_type, payload)


def opn_response_frame(
    request_id: int,
    channel_id: int = DEFAULT_CHANNEL_ID,
    token_id: int = DEFAULT_TOKEN_ID,
    sequence: int = 1,
    revised_lifetime: int = 600000,
) -> bytes:
    body = (
        node_id_numeric(449)
        + response_header()
        + u32(0)                        # serverProtocolVersion
        + u32(channel_id)
        + u32(token_id)
        + i64(0)                        # createdAt
        + u32(revised_lifetime)
        + ua_bytes(b"")                 # serverNonce
    )
    payload = (
        u32(channel_id)
        + ua_string(POLICY_NONE)
        + ua_bytes(None)                # senderCertificate
        + ua_bytes(None)                # receiverCertificateThumbprint
        + u32(sequence)
        + u32(request_id)
        + body
    )
    return frame(b"OPN", b"F", payload)


def _read_u32(buf: bytes, offset: int):
    return struct.unpack_from("<I", buf, offset)[0], offset + 4


class StubConnection:
    """One accepted connection, with the framing the scenario needs."""

    def __init__(self, sock: socket.socket, log) -> None:
        self.sock = sock
        self.log = log
        self.channel_id = DEFAULT_CHANNEL_ID
        self.token_id = DEFAULT_TOKEN_ID
        self._send_sequence = 1

    def recv_exact(self, count: int) -> bytes:
        chunks = []
        got = 0
        while got < count:
            piece = self.sock.recv(count - got)
            if not piece:
                raise ConnectionError("peer closed")
            chunks.append(piece)
            got += len(piece)
        return b"".join(chunks)

    def read_frame(self) -> bytes:
        header = self.recv_exact(8)
        size = struct.unpack_from("<I", header, 4)[0]
        return header + self.recv_exact(size - 8)

    def send_raw(self, raw: bytes, note: str) -> None:
        self.log("stub: sent " + note)
        self.sock.sendall(raw)

    def send_symmetric(self, chunk_type: str, sequence: int, request_id: int, body: bytes) -> None:
        raw = symmetric_chunk(
            chunk_type.encode("ascii"),
            self.channel_id,
            self.token_id,
            sequence,
            request_id,
            body,
        )
        self.send_raw(
            raw,
            "MSG %s seq=%d request=%d bytes=%d"
            % (chunk_type, sequence, request_id, len(raw)),
        )

    def send_abort(self, sequence: int, request_id: int, status: int, reason: str) -> None:
        body = (
            u32(self.channel_id)
            + u32(self.token_id)
            + u32(sequence)
            + u32(request_id)
            + u32(status)
            + ua_string(reason)
        )
        raw = symmetric_chunk(
            b"A",
            self.channel_id,
            self.token_id,
            sequence,
            request_id,
            body,
        )
        self.send_raw(
            raw,
            "MSG A seq=%d request=%d abort=0x%08x (%s) bytes=%d"
            % (sequence, request_id, status, reason, len(raw)),
        )

    def close(self) -> None:
        try:
            self.sock.close()
        except OSError:
            pass


def _parse_message_payload(payload: bytes):
    """Return (channel_id, token_id, sequence, request_id) of a symmetric MSG."""
    channel_id, offset = _read_u32(payload, 0)
    token_id, offset = _read_u32(payload, offset)
    sequence, offset = _read_u32(payload, offset)
    request_id, offset = _read_u32(payload, offset)
    return channel_id, token_id, sequence, request_id


def _parse_opn_request_id(payload: bytes) -> int:
    """RequestId out of an OPN request: skip channel id, policy URI, two
    nullable ByteStrings and the outbound SequenceNumber."""
    _, offset = _read_u32(payload, 0)
    length, offset = _read_u32(payload, offset)
    offset += length
    for _ in range(2):
        length, offset = _read_u32(payload, offset)
        if length != 0xFFFFFFFF:
            offset += length
    _, offset = _read_u32(payload, offset)  # sequence number
    request_id, _ = _read_u32(payload, offset)
    return request_id


class UaTcpStub:
    """Accepts one connection, completes HEL/ACK and OPN, then runs ``handler``
    for every MSG frame the client sends.

    ``handler(connection, request)`` receives ``request`` as a dict with
    ``sequence``, ``request_id`` and ``body`` (the service body bytes). It sends
    whatever frames the scenario needs through ``connection`` helpers.
    """

    def __init__(self, handler) -> None:
        self.handler = handler
        self.logs = []
        self._server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self._server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self._server.bind(("127.0.0.1", 0))
        self._server.listen(1)
        self._server.settimeout(30.0)
        self.port = self._server.getsockname()[1]
        self._thread = threading.Thread(target=self._run, daemon=True)
        self._error = None

    def log(self, line: str) -> None:
        self.logs.append(line)

    def start(self) -> None:
        self._thread.start()

    def join(self, timeout: float = 10.0) -> None:
        self._thread.join(timeout)

    def _run(self) -> None:
        connection = None
        try:
            sock, _ = self._server.accept()
            sock.settimeout(30.0)
            connection = StubConnection(sock, self.log)
            hello = connection.read_frame()
            self.log(
                "stub: received %s chunk=%s bytes=%d"
                % (
                    hello[:3].decode("ascii", "replace"),
                    hello[3:4].decode("ascii", "replace"),
                    len(hello),
                )
            )
            connection.send_raw(ack_frame(), "ACKF bytes=28")
            opn = connection.read_frame()
            request_id = _parse_opn_request_id(opn[8:])
            self.log(
                "stub: received OPN request=%d bytes=%d" % (request_id, len(opn))
            )
            response = opn_response_frame(request_id)
            connection.send_raw(
                response,
                "OPN F seq=1 request=%d channel=%d token=%d bytes=%d"
                % (request_id, connection.channel_id, connection.token_id, len(response)),
            )
            while True:
                raw = connection.read_frame()
                if raw[:3] != b"MSG":
                    self.log(
                        "stub: ignoring non-MSG frame %s"
                        % raw[:3].decode("ascii", "replace")
                    )
                    continue
                channel_id, token_id, sequence, request_id = _parse_message_payload(
                    raw[8:]
                )
                self.log(
                    "stub: received MSG chunk=%s channel=%d token=%d seq=%d request=%d body=%d"
                    % (
                        raw[3:4].decode("ascii", "replace"),
                        channel_id,
                        token_id,
                        sequence,
                        request_id,
                        len(raw) - 24,
                    )
                )
                request = {
                    "channel_id": channel_id,
                    "token_id": token_id,
                    "sequence": sequence,
                    "request_id": request_id,
                    "body": raw[24:],
                }
                stop = self.handler(connection, request)
                if stop:
                    break
        except ConnectionError:
            self.log("stub: peer closed the connection")
        except Exception as exc:  # keep the reason visible to the harness
            self._error = "%s: %s" % (type(exc).__name__, exc)
            self.log("stub: error " + self._error)
        finally:
            if connection is not None:
                connection.close()
            try:
                self._server.close()
            except OSError:
                pass

    def error(self):
        return self._error
