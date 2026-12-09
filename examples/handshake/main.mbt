///|
/// Run the complete pure-computation handshake with a scripted server peer.
fn main {
  println("=== moon-opcua-client · UA-TCP / SecureChannel handshake ===")
  let client = @clientcore.ClientHandshake::new("opc.tcp://localhost:4840")

  let hello = client.start().unwrap()
  println("[1] client -> HEL, " + hello.length().to_string() + " bytes")

  let acknowledge = @uatcp.encode_acknowledge({
    protocol_version: 0L,
    receive_buffer_size: 65_535L,
    send_buffer_size: 65_535L,
    max_message_size: 16_777_216L,
    max_chunk_count: 256L,
  })
  client.accept_transport_response(acknowledge).unwrap()
  println("[2] server -> ACK, negotiated transport limits")

  let request_header = @services.RequestHeader::anonymous(0L, 1L, 10_000L).unwrap()
  let request = @services.OpenSecureChannelRequest::issue_none(
    request_header, 600_000L,
  ).unwrap()
  let open_request = client.open_channel(request).unwrap()
  let request_chunk = @securechannel.decode_open_chunk(open_request).unwrap()
  println(
    "[3] client -> OPN, sequence=" +
    request_chunk.sequence_header.sequence_number.to_string() +
    ", request_id=" +
    request_chunk.sequence_header.request_id.to_string(),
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
      channel_id: 42L,
      token_id: 7L,
      created_at: 0L,
      revised_lifetime: 600_000L,
    },
    server_nonce: [],
  }
  let open_response = @securechannel.encode_open_chunk({
    secure_channel_id: 42L,
    security_header: {
      security_policy_uri: @securechannel.security_policy_none_uri(),
      sender_certificate: None,
      receiver_certificate_thumbprint: None,
    },
    sequence_header: {
      sequence_number: 100L,
      request_id: request_chunk.sequence_header.request_id,
    },
    body: @services.encode_open_secure_channel_response(response),
  })
  let accepted = client.accept_open_response(open_response).unwrap()
  println(
    "[4] server -> OPN, channel_id=" +
    accepted.security_token.channel_id.to_string() +
    ", token_id=" +
    accepted.security_token.token_id.to_string(),
  )
  println("[5] state = ChannelOpen")
}
