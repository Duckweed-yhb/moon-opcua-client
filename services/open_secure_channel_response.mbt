///|
/// Security token issued by an OPC UA server for one SecureChannel.
#derive(Eq, Debug)
pub(all) struct ChannelSecurityToken {
  channel_id : Int64
  token_id : Int64
  created_at : Int64
  revised_lifetime : Int64
}

///|
/// OpenSecureChannelResponse binary service body.
#derive(Eq, Debug)
pub(all) struct OpenSecureChannelResponse {
  response_header : ResponseHeader
  server_protocol_version : Int64
  security_token : ChannelSecurityToken
  server_nonce : Array[Int32]
}

///|
/// Encode TypeId 449 and an OpenSecureChannelResponse body.
pub fn encode_open_secure_channel_response(
  value : OpenSecureChannelResponse,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 449L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_response_field(out, value.server_protocol_version)
  push_response_field(out, value.security_token.channel_id)
  push_response_field(out, value.security_token.token_id)
  push_token_time(out, value.security_token.created_at)
  push_response_field(out, value.security_token.revised_lifetime)
  push_response_bytes(out, value.server_nonce)
  out
}

///|
/// Decode TypeId 449 and an OpenSecureChannelResponse body.
pub fn decode_open_secure_channel_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(OpenSecureChannelResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 449L).unwrap() {
    return Err("services: expected OpenSecureChannelResponse binary TypeId 449")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (server_protocol_version, p3) = match @uatcp.read_u32_le(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (channel_id, p4) = match @uatcp.read_u32_le(data, p3) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (token_id, p5) = match @uatcp.read_u32_le(data, p4) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (created_at, p6) = match read_token_time(data, p5) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (revised_lifetime, p7) = match @uatcp.read_u32_le(data, p6) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (server_nonce, end) = match read_response_bytes(data, p7) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(
    (
      {
        response_header,
        server_protocol_version,
        security_token: { channel_id, token_id, created_at, revised_lifetime, },
        server_nonce,
      },
      end,
    ),
  )
}

///|
fn push_response_field(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("services: response field is outside UInt32")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_token_time(out : Array[Int32], value : Int64) -> Unit {
  let bits = value.reinterpret_as_uint64()
  for shift in [0, 8, 16, 24, 32, 40, 48, 56] {
    out.push(((bits >> shift) & 0xFFUL).to_int())
  }
}

///|
fn read_token_time(
  data : Array[Int32],
  start : Int32,
) -> Result[(Int64, Int32), String] {
  if start < 0 || start + 8 > data.length() {
    return Err("services: truncated channel token timestamp")
  }
  let mut bits = 0UL
  for i in 0..<8 {
    bits = bits | (data[start + i].to_uint64() << (i * 8))
  }
  Ok((bits.reinterpret_as_int64(), start + 8))
}

///|
fn push_response_bytes(out : Array[Int32], value : Array[Int32]) -> Unit {
  push_response_field(out, value.length().to_int64())
  for b in value {
    if b < 0 || b > 255 {
      abort("services: server nonce contains a non-byte value")
    }
    out.push(b)
  }
}

///|
fn read_response_bytes(
  data : Array[Int32],
  start : Int32,
) -> Result[(Array[Int32], Int32), String] {
  let (length, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  // A null ByteString (length 0xFFFFFFFF per Part 6) is equivalent to an
  // empty nonce for this client; some server stacks encode an absent nonce
  // as null rather than as a zero-length ByteString.
  if length == 0xFFFF_FFFFL {
    return Ok(([], next))
  }
  if length > 0x7FFF_FFFFL {
    return Err("services: server nonce exceeds UInt32 range")
  }
  let count = length.to_int()
  if next + count > data.length() {
    return Err("services: server nonce exceeds remaining response bytes")
  }
  let value : Array[Int32] = []
  for i in 0..<count {
    value.push(data[next + i])
  }
  Ok((value, next + count))
}

///|
test "OpenSecureChannelResponse and token roundtrip" {
  let response : OpenSecureChannelResponse = {
    response_header: {
      timestamp: 133_801_632_000_000_000L,
      request_handle: 1L,
      service_result: 0L,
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
    response_header: { timestamp: 0L, request_handle: 9L, service_result: 0L, },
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
