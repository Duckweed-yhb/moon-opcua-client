///|
/// Anonymous ActivateSession request for SecurityPolicy None. The client
/// signature, software certificate list and locale list are encoded empty.
#derive(Eq, Debug)
pub(all) struct ActivateSessionRequest {
  request_header : RequestHeader
  policy_id : String
}

///|
/// ActivateSession response fields required to install the renewed server
/// nonce and inspect per-certificate validation results.
#derive(Eq, Debug)
pub(all) struct ActivateSessionResponse {
  response_header : ResponseHeader
  server_nonce : Array[Int32]
  results : Array[Int64]
}

///|
/// Construct an anonymous activation request after CreateSession has returned
/// an authentication token.
pub fn ActivateSessionRequest::anonymous(
  request_header : RequestHeader,
  policy_id : String,
) -> Result[ActivateSessionRequest, String] {
  if policy_id.length() == 0 {
    return Err("services: anonymous token policy id cannot be empty")
  }
  Ok({ request_header, policy_id, })
}

///|
/// Encode TypeId 467 and an AnonymousIdentityToken ExtensionObject (binary
/// encoding TypeId 321).
pub fn encode_activate_session_request(
  value : ActivateSessionRequest,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 467L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  // ClientSignature: algorithm + signature.
  push_activate_string(out, "")
  push_activate_bytes(out, [])
  // ClientSoftwareCertificates[] and LocaleIds[].
  push_activate_u32(out, 0L)
  push_activate_u32(out, 0L)
  // UserIdentityToken ExtensionObject.
  out.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 321L).unwrap()),
  )
  out.push(0x01)
  let token_body : Array[Int32] = []
  push_activate_string(token_body, value.policy_id)
  push_activate_u32(out, token_body.length().to_int64())
  out.append(token_body)
  // UserTokenSignature.
  push_activate_string(out, "")
  push_activate_bytes(out, [])
  out
}

///|
/// Encode TypeId 470 with an empty DiagnosticInfo array.
pub fn encode_activate_session_response(
  value : ActivateSessionResponse,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 470L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_activate_bytes(out, value.server_nonce)
  push_activate_u32(out, value.results.length().to_int64())
  for result in value.results {
    push_activate_u32(out, result)
  }
  push_activate_u32(out, 0L)
  out
}

///|
/// Decode TypeId 470. DiagnosticInfo entries are rejected explicitly until a
/// public diagnostic model is available.
pub fn decode_activate_session_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(ActivateSessionResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 470L).unwrap() {
    return Err("services: expected ActivateSessionResponse binary TypeId 470")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (server_nonce, p3) = match read_activate_bytes(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (result_count, first_result) = match read_activate_count(data, p3) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let results : Array[Int64] = []
  let mut position = first_result
  for _ in 0..<result_count {
    let (result, next) = match @uatcp.read_u32_le(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    results.push(result)
    position = next
  }
  let (diagnostic_count, end) = match read_activate_count(data, position) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if diagnostic_count != 0 {
    return Err(
      "services: ActivateSessionResponse diagnostics are not implemented",
    )
  }
  Ok(({ response_header, server_nonce, results, }, end))
}

///|
fn push_activate_u32(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("services: ActivateSession UInt32 is outside range")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_activate_string(out : Array[Int32], value : String) -> Unit {
  let bytes = @uatcp.utf8_encode(value)
  push_activate_u32(out, bytes.length().to_int64())
  out.append(bytes)
}

///|
fn push_activate_bytes(out : Array[Int32], value : Array[Int32]) -> Unit {
  push_activate_u32(out, value.length().to_int64())
  for byte in value {
    if byte < 0 || byte > 255 {
      abort("services: ActivateSession ByteString contains a non-byte value")
    }
    out.push(byte)
  }
}

///|
fn read_activate_count(
  data : Array[Int32],
  start : Int32,
) -> Result[(Int32, Int32), String] {
  let (value, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  // A null ByteString is equivalent to an empty nonce here; see the note in
  // the OpenSecureChannel response reader.
  if value == 0xFFFF_FFFFL {
    return Ok((0, next))
  }
  if value > 0x7FFF_FFFFL {
    return Err("services: oversized ActivateSession array")
  }
  Ok((value.to_int(), next))
}

///|
fn read_activate_bytes(
  data : Array[Int32],
  start : Int32,
) -> Result[(Array[Int32], Int32), String] {
  let (count, next) = match read_activate_count(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if next + count > data.length() {
    return Err("services: ActivateSession ByteString exceeds remaining bytes")
  }
  let value : Array[Int32] = []
  for i in 0..<count {
    value.push(data[next + i])
  }
  Ok((value, next + count))
}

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
    response_header: { timestamp: 0L, request_handle: 8L, service_result: 0L, },
    server_nonce: [1, 2, 3, 4],
    results: [0L, 0x8012_0000L],
  }
  let encoded = encode_activate_session_response(response)
  assert_eq(
    decode_activate_session_response(encoded, 0),
    Ok((response, encoded.length())),
  )
}

///|
test "ActivateSession validates identity and response diagnostics" {
  let header = RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  assert_eq(
    ActivateSessionRequest::anonymous(header, ""),
    Err("services: anonymous token policy id cannot be empty"),
  )
  let response : ActivateSessionResponse = {
    response_header: { timestamp: 0L, request_handle: 1L, service_result: 0L, },
    server_nonce: [],
    results: [],
  }
  let encoded = encode_activate_session_response(response)
  encoded[encoded.length() - 4] = 1
  assert_eq(
    decode_activate_session_response(encoded, 0),
    Err("services: ActivateSessionResponse diagnostics are not implemented"),
  )
}
