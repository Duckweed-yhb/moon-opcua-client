///|
test "OpenSecureChannelResponse and token roundtrip" {
  let response : OpenSecureChannelResponse = {
    response_header: {
      timestamp: 133_801_632_000_000_000L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
    server_protocol_version: 0L,
    security_token: {
      channel_id: 42L,
      token_id: 7L,
      created_at: 133_801_632_000_000_000L,
      revised_lifetime: 600_000L,
    },
    server_nonce: [],
  }
  let encoded = encode_open_secure_channel_response(response)
  assert_eq(
    decode_open_secure_channel_response(encoded, 0),
    Ok((response, encoded.length())),
  )
}

///|
test "OpenSecureChannelResponse preserves a server nonce" {
  let response : OpenSecureChannelResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 9L,
      service_result: 0L,
      string_table: [],
    },
    server_protocol_version: 0L,
    security_token: {
      channel_id: 1L,
      token_id: 2L,
      created_at: 3L,
      revised_lifetime: 120_000L,
    },
    server_nonce: [0x10, 0x20, 0x30, 0x40],
  }
  let encoded = encode_open_secure_channel_response(response)
  assert_eq(
    decode_open_secure_channel_response(encoded, 0),
    Ok((response, encoded.length())),
  )
}
