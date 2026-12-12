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
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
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
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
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
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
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
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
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
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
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
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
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

///|
test "channel renewal replaces the token and keeps the channel open" {
  let client = ClientHandshake::new("opc.tcp://127.0.0.1:4840")
  match open_test_channel(client, 65_535L, 65_535L) {
    Ok(_) => ()
    Err(error) => fail("open_test_channel failed: " + error)
  }
  assert_eq(client.phase(), HandshakePhase::ChannelOpen)
  let before = match client.channel_token() {
    Some(value) => value
    None => fail("no channel token after open")
  }
  let header = @services.RequestHeader::anonymous(0L, 7L, 1000L).unwrap()
  let renew = match
    client.renew_channel(
      @services.OpenSecureChannelRequest::renew_none(header, 60_000L).unwrap(),
    ) {
    Ok(value) => value
    Err(error) => fail("renew_channel failed: " + error)
  }
  let chunk = match @securechannel.decode_open_chunk(renew) {
    Ok(value) => value
    Err(error) => fail("decode_open_chunk failed: " + error)
  }
  // A renewal rides on the existing channel, not a fresh one.
  assert_eq(chunk.secure_channel_id, before.channel_id)
  assert_eq(
    client.renew_channel(
      @services.OpenSecureChannelRequest::renew_none(header, 60_000L).unwrap(),
    ),
    Err("clientcore: a channel renewal is already outstanding"),
  )
  let renewed : @services.OpenSecureChannelResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 7L,
      service_result: 0L,
      string_table: [],
    },
    server_protocol_version: 0L,
    security_token: {
      channel_id: before.channel_id,
      token_id: before.token_id + 1L,
      created_at: 0L,
      revised_lifetime: 60_000L,
    },
    server_nonce: [],
  }
  let response = match
    client.accept_renew_response(
      @securechannel.encode_open_chunk({
        secure_channel_id: before.channel_id,
        security_header: {
          security_policy_uri: @securechannel.security_policy_none_uri(),
          sender_certificate: None,
          receiver_certificate_thumbprint: None,
        },
        sequence_header: {
          sequence_number: 11L,
          request_id: chunk.sequence_header.request_id,
        },
        body: @services.encode_open_secure_channel_response(renewed),
      }),
    ) {
    Ok(value) => value
    Err(error) => fail("accept_renew_response failed: " + error)
  }
  let after = match client.channel_token() {
    Some(value) => value
    None => fail("no channel token after renewal")
  }
  assert_eq(response.security_token.token_id, before.token_id + 1L)
  assert_eq(after.token_id, before.token_id + 1L)
  assert_eq(after.channel_id, before.channel_id)
  assert_eq(client.phase(), HandshakePhase::ChannelOpen)
  // The renewed channel serves the next service request again.
  match client.send_service([]) {
    Ok(_) => ()
    Err(error) => fail("renewed channel refused a service request: " + error)
  }
}
