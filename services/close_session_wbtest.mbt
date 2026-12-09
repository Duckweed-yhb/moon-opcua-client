///|
test "CloseSession request carries authentication token and deletion policy" {
  let request : CloseSessionRequest = {
    request_header: {
      authentication_token: @uabinary.numeric_node_id(2, 99L).unwrap(),
      timestamp: 0L,
      request_handle: 12L,
      return_diagnostics: 0L,
      audit_entry_id: "",
      timeout_hint: 2000L,
    },
    delete_subscriptions: true,
  }
  let encoded = encode_close_session_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[2], 0xD9)
  assert_eq(encoded[3], 0x01)
  assert_eq(encoded[encoded.length() - 1], 1)
}

///|
test "CloseSession response roundtrips common header" {
  let response : CloseSessionResponse = {
    response_header: {
      timestamp: 1L,
      request_handle: 12L,
      service_result: 0L,
      string_table: [],
    },
  }
  let encoded = encode_close_session_response(response)
  assert_eq(
    decode_close_session_response(encoded, 0),
    Ok((response, encoded.length())),
  )
}

///|
test "CloseSession response rejects another service TypeId" {
  assert_eq(
    decode_close_session_response(
      @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 470L).unwrap()),
      0,
    ),
    Err(
      "services: expected CloseSessionResponse binary TypeId 476, got ns=0;i=470",
    ),
  )
}
