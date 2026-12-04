///|
/// Whether a client requests a new token or renews an existing channel.
#derive(Eq, Debug)
pub enum SecurityTokenRequestType {
  Issue
  Renew
}

///|
/// OPC UA MessageSecurityMode values.
#derive(Eq, Debug)
pub enum MessageSecurityMode {
  None
  Sign
  SignAndEncrypt
}

///|
/// Fields of OpenSecureChannelRequest after its binary encoding NodeId.
#derive(Eq, Debug)
pub(all) struct OpenSecureChannelRequest {
  request_header : RequestHeader
  client_protocol_version : Int64
  request_type : SecurityTokenRequestType
  security_mode : MessageSecurityMode
  client_nonce : Array[Int32]
  requested_lifetime : Int64
}

///|
/// Construct the initial SecurityPolicy None request used by the first client
/// milestone. An empty nonce is required when no message security is applied.
pub fn OpenSecureChannelRequest::issue_none(
  request_header : RequestHeader,
  requested_lifetime : Int64,
) -> Result[OpenSecureChannelRequest, String] {
  if requested_lifetime < 0L || requested_lifetime > 0xFFFF_FFFFL {
    return Err("services: requested channel lifetime is outside UInt32")
  }
  Ok({
    request_header,
    client_protocol_version: 0L,
    request_type: SecurityTokenRequestType::Issue,
    security_mode: MessageSecurityMode::None,
    client_nonce: [],
    requested_lifetime,
  })
}

///| Encode the service TypeId and OpenSecureChannelRequest body.

///|
/// The binary encoding id is namespace 0, numeric NodeId 446.
pub fn encode_open_secure_channel_request(
  value : OpenSecureChannelRequest,
) -> Array[Int32] {
  validate_u32(value.client_protocol_version, "client protocol version")
  validate_u32(value.requested_lifetime, "requested channel lifetime")
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 446L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  push_u32(out, value.client_protocol_version)
  push_u32(
    out,
    match value.request_type {
      SecurityTokenRequestType::Issue => 0L
      SecurityTokenRequestType::Renew => 1L
    },
  )
  push_u32(
    out,
    match value.security_mode {
      MessageSecurityMode::None => 1L
      MessageSecurityMode::Sign => 2L
      MessageSecurityMode::SignAndEncrypt => 3L
    },
  )
  push_byte_string(out, value.client_nonce)
  push_u32(out, value.requested_lifetime)
  out
}

///|
/// Decode and verify the service TypeId and request body.
pub fn decode_open_secure_channel_request(
  data : Array[Int32],
  start : Int32,
) -> Result[(OpenSecureChannelRequest, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 446L).unwrap() {
    return Err("services: expected OpenSecureChannelRequest binary TypeId 446")
  }
  let (request_header, p2) = match decode_request_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (client_protocol_version, p3) = match @uatcp.read_u32_le(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (request_type_value, p4) = match @uatcp.read_u32_le(data, p3) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let request_type = if request_type_value == 0L {
    SecurityTokenRequestType::Issue
  } else if request_type_value == 1L {
    SecurityTokenRequestType::Renew
  } else {
    return Err("services: invalid SecurityTokenRequestType")
  }
  let (security_mode_value, p5) = match @uatcp.read_u32_le(data, p4) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let security_mode = if security_mode_value == 1L {
    MessageSecurityMode::None
  } else if security_mode_value == 2L {
    MessageSecurityMode::Sign
  } else if security_mode_value == 3L {
    MessageSecurityMode::SignAndEncrypt
  } else {
    return Err("services: invalid MessageSecurityMode")
  }
  let (client_nonce, p6) = match read_byte_string(data, p5) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (requested_lifetime, end) = match @uatcp.read_u32_le(data, p6) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(
    (
      {
        request_header,
        client_protocol_version,
        request_type,
        security_mode,
        client_nonce,
        requested_lifetime,
      },
      end,
    ),
  )
}

///|
fn validate_u32(value : Int64, field : String) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("services: " + field + " is outside UInt32")
  }
}

///|
fn push_u32(out : Array[Int32], value : Int64) -> Unit {
  validate_u32(value, "UInt32 value")
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_byte_string(out : Array[Int32], value : Array[Int32]) -> Unit {
  push_u32(out, value.length().to_int64())
  for b in value {
    if b < 0 || b > 0xFF {
      abort("services: ByteString contains a non-byte value")
    }
    out.push(b)
  }
}

///|
fn read_byte_string(
  data : Array[Int32],
  start : Int32,
) -> Result[(Array[Int32], Int32), String] {
  let (length, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if length > 0x7FFF_FFFFL {
    return Err("services: null ByteString is not accepted in this request")
  }
  let count = length.to_int()
  if next + count > data.length() {
    return Err("services: ByteString exceeds remaining request bytes")
  }
  let value : Array[Int32] = []
  for i in 0..<count {
    value.push(data[next + i])
  }
  Ok((value, next + count))
}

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
    Err("services: expected OpenSecureChannelRequest binary TypeId 446"),
  )
}
