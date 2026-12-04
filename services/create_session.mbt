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
