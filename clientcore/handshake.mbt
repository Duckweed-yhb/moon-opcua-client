///|
/// Observable phase of the connection handshake.
#derive(Eq, Debug)
pub enum HandshakePhase {
  Idle
  HelloSent
  Acknowledged
  OpenSent
  ChannelOpen
  Failed
}

///|
/// Pure state machine that turns protocol input into deterministic output.
/// Socket I/O and clocks are supplied by a future Native host.
pub struct ClientHandshake {
  phase : Array[HandshakePhase]
  endpoint_url : String
  sequence : @securechannel.SequenceState
  outstanding_request_id : Array[Int64?]
  acknowledge : Array[@uatcp.Acknowledge?]
  token : Array[@services.ChannelSecurityToken?]
  last_error : Array[String?]
  hello_receive_buffer : Array[Int64]
  hello_send_buffer : Array[Int64]
}

///|
/// Create an idle handshake for one endpoint URL with the default 65535
/// buffer sizes.
pub fn ClientHandshake::new(endpoint_url : String) -> ClientHandshake {
  ClientHandshake::new_with_buffers(endpoint_url, 65_535L, 65_535L).unwrap()
}

///|
/// Create an idle handshake with explicit UA-TCP buffer sizes. A zero value
/// means "no limit" per Part 6; values are limited to the UInt32 wire range.
/// The receive buffer declared here tells the peer how large its outbound
/// chunks may be.
pub fn ClientHandshake::new_with_buffers(
  endpoint_url : String,
  receive_buffer_size : Int64,
  send_buffer_size : Int64,
) -> Result[ClientHandshake, String] {
  if endpoint_url.length() == 0 {
    return Err("clientcore: endpoint URL cannot be empty")
  }
  if !is_buffer_size(receive_buffer_size) || !is_buffer_size(send_buffer_size) {
    return Err("clientcore: buffer size is outside UInt32")
  }
  Ok({
    phase: [HandshakePhase::Idle],
    endpoint_url,
    sequence: @securechannel.SequenceState::new(),
    outstanding_request_id: [None],
    acknowledge: [None],
    token: [None],
    last_error: [None],
    hello_receive_buffer: [receive_buffer_size],
    hello_send_buffer: [send_buffer_size],
  })
}

///|
fn is_buffer_size(value : Int64) -> Bool {
  value >= 0L && value <= 0xFFFF_FFFFL
}

///|
/// Fallback chunk frame size when the peer returns a zero (unlimited) receive
/// buffer or the ACK has not been consumed yet.
pub const DEFAULT_CHUNK_FRAME_SIZE : Int64 = 65_535L

///|
/// Fixed per-chunk overhead on the wire: 8-byte common header + 8-byte
/// symmetric security header + 8-byte sequence header.
const SYMMETRIC_CHUNK_OVERHEAD : Int64 = 24L

///|
/// Current connection phase.
pub fn ClientHandshake::phase(self : ClientHandshake) -> HandshakePhase {
  self.phase[0]
}

///|
/// Negotiated channel token after a successful OPN response.
pub fn ClientHandshake::channel_token(
  self : ClientHandshake,
) -> @services.ChannelSecurityToken? {
  self.token[0]
}

///|
/// Last terminal protocol error, if any.
pub fn ClientHandshake::error(self : ClientHandshake) -> String? {
  self.last_error[0]
}

///|
/// Emit HEL exactly once for this connection attempt.
pub fn ClientHandshake::start(
  self : ClientHandshake,
) -> Result[Array[Int32], String] {
  if self.phase[0] != HandshakePhase::Idle {
    return Err("clientcore: HEL can only be sent from Idle")
  }
  self.phase[0] = HandshakePhase::HelloSent
  Ok(
    @uatcp.encode_hello({
      protocol_version: 0L,
      receive_buffer_size: self.hello_receive_buffer[0],
      send_buffer_size: self.hello_send_buffer[0],
      max_message_size: 16_777_216L,
      max_chunk_count: 256L,
      endpoint_url: self.endpoint_url,
    }),
  )
}

///|
/// Consume ACK or ERR after HEL.
pub fn ClientHandshake::accept_transport_response(
  self : ClientHandshake,
  frame : Array[Int32],
) -> Result[Unit, String] {
  if self.phase[0] != HandshakePhase::HelloSent {
    return Err("clientcore: transport response is only valid after HEL")
  }
  let header = match @uatcp.decode_header(frame) {
    Err(e) => return self.fail(e)
    Ok(value) => value
  }
  if header.message_type == "ERR" {
    let server_error = match @uatcp.decode_error(frame) {
      Err(e) => return self.fail(e)
      Ok(value) => value
    }
    return self.fail(
      "server rejected UA-TCP handshake: " +
      server_error.error.to_string() +
      " " +
      server_error.reason,
    )
  }
  let ack = match @uatcp.decode_acknowledge(frame) {
    Err(e) => return self.fail(e)
    Ok(value) => value
  }
  self.acknowledge[0] = Some(ack)
  self.phase[0] = HandshakePhase::Acknowledged
  Ok(())
}

///|
/// Wrap OpenSecureChannelRequest in a SecurityPolicy None OPN chunk.
pub fn ClientHandshake::open_channel(
  self : ClientHandshake,
  request : @services.OpenSecureChannelRequest,
) -> Result[Array[Int32], String] {
  if self.phase[0] != HandshakePhase::Acknowledged {
    return Err("clientcore: OPN can only be sent after ACK")
  }
  let sequence_number = self.sequence.allocate_sequence()
  let request_id = self.sequence.allocate_request_id()
  self.outstanding_request_id[0] = Some(request_id)
  self.phase[0] = HandshakePhase::OpenSent
  Ok(
    @securechannel.encode_open_chunk({
      secure_channel_id: 0L,
      security_header: {
        security_policy_uri: @securechannel.security_policy_none_uri(),
        sender_certificate: None,
        receiver_certificate_thumbprint: None,
      },
      sequence_header: { sequence_number, request_id, },
      body: @services.encode_open_secure_channel_request(request),
    }),
  )
}

///|
/// Consume an OPN response, validate its correlation and store its token.
pub fn ClientHandshake::accept_open_response(
  self : ClientHandshake,
  frame : Array[Int32],
) -> Result[@services.OpenSecureChannelResponse, String] {
  if self.phase[0] != HandshakePhase::OpenSent {
    return Err("clientcore: OPN response is only valid after an OPN request")
  }
  let chunk = match @securechannel.decode_open_chunk(frame) {
    Err(e) => return self.fail_value(e)
    Ok(value) => value
  }
  match self.sequence.accept_inbound(chunk.sequence_header.sequence_number) {
    Err(e) => return self.fail_value(e)
    Ok(_) => ()
  }
  match self.outstanding_request_id[0] {
    None => return self.fail_value("clientcore: no outstanding OPN request")
    Some(expected) =>
      if chunk.sequence_header.request_id != expected {
        return self.fail_value(
          "clientcore: OPN response RequestId does not match the request",
        )
      }
  }
  let (response, end) = match
    @services.decode_open_secure_channel_response(chunk.body, 0) {
    Err(e) => return self.fail_value(e)
    Ok(value) => value
  }
  if end != chunk.body.length() {
    return self.fail_value("clientcore: trailing bytes in OPN response body")
  }
  if response.response_header.service_result != 0L {
    return self.fail_value(
      "clientcore: OpenSecureChannel service returned bad StatusCode " +
      response.response_header.service_result.to_string(),
    )
  }
  self.token[0] = Some(response.security_token)
  self.outstanding_request_id[0] = None
  self.phase[0] = HandshakePhase::ChannelOpen
  Ok(response)
}

///|
/// Wrap one service body in a correlated SecurityPolicy None MSG chunk.
/// This client currently permits one outstanding request at a time.
pub fn ClientHandshake::send_service(
  self : ClientHandshake,
  body : Array[Int32],
) -> Result[Array[Int32], String] {
  if self.phase[0] != HandshakePhase::ChannelOpen {
    return Err("clientcore: service request requires an open SecureChannel")
  }
  if self.outstanding_request_id[0] is Some(_) {
    return Err("clientcore: one service request is already outstanding")
  }
  let token = match self.token[0] {
    None => return Err("clientcore: SecureChannel token is missing")
    Some(value) => value
  }
  let sequence_number = self.sequence.allocate_sequence()
  let request_id = self.sequence.allocate_request_id()
  self.outstanding_request_id[0] = Some(request_id)
  Ok(
    @securechannel.encode_symmetric_chunk({
      message_type: "MSG",
      security_header: {
        secure_channel_id: token.channel_id,
        token_id: token.token_id,
      },
      sequence_header: { sequence_number, request_id, },
      body,
    }),
  )
}

///|
/// Wrap one service body into one or more correlated SecurityPolicy None MSG
/// chunks. The body is split so each chunk carries at most `max_payload`
/// service bytes; a body that fits stays a single `F` chunk. Every chunk shares
/// the RequestId; SequenceNumbers are consecutive across the split. The
/// caller writes every returned frame in order before reading the response.
pub fn ClientHandshake::send_service_frames(
  self : ClientHandshake,
  body : Array[Int32],
  max_payload : Int32,
) -> Result[Array[Array[Int32]], String] {
  if self.phase[0] != HandshakePhase::ChannelOpen {
    return Err("clientcore: service request requires an open SecureChannel")
  }
  if self.outstanding_request_id[0] is Some(_) {
    return Err("clientcore: one service request is already outstanding")
  }
  let token = match self.token[0] {
    None => return Err("clientcore: SecureChannel token is missing")
    Some(value) => value
  }
  let request_id = self.sequence.allocate_request_id()
  self.outstanding_request_id[0] = Some(request_id)
  @securechannel.encode_symmetric_chunks(
    self.sequence,
    "MSG",
    { secure_channel_id: token.channel_id, token_id: token.token_id, },
    request_id,
    body,
    max_payload,
  )
}

///|
/// Derive the per-chunk service-byte ceiling from the negotiated UA-TCP
/// buffers. The outbound chunk size is bounded by the peer's receive capacity
/// (the ACK `send_buffer_size` field) and by the client's own declared send
/// buffer; a zero value means unlimited and is ignored. When neither side
/// advertises a positive limit, the fallback is `DEFAULT_CHUNK_FRAME_SIZE`
/// frame bytes. The 24-byte symmetric chunk overhead is subtracted to leave
/// the service-body ceiling.
pub fn ClientHandshake::negotiated_payload_limit(
  self : ClientHandshake,
) -> Result[Int32, String] {
  let ack = match self.acknowledge[0] {
    None =>
      return Err(
        "clientcore: ACK is missing; negotiated chunk size is unavailable",
      )
    Some(value) => value
  }
  let mut frame = DEFAULT_CHUNK_FRAME_SIZE
  if ack.send_buffer_size > 0L {
    frame = smaller_int64(frame, ack.send_buffer_size)
  }
  if self.hello_send_buffer[0] > 0L {
    frame = smaller_int64(frame, self.hello_send_buffer[0])
  }
  let payload = frame - SYMMETRIC_CHUNK_OVERHEAD
  if payload < 1L {
    return Err(
      "clientcore: negotiated receive buffer is too small for one symmetric chunk",
    )
  }
  Ok(payload.to_int())
}

///|
/// Split one service body using the negotiated per-chunk ceiling instead of an
/// explicit payload limit. This is the default outbound path;
/// `send_service_frames` remains the explicit override entry for tests and
/// harnesses that force a fixed chunk size.
pub fn ClientHandshake::send_service_frames_negotiated(
  self : ClientHandshake,
  body : Array[Int32],
) -> Result[Array[Array[Int32]], String] {
  let limit = match self.negotiated_payload_limit() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  self.send_service_frames(body, limit)
}

///|
fn smaller_int64(a : Int64, b : Int64) -> Int64 {
  if a < b {
    a
  } else {
    b
  }
}

///|
/// Validate one single-frame MSG response and return its service body.
pub fn ClientHandshake::accept_service_response(
  self : ClientHandshake,
  frame : Array[Int32],
) -> Result[Array[Int32], String] {
  let chunk = match @securechannel.decode_symmetric_chunk(frame) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match self.sequence.accept_inbound(chunk.sequence_header.sequence_number) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  self.correlate(chunk)
}

///|
/// Validate an inbound MSG response that arrived as one or more `C`/`F`
/// chunks, reassemble it, and return the service body. The caller supplies
/// every chunk of the message in arrival order; each chunk's SequenceNumber
/// is tracked in arrival order before the body is correlated.
pub fn ClientHandshake::accept_service_frames(
  self : ClientHandshake,
  frames : Array[Array[Int32]],
) -> Result[Array[Int32], String] {
  let chunk = match @securechannel.reassemble_symmetric(frames) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  for frame in frames {
    let sequence = match @uatcp.read_u32_le(frame, 16) {
      Err(e) => return Err(e)
      Ok((value, _)) => value
    }
    match self.sequence.accept_inbound(sequence) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  self.correlate(chunk)
}

///|
/// Correlate one reassembled symmetric response against the outstanding
/// request and channel token, then return its service body. Sequence tracking
/// is done by the caller.
fn ClientHandshake::correlate(
  self : ClientHandshake,
  chunk : @securechannel.SymmetricChunk,
) -> Result[Array[Int32], String] {
  if self.phase[0] != HandshakePhase::ChannelOpen {
    return Err("clientcore: service response requires an open SecureChannel")
  }
  let expected_request_id = match self.outstanding_request_id[0] {
    None => return Err("clientcore: no outstanding service request")
    Some(value) => value
  }
  let token = match self.token[0] {
    None => return Err("clientcore: SecureChannel token is missing")
    Some(value) => value
  }
  if chunk.security_header.secure_channel_id != token.channel_id ||
    chunk.security_header.token_id != token.token_id {
    return Err("clientcore: service response uses an unexpected channel token")
  }
  if chunk.sequence_header.request_id != expected_request_id {
    return Err(
      "clientcore: service response RequestId does not match the request",
    )
  }
  self.outstanding_request_id[0] = None
  Ok(chunk.body)
}

///|
/// Reset all connection-local state before reconnecting.
pub fn ClientHandshake::reset(self : ClientHandshake) -> Unit {
  self.phase[0] = HandshakePhase::Idle
  self.sequence.reset()
  self.outstanding_request_id[0] = None
  self.acknowledge[0] = None
  self.token[0] = None
  self.last_error[0] = None
}

///|
fn ClientHandshake::fail(
  self : ClientHandshake,
  reason : String,
) -> Result[Unit, String] {
  self.phase[0] = HandshakePhase::Failed
  self.last_error[0] = Some(reason)
  Err(reason)
}

///|
fn[T] ClientHandshake::fail_value(
  self : ClientHandshake,
  reason : String,
) -> Result[T, String] {
  self.phase[0] = HandshakePhase::Failed
  self.last_error[0] = Some(reason)
  Err(reason)
}

///|
test "pure handshake reaches ChannelOpen with correlated token" {
  let client = ClientHandshake::new("opc.tcp://localhost:4840")
  let hello = client.start().unwrap()
  assert_eq(@uatcp.decode_header(hello).unwrap().message_type, "HEL")
  assert_eq(client.phase(), HandshakePhase::HelloSent)
  let ack = @uatcp.encode_acknowledge({
    protocol_version: 0L,
    receive_buffer_size: 65_535L,
    send_buffer_size: 65_535L,
    max_message_size: 16_777_216L,
    max_chunk_count: 256L,
  })
  client.accept_transport_response(ack).unwrap()
  assert_eq(client.phase(), HandshakePhase::Acknowledged)
  let request_header = @services.RequestHeader::anonymous(0L, 1L, 10_000L).unwrap()
  let request = @services.OpenSecureChannelRequest::issue_none(
    request_header, 600_000L,
  ).unwrap()
  let open_frame = client.open_channel(request).unwrap()
  let decoded_request = @securechannel.decode_open_chunk(open_frame).unwrap()
  assert_eq(decoded_request.sequence_header.request_id, 1L)
  let response : @services.OpenSecureChannelResponse = {
    response_header: { timestamp: 0L, request_handle: 1L, service_result: 0L, },
    server_protocol_version: 0L,
    security_token: {
      channel_id: 42L,
      token_id: 7L,
      created_at: 100L,
      revised_lifetime: 600_000L,
    },
    server_nonce: [],
  }
  let response_frame = @securechannel.encode_open_chunk({
    secure_channel_id: 42L,
    security_header: {
      security_policy_uri: @securechannel.security_policy_none_uri(),
      sender_certificate: None,
      receiver_certificate_thumbprint: None,
    },
    sequence_header: { sequence_number: 50L, request_id: 1L, },
    body: @services.encode_open_secure_channel_response(response),
  })
  assert_eq(client.accept_open_response(response_frame), Ok(response))
  assert_eq(client.phase(), HandshakePhase::ChannelOpen)
  assert_eq(client.channel_token(), Some(response.security_token))
}

///|
test "server ERR moves handshake to Failed and reset clears it" {
  let client = ClientHandshake::new("opc.tcp://localhost:4840")
  ignore(client.start())
  let error = @uatcp.encode_error({
    error: 0x8080_0000L,
    reason: "bad endpoint",
  })
  assert_eq(
    client.accept_transport_response(error),
    Err("server rejected UA-TCP handshake: 2155872256 bad endpoint"),
  )
  assert_eq(client.phase(), HandshakePhase::Failed)
  assert_eq(
    client.error(),
    Some("server rejected UA-TCP handshake: 2155872256 bad endpoint"),
  )
  client.reset()
  assert_eq(client.phase(), HandshakePhase::Idle)
  assert_eq(client.error(), None)
}

///|
test "mismatched OPN RequestId is rejected" {
  let client = ClientHandshake::new("opc.tcp://localhost:4840")
  ignore(client.start())
  client
  .accept_transport_response(
    @uatcp.encode_acknowledge({
      protocol_version: 0L,
      receive_buffer_size: 8192L,
      send_buffer_size: 8192L,
      max_message_size: 0L,
      max_chunk_count: 0L,
    }),
  )
  .unwrap()
  let request_header = @services.RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  ignore(
    client.open_channel(
      @services.OpenSecureChannelRequest::issue_none(request_header, 60_000L).unwrap(),
    ),
  )
  let response : @services.OpenSecureChannelResponse = {
    response_header: { timestamp: 0L, request_handle: 1L, service_result: 0L, },
    server_protocol_version: 0L,
    security_token: {
      channel_id: 1L,
      token_id: 1L,
      created_at: 0L,
      revised_lifetime: 60_000L,
    },
    server_nonce: [],
  }
  let frame = @securechannel.encode_open_chunk({
    secure_channel_id: 1L,
    security_header: {
      security_policy_uri: @securechannel.security_policy_none_uri(),
      sender_certificate: None,
      receiver_certificate_thumbprint: None,
    },
    sequence_header: { sequence_number: 1L, request_id: 99L, },
    body: @services.encode_open_secure_channel_response(response),
  })
  assert_eq(
    client.accept_open_response(frame),
    Err("clientcore: OPN response RequestId does not match the request"),
  )
  assert_eq(client.phase(), HandshakePhase::Failed)
}

///|
test "open channel correlates one MSG service exchange" {
  let client = ClientHandshake::new("opc.tcp://localhost:4840")
  ignore(client.start())
  client
  .accept_transport_response(
    @uatcp.encode_acknowledge({
      protocol_version: 0L,
      receive_buffer_size: 8192L,
      send_buffer_size: 8192L,
      max_message_size: 0L,
      max_chunk_count: 0L,
    }),
  )
  .unwrap()
  let header = @services.RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  let open = client
    .open_channel(
      @services.OpenSecureChannelRequest::issue_none(header, 60_000L).unwrap(),
    )
    .unwrap()
  let open_request = @securechannel.decode_open_chunk(open).unwrap()
  let open_response : @services.OpenSecureChannelResponse = {
    response_header: { timestamp: 0L, request_handle: 1L, service_result: 0L, },
    server_protocol_version: 0L,
    security_token: {
      channel_id: 9L,
      token_id: 3L,
      created_at: 0L,
      revised_lifetime: 60_000L,
    },
    server_nonce: [],
  }
  ignore(
    client
    .accept_open_response(
      @securechannel.encode_open_chunk({
        secure_channel_id: 9L,
        security_header: {
          security_policy_uri: @securechannel.security_policy_none_uri(),
          sender_certificate: None,
          receiver_certificate_thumbprint: None,
        },
        sequence_header: {
          sequence_number: 10L,
          request_id: open_request.sequence_header.request_id,
        },
        body: @services.encode_open_secure_channel_response(open_response),
      }),
    )
    .unwrap(),
  )
  let request = client.send_service([1, 2, 3]).unwrap()
  let decoded = @securechannel.decode_symmetric_chunk(request).unwrap()
  let response = @securechannel.encode_symmetric_chunk({
    message_type: "MSG",
    security_header: decoded.security_header,
    sequence_header: {
      sequence_number: 11L,
      request_id: decoded.sequence_header.request_id,
    },
    body: [4, 5, 6],
  })
  assert_eq(client.accept_service_response(response), Ok([4, 5, 6]))
}

///|
test "send_service_frames splits a large body with one correlated request id" {
  let client = ClientHandshake::new("opc.tcp://localhost:4840")
  ignore(client.start())
  client
  .accept_transport_response(
    @uatcp.encode_acknowledge({
      protocol_version: 0L,
      receive_buffer_size: 8192L,
      send_buffer_size: 8192L,
      max_message_size: 0L,
      max_chunk_count: 0L,
    }),
  )
  .unwrap()
  let header = @services.RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  let open = client
    .open_channel(
      @services.OpenSecureChannelRequest::issue_none(header, 60_000L).unwrap(),
    )
    .unwrap()
  let open_request = @securechannel.decode_open_chunk(open).unwrap()
  let open_response : @services.OpenSecureChannelResponse = {
    response_header: { timestamp: 0L, request_handle: 1L, service_result: 0L, },
    server_protocol_version: 0L,
    security_token: {
      channel_id: 9L,
      token_id: 3L,
      created_at: 0L,
      revised_lifetime: 60_000L,
    },
    server_nonce: [],
  }
  ignore(
    client
    .accept_open_response(
      @securechannel.encode_open_chunk({
        secure_channel_id: 9L,
        security_header: {
          security_policy_uri: @securechannel.security_policy_none_uri(),
          sender_certificate: None,
          receiver_certificate_thumbprint: None,
        },
        sequence_header: {
          sequence_number: 10L,
          request_id: open_request.sequence_header.request_id,
        },
        body: @services.encode_open_secure_channel_response(open_response),
      }),
    )
    .unwrap(),
  )
  let body : Array[Int32] = []
  for i in 0..<40 {
    body.push(i % 256)
  }
  let frames = client.send_service_frames(body, 8).unwrap()
  assert_true(frames.length() > 1)
  let first = frames[0]
  let (channel, p1) = @uatcp.read_u32_le(first, 8).unwrap()
  let (token, p2) = @uatcp.read_u32_le(first, p1).unwrap()
  let (first_sequence, p3) = @uatcp.read_u32_le(first, p2).unwrap()
  let (request_id, _) = @uatcp.read_u32_le(first, p3).unwrap()
  let mut expected_sequence = first_sequence
  for frame in frames {
    let (_, q1) = @uatcp.read_u32_le(frame, 8).unwrap()
    let (_, q2) = @uatcp.read_u32_le(frame, q1).unwrap()
    let (sequence, q3) = @uatcp.read_u32_le(frame, q2).unwrap()
    let (rid, _) = @uatcp.read_u32_le(frame, q3).unwrap()
    assert_eq(sequence, expected_sequence)
    assert_eq(rid, request_id)
    expected_sequence = expected_sequence + 1L
  }
  let response = @securechannel.encode_symmetric_chunk({
    message_type: "MSG",
    security_header: { secure_channel_id: channel, token_id: token, },
    sequence_header: { sequence_number: 11L, request_id, },
    body: [4, 5, 6],
  })
  assert_eq(client.accept_service_response(response), Ok([4, 5, 6]))
}

///|
/// Drive a test client to ChannelOpen with the given ACK buffer sizes.
fn open_test_channel(
  client : ClientHandshake,
  ack_recv : Int64,
  ack_send : Int64,
) -> Result[Unit, String] {
  ignore(client.start())
  match
    client.accept_transport_response(
      @uatcp.encode_acknowledge({
        protocol_version: 0L,
        receive_buffer_size: ack_recv,
        send_buffer_size: ack_send,
        max_message_size: 0L,
        max_chunk_count: 0L,
      }),
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let header = @services.RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  let open = client
    .open_channel(
      @services.OpenSecureChannelRequest::issue_none(header, 60_000L).unwrap(),
    )
    .unwrap()
  let open_request = @securechannel.decode_open_chunk(open).unwrap()
  let response : @services.OpenSecureChannelResponse = {
    response_header: { timestamp: 0L, request_handle: 1L, service_result: 0L, },
    server_protocol_version: 0L,
    security_token: {
      channel_id: 9L,
      token_id: 3L,
      created_at: 0L,
      revised_lifetime: 60_000L,
    },
    server_nonce: [],
  }
  ignore(
    client
    .accept_open_response(
      @securechannel.encode_open_chunk({
        secure_channel_id: 9L,
        security_header: {
          security_policy_uri: @securechannel.security_policy_none_uri(),
          sender_certificate: None,
          receiver_certificate_thumbprint: None,
        },
        sequence_header: {
          sequence_number: 10L,
          request_id: open_request.sequence_header.request_id,
        },
        body: @services.encode_open_secure_channel_response(response),
      }),
    )
    .unwrap(),
  )
  Ok(())
}

///|
test "negotiated outbound limit follows the peer receive buffer" {
  let client = ClientHandshake::new("opc.tcp://localhost:4840")
  open_test_channel(client, 300L, 300L).unwrap()
  // 300 frame bytes minus the 24-byte symmetric overhead.
  assert_eq(client.negotiated_payload_limit(), Ok(276))
  let body : Array[Int32] = []
  for i in 0..<600 {
    body.push(i % 256)
  }
  let frames = client.send_service_frames_negotiated(body).unwrap()
  assert_eq(frames.length(), 3)
  for frame in frames {
    assert_true(frame.length() <= 300)
    assert_true(frame.length() - 24 <= 276)
  }
}

///|
test "zero peer receive buffer falls back to the default chunk size" {
  let client = ClientHandshake::new("opc.tcp://localhost:4840")
  open_test_channel(client, 0L, 0L).unwrap()
  // 65535 frame bytes minus the 24-byte symmetric overhead.
  assert_eq(client.negotiated_payload_limit(), Ok(65_511))
}

///|
test "negotiated limit errors before the ACK is consumed" {
  let client = ClientHandshake::new("opc.tcp://localhost:4840")
  assert_eq(
    client.negotiated_payload_limit(),
    Err("clientcore: ACK is missing; negotiated chunk size is unavailable"),
  )
}

///|
test "accept_service_frames reassembles a multi-chunk correlated response" {
  let client = ClientHandshake::new("opc.tcp://localhost:4840")
  ignore(client.start())
  client
  .accept_transport_response(
    @uatcp.encode_acknowledge({
      protocol_version: 0L,
      receive_buffer_size: 8192L,
      send_buffer_size: 8192L,
      max_message_size: 0L,
      max_chunk_count: 0L,
    }),
  )
  .unwrap()
  let header = @services.RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  let open = client
    .open_channel(
      @services.OpenSecureChannelRequest::issue_none(header, 60_000L).unwrap(),
    )
    .unwrap()
  let open_request = @securechannel.decode_open_chunk(open).unwrap()
  let open_response : @services.OpenSecureChannelResponse = {
    response_header: { timestamp: 0L, request_handle: 1L, service_result: 0L, },
    server_protocol_version: 0L,
    security_token: {
      channel_id: 9L,
      token_id: 3L,
      created_at: 0L,
      revised_lifetime: 60_000L,
    },
    server_nonce: [],
  }
  ignore(
    client
    .accept_open_response(
      @securechannel.encode_open_chunk({
        secure_channel_id: 9L,
        security_header: {
          security_policy_uri: @securechannel.security_policy_none_uri(),
          sender_certificate: None,
          receiver_certificate_thumbprint: None,
        },
        sequence_header: {
          sequence_number: 10L,
          request_id: open_request.sequence_header.request_id,
        },
        body: @services.encode_open_secure_channel_response(open_response),
      }),
    )
    .unwrap(),
  )
  let request_body : Array[Int32] = []
  for i in 0..<40 {
    request_body.push(i % 256)
  }
  let request_frames = client.send_service_frames(request_body, 8).unwrap()
  let (request_id, _) = @uatcp.read_u32_le(request_frames[0], 20).unwrap()
  let token = client.channel_token().unwrap()
  let response_state = @securechannel.SequenceState::new()
  response_state.set_outbound_sequence(11L).unwrap()
  let response_body : Array[Int32] = [4, 5, 6, 7, 8, 9, 10]
  let response_frames = @securechannel.encode_symmetric_chunks(
    response_state,
    "MSG",
    { secure_channel_id: token.channel_id, token_id: token.token_id, },
    request_id,
    response_body,
    3,
  ).unwrap()
  assert_true(response_frames.length() > 1)
  assert_eq(client.accept_service_frames(response_frames), Ok(response_body))
}
