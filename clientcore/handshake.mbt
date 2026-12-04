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
}

///|
/// Create an idle handshake for one endpoint URL.
pub fn ClientHandshake::new(endpoint_url : String) -> ClientHandshake {
  {
    phase: [HandshakePhase::Idle],
    endpoint_url,
    sequence: @securechannel.SequenceState::new(),
    outstanding_request_id: [None],
    acknowledge: [None],
    token: [None],
    last_error: [None],
  }
}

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
      receive_buffer_size: 65_535L,
      send_buffer_size: 65_535L,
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
