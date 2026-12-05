///|
/// Minimal ApplicationDescription emitted by a client during CreateSession.
#derive(Eq, Debug)
pub(all) struct ApplicationDescription {
  application_uri : String
  product_uri : String
  application_name : String
  gateway_server_uri : String
  discovery_profile_uri : String
  discovery_urls : Array[String]
}

///|
/// CreateSessionRequest fields needed by an OPC UA client.
#derive(Eq, Debug)
pub(all) struct CreateSessionRequest {
  request_header : RequestHeader
  client_description : ApplicationDescription
  server_uri : String
  endpoint_url : String
  session_name : String
  client_nonce : Array[Int32]
  client_certificate : Array[Int32]
  requested_session_timeout : Double
  max_response_message_size : Int64
}

///|
/// CreateSession fields required by the client to activate the negotiated
/// Session. Endpoint descriptions are fully consumed by the decoder so the
/// response can come from a real OPC UA server, but are intentionally not
/// retained until endpoint selection is exposed as a public API.
#derive(Eq, Debug)
pub(all) struct CreateSessionResponse {
  response_header : ResponseHeader
  session_id : @uabinary.NodeId
  authentication_token : @uabinary.NodeId
  revised_session_timeout : Double
  server_nonce : Array[Int32]
  max_request_message_size : Int64
}

///|
/// Build a SecurityPolicy None request with empty nonce and certificate.
pub fn CreateSessionRequest::anonymous_none(
  request_header : RequestHeader,
  application_uri : String,
  product_uri : String,
  application_name : String,
  endpoint_url : String,
  session_name : String,
  requested_session_timeout : Double,
  max_response_message_size : Int64,
) -> Result[CreateSessionRequest, String] {
  if requested_session_timeout <= 0.0 {
    return Err("services: requested session timeout must be positive")
  }
  if max_response_message_size < 0L || max_response_message_size > 0xFFFF_FFFFL {
    return Err("services: maximum response message size is outside UInt32")
  }
  Ok({
    request_header,
    client_description: {
      application_uri,
      product_uri,
      application_name,
      gateway_server_uri: "",
      discovery_profile_uri: "",
      discovery_urls: [],
    },
    server_uri: "",
    endpoint_url,
    session_name,
    client_nonce: [],
    client_certificate: [],
    requested_session_timeout,
    max_response_message_size,
  })
}

///|
/// Encode TypeId 461 and CreateSessionRequest.
pub fn encode_create_session_request(
  value : CreateSessionRequest,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 461L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  encode_application_description(out, value.client_description)
  push_session_string(out, value.server_uri)
  push_session_string(out, value.endpoint_url)
  push_session_string(out, value.session_name)
  push_session_bytes(out, value.client_nonce)
  push_session_bytes(out, value.client_certificate)
  push_session_double(out, value.requested_session_timeout)
  push_session_u32(out, value.max_response_message_size)
  out
}

///|
/// Decode TypeId 464 and consume the complete CreateSessionResponse wire
/// shape, including endpoint descriptions and software certificates.
pub fn decode_create_session_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(CreateSessionResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 464L).unwrap() {
    return Err("services: expected CreateSessionResponse binary TypeId 464")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (session_id, p3) = match @uabinary.decode_node_id(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (authentication_token, p4) = match @uabinary.decode_node_id(data, p3) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (revised_session_timeout, p5) = match read_session_double(data, p4) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (server_nonce, p6) = match read_session_bytes(data, p5) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (_, p7) = match read_session_bytes(data, p6) { // server certificate
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (endpoint_count, p8) = match read_session_count(data, p7, "endpoints") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut position = p8
  for _ in 0..<endpoint_count {
    position = match skip_endpoint_description(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
  }
  let (certificate_count, first_certificate) = match
    read_session_count(data, position, "software certificates") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  position = first_certificate
  for _ in 0..<certificate_count {
    position = match skip_session_bytes(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    position = match skip_session_bytes(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
  }
  position = match skip_session_string(data, position) { // signature algorithm
    Err(e) => return Err(e)
    Ok(value) => value
  }
  position = match skip_session_bytes(data, position) { // signature bytes
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (max_request_message_size, end) = match
    @uatcp.read_u32_le(data, position) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(
    (
      {
        response_header,
        session_id,
        authentication_token,
        revised_session_timeout,
        server_nonce,
        max_request_message_size,
      },
      end,
    ),
  )
}

///|
fn skip_endpoint_description(
  data : Array[Int32],
  start : Int32,
) -> Result[Int32, String] {
  let mut p = match skip_session_string(data, start) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  // ApplicationDescription.
  p = match skip_session_string(data, p) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  p = match skip_session_string(data, p) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  p = match skip_localized_text(data, p) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  p = match skip_fixed(data, p, 4, "application type") {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  p = match skip_session_string(data, p) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  p = match skip_session_string(data, p) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (discovery_count, first_discovery) = match
    read_session_count(data, p, "discovery URLs") {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  p = first_discovery
  for _ in 0..<discovery_count {
    p = match skip_session_string(data, p) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
  }
  p = match skip_session_bytes(data, p) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  p = match skip_fixed(data, p, 4, "message security mode") {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  p = match skip_session_string(data, p) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (token_count, first_token) = match
    read_session_count(data, p, "user token policies") {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  p = first_token
  for _ in 0..<token_count {
    p = match skip_session_string(data, p) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    p = match skip_fixed(data, p, 4, "user token type") {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    p = match skip_session_string(data, p) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    p = match skip_session_string(data, p) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    p = match skip_session_string(data, p) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
  }
  p = match skip_session_string(data, p) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  skip_fixed(data, p, 1, "security level")
}

///|
fn skip_localized_text(
  data : Array[Int32],
  start : Int32,
) -> Result[Int32, String] {
  if start < 0 || start >= data.length() {
    return Err("services: truncated LocalizedText")
  }
  let mask = data[start]
  if (mask & 0xFC) != 0 {
    return Err("services: unsupported LocalizedText mask")
  }
  let mut p = start + 1
  if (mask & 1) != 0 {
    p = match skip_session_string(data, p) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
  }
  if (mask & 2) != 0 {
    p = match skip_session_string(data, p) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
  }
  Ok(p)
}

///|
fn read_session_count(
  data : Array[Int32],
  start : Int32,
  field : String,
) -> Result[(Int32, Int32), String] {
  let (count, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if count > 0x7FFF_FFFFL {
    return Err("services: null or oversized " + field + " array")
  }
  Ok((count.to_int(), next))
}

///|
fn read_session_bytes(
  data : Array[Int32],
  start : Int32,
) -> Result[(Array[Int32], Int32), String] {
  let (wire_count, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if wire_count == 0xFFFF_FFFFL {
    return Ok(([], next))
  }
  if wire_count > 0x7FFF_FFFFL {
    return Err("services: oversized ByteString")
  }
  let count = wire_count.to_int()
  if next + count > data.length() {
    return Err("services: ByteString exceeds remaining bytes")
  }
  let value : Array[Int32] = []
  for i in 0..<count {
    value.push(data[next + i])
  }
  Ok((value, next + count))
}

///|
fn skip_session_bytes(
  data : Array[Int32],
  start : Int32,
) -> Result[Int32, String] {
  match read_session_bytes(data, start) {
    Err(e) => Err(e)
    Ok((_, next)) => Ok(next)
  }
}

///|
fn skip_session_string(
  data : Array[Int32],
  start : Int32,
) -> Result[Int32, String] {
  let (length, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if length == 0xFFFF_FFFFL {
    return Ok(next)
  }
  match @uatcp.read_string(data, start) {
    Err(e) => Err(e)
    Ok((_, end)) => Ok(end)
  }
}

///|
fn skip_fixed(
  data : Array[Int32],
  start : Int32,
  count : Int32,
  field : String,
) -> Result[Int32, String] {
  if start < 0 || start + count > data.length() {
    return Err("services: truncated " + field)
  }
  Ok(start + count)
}

///|
fn read_session_double(
  data : Array[Int32],
  start : Int32,
) -> Result[(Double, Int32), String] {
  if start < 0 || start + 8 > data.length() {
    return Err("services: truncated session Double")
  }
  let mut bits = 0UL
  for i in 0..<8 {
    bits = bits | (data[start + i].to_uint64() << (i * 8))
  }
  Ok((bits.reinterpret_as_double(), start + 8))
}

///|
fn encode_application_description(
  out : Array[Int32],
  value : ApplicationDescription,
) -> Unit {
  push_session_string(out, value.application_uri)
  push_session_string(out, value.product_uri)
  // LocalizedText: text present, locale absent.
  out.push(0x02)
  push_session_string(out, value.application_name)
  push_session_u32(out, 1L) // ApplicationType::Client
  push_session_string(out, value.gateway_server_uri)
  push_session_string(out, value.discovery_profile_uri)
  push_session_u32(out, value.discovery_urls.length().to_int64())
  for url in value.discovery_urls {
    push_session_string(out, url)
  }
}

///|
fn push_session_u32(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("services: session UInt32 field is outside range")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_session_string(out : Array[Int32], value : String) -> Unit {
  let bytes = @uatcp.utf8_encode(value)
  push_session_u32(out, bytes.length().to_int64())
  out.append(bytes)
}

///|
fn push_session_bytes(out : Array[Int32], value : Array[Int32]) -> Unit {
  push_session_u32(out, value.length().to_int64())
  for b in value {
    if b < 0 || b > 255 {
      abort("services: session ByteString contains a non-byte value")
    }
    out.push(b)
  }
}

///|
fn push_session_double(out : Array[Int32], value : Double) -> Unit {
  let bits = value.reinterpret_as_uint64()
  for shift in [0, 8, 16, 24, 32, 40, 48, 56] {
    out.push(((bits >> shift) & 0xFFUL).to_int())
  }
}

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
    Err("services: expected CreateSessionResponse binary TypeId 464"),
  )
}
