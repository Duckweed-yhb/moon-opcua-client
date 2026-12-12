///|
test "anonymous ActivateSession request uses service and token TypeIds" {
  let header : RequestHeader = {
    authentication_token: @uabinary.numeric_node_id(1, 77L).unwrap(),
    timestamp: 0L,
    request_handle: 8L,
    return_diagnostics: 0L,
    audit_entry_id: "",
    timeout_hint: 5000L,
  }
  let request = ActivateSessionRequest::anonymous(header, "anonymous").unwrap()
  let encoded = encode_activate_session_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[2], 0xD3)
  assert_eq(encoded[3], 0x01)
  assert_true(encoded.length() > 55)
}

///|
test "ActivateSession response roundtrips nonce and status results" {
  let response : ActivateSessionResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 8L,
      service_result: 0L,
      string_table: [],
    },
    server_nonce: [1, 2, 3, 4],
    results: [0L, 0x8012_0000L],
    diagnostics: [],
  }
  let encoded = encode_activate_session_response(response)
  assert_eq(
    decode_activate_session_response(encoded, 0),
    Ok((response, encoded.length())),
  )
}

///|
test "ActivateSession validates identity and decodes diagnostics" {
  let header = RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  assert_eq(
    ActivateSessionRequest::anonymous(header, ""),
    Err("services: anonymous token policy id cannot be empty"),
  )
  let response : ActivateSessionResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
    server_nonce: [],
    results: [0x8012_0000L],
    diagnostics: [@uabinary.empty_diagnostic_info()],
  }
  let encoded = encode_activate_session_response(response)
  assert_eq(
    decode_activate_session_response(encoded, 0),
    Ok((response, encoded.length())),
  )
}
