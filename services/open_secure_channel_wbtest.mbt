///|
test "SecurityPolicy None issue request roundtrips with TypeId 446" {
  let header = RequestHeader::anonymous(0L, 1L, 10_000L).unwrap()
  let request = OpenSecureChannelRequest::issue_none(header, 600_000L).unwrap()
  let encoded = encode_open_secure_channel_request(request)
  // FourByte NodeId: encoding 1, namespace 0, identifier 446 (0x01BE).
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[1], 0x00)
  assert_eq(encoded[2], 0xBE)
  assert_eq(encoded[3], 0x01)
  assert_eq(
    decode_open_secure_channel_request(encoded, 0),
    Ok((request, encoded.length())),
  )
}

///|
test "renew request preserves nonce and signed mode" {
  let request : OpenSecureChannelRequest = {
    request_header: RequestHeader::anonymous(123L, 9L, 5000L).unwrap(),
    client_protocol_version: 0L,
    request_type: SecurityTokenRequestType::Renew,
    security_mode: MessageSecurityMode::Sign,
    client_nonce: [1, 2, 3, 4],
    requested_lifetime: 120_000L,
  }
  let encoded = encode_open_secure_channel_request(request)
  assert_eq(
    decode_open_secure_channel_request(encoded, 0),
    Ok((request, encoded.length())),
  )
}

///|
test "OpenSecureChannel decoder rejects wrong service TypeId" {
  let wrong = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 449L).unwrap(),
  )
  assert_eq(
    decode_open_secure_channel_request(wrong, 0),
    Err(
      "services: expected OpenSecureChannelRequest binary TypeId 446, got ns=0;i=449",
    ),
  )
}
