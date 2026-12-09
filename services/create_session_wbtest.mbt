///|
test "anonymous CreateSession request uses binary TypeId 461" {
  let header = RequestHeader::anonymous(0L, 2L, 10_000L).unwrap()
  let request = CreateSessionRequest::anonymous_none(
    header, "urn:moonbit:moon-opcua-client", "https://github.com/Duckweed-yhb/moon-opcua-client",
    "moon-opcua-client", "opc.tcp://localhost:4840", "moonbit-session", 60_000.0,
    16_777_216L,
  ).unwrap()
  let encoded = encode_create_session_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[1], 0x00)
  assert_eq(encoded[2], 0xCD)
  assert_eq(encoded[3], 0x01)
  assert_true(encoded.length() > 100)
}

///|
test "CreateSession constructor validates negotiated limits" {
  let header = RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  assert_eq(
    CreateSessionRequest::anonymous_none(
      header, "urn:test", "urn:product", "test", "opc.tcp://localhost:4840", "session",
      0.0, 1024L,
    ),
    Err("services: requested session timeout must be positive"),
  )
}

///|
test "CreateSession response exposes the negotiated Session identity" {
  let response_header : ResponseHeader = {
    timestamp: 0L,
    request_handle: 2L,
    service_result: 0L,
    string_table: [],
  }
  let session_id = @uabinary.numeric_node_id(1, 100L).unwrap()
  let authentication_token = @uabinary.numeric_node_id(1, 101L).unwrap()
  let encoded = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 464L).unwrap(),
  )
  encoded.append(encode_response_header(response_header))
  encoded.append(@uabinary.encode_node_id(session_id))
  encoded.append(@uabinary.encode_node_id(authentication_token))
  push_session_double(encoded, 60_000.0)
  push_session_bytes(encoded, [1, 2, 3, 4])
  push_session_bytes(encoded, []) // server certificate
  push_session_u32(encoded, 0L) // server endpoints
  push_session_u32(encoded, 0L) // server software certificates
  push_session_string(encoded, "") // server signature algorithm
  push_session_bytes(encoded, []) // server signature
  push_session_u32(encoded, 1_048_576L)
  let expected : CreateSessionResponse = {
    response_header,
    session_id,
    authentication_token,
    revised_session_timeout: 60_000.0,
    server_nonce: [1, 2, 3, 4],
    max_request_message_size: 1_048_576L,
    anonymous_policy_id: None,
  }
  assert_eq(
    decode_create_session_response(encoded, 0),
    Ok((expected, encoded.length())),
  )
}

///|
test "CreateSession response rejects wrong service and truncation" {
  assert_eq(
    decode_create_session_response(
      @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 461L).unwrap()),
      0,
    ),
    Err(
      "services: expected CreateSessionResponse binary TypeId 464, got ns=0;i=461",
    ),
  )
}

///|
test "CreateSession array counts accept the null encoding as empty" {
  // open62541 sends serverSoftwareCertificates as a null array.
  let null_array : Array[Int32] = [0xFF, 0xFF, 0xFF, 0xFF]
  assert_eq(
    read_session_count(null_array, 0, "software certificates"),
    Ok((0, 4)),
  )
  let oversized : Array[Int32] = [0x00, 0x00, 0x00, 0x80]
  assert_eq(
    read_session_count(oversized, 0, "software certificates"),
    Err("services: oversized software certificates array"),
  )
}

///|
test "CreateSession reports the StatusCode when the server answers ServiceFault" {
  let wire = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 397L).unwrap(),
  )
  let header : ResponseHeader = {
    timestamp: 0L,
    request_handle: 4L,
    service_result: 0x8001_0000L,
    string_table: [],
  }
  for byte in encode_response_header(header) {
    wire.push(byte)
  }
  assert_eq(
    decode_create_session_response(wire, 0),
    Err(
      "services: expected CreateSessionResponse binary TypeId 464, got ns=0;i=397" +
      " (ServiceFault service_result=0x80010000)",
    ),
  )
}
