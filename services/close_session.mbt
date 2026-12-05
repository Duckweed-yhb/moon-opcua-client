///|
/// CloseSession request. Setting delete_subscriptions asks the server to remove
/// subscriptions owned by this Session before it is closed.
#derive(Eq, Debug)
pub(all) struct CloseSessionRequest {
  request_header : RequestHeader
  delete_subscriptions : Bool
}

///|
/// CloseSession response contains only the common ResponseHeader.
#derive(Eq, Debug)
pub(all) struct CloseSessionResponse {
  response_header : ResponseHeader
}

///|
/// Encode TypeId 473 and CloseSessionRequest.
pub fn encode_close_session_request(
  value : CloseSessionRequest,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 473L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  out.push(if value.delete_subscriptions { 1 } else { 0 })
  out
}

///|
/// Encode TypeId 476 and CloseSessionResponse.
pub fn encode_close_session_response(
  value : CloseSessionResponse,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 476L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  out
}

///|
/// Decode TypeId 476 and CloseSessionResponse.
pub fn decode_close_session_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(CloseSessionResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 476L).unwrap() {
    return Err("services: expected CloseSessionResponse binary TypeId 476")
  }
  let (response_header, end) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(({ response_header, }, end))
}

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
    response_header: { timestamp: 1L, request_handle: 12L, service_result: 0L, },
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
    Err("services: expected CloseSessionResponse binary TypeId 476"),
  )
}
