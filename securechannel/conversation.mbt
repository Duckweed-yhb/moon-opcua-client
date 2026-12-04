///|
/// Sequence header carried inside every Secure Conversation chunk.
#derive(Eq, Debug)
pub(all) struct SequenceHeader {
  sequence_number : Int64
  request_id : Int64
}

///|
/// Asymmetric security header used by OPN chunks.
#derive(Eq, Debug)
pub(all) struct AsymmetricSecurityHeader {
  security_policy_uri : String
  sender_certificate : Array[Int32]?
  receiver_certificate_thumbprint : Array[Int32]?
}

///|
/// Decoded final OPN chunk before service-body decoding.
#derive(Eq, Debug)
pub(all) struct OpenChunk {
  secure_channel_id : Int64
  security_header : AsymmetricSecurityHeader
  sequence_header : SequenceHeader
  body : Array[Int32]
}

///|
/// Symmetric security header shared by MSG and CLO chunks.
#derive(Eq, Debug)
pub(all) struct SymmetricSecurityHeader {
  secure_channel_id : Int64
  token_id : Int64
}

///|
/// Decoded final MSG or CLO chunk before service-body decoding.
#derive(Eq, Debug)
pub(all) struct SymmetricChunk {
  message_type : String
  security_header : SymmetricSecurityHeader
  sequence_header : SequenceHeader
  body : Array[Int32]
}

///|
/// SecurityPolicy None URI required by an unsecured OPN request.
pub fn security_policy_none_uri() -> String {
  "http://opcfoundation.org/UA/SecurityPolicy#None"
}

///|
/// Encode one final OPN chunk. Cryptographic signing and padding are outside
/// this function; SecurityPolicy None uses null certificate fields.
pub fn encode_open_chunk(value : OpenChunk) -> Array[Int32] {
  let payload : Array[Int32] = []
  push_conversation_u32(payload, value.secure_channel_id)
  push_conversation_string(payload, value.security_header.security_policy_uri)
  push_nullable_bytes(payload, value.security_header.sender_certificate)
  push_nullable_bytes(
    payload,
    value.security_header.receiver_certificate_thumbprint,
  )
  push_sequence_header(payload, value.sequence_header)
  payload.append(value.body)
  wrap_final_chunk("OPN", payload)
}

///|
/// Decode one final OPN chunk without interpreting its service body.
pub fn decode_open_chunk(data : Array[Int32]) -> Result[OpenChunk, String] {
  let header = match validate_final_chunk(data, "OPN") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (secure_channel_id, p1) = match @uatcp.read_u32_le(data, 8) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (security_policy_uri, p2) = match @uatcp.read_string(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (sender_certificate, p3) = match read_nullable_bytes(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (receiver_certificate_thumbprint, p4) = match
    read_nullable_bytes(data, p3) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (sequence_header, p5) = match read_sequence_header(data, p4) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let body = copy_range(data, p5, header.message_size.to_int())
  Ok({
    secure_channel_id,
    security_header: {
      security_policy_uri,
      sender_certificate,
      receiver_certificate_thumbprint,
    },
    sequence_header,
    body,
  })
}

///|
/// Encode one final MSG or CLO chunk.
pub fn encode_symmetric_chunk(value : SymmetricChunk) -> Array[Int32] {
  if value.message_type != "MSG" && value.message_type != "CLO" {
    abort("securechannel: symmetric chunk type must be MSG or CLO")
  }
  let payload : Array[Int32] = []
  push_conversation_u32(payload, value.security_header.secure_channel_id)
  push_conversation_u32(payload, value.security_header.token_id)
  push_sequence_header(payload, value.sequence_header)
  payload.append(value.body)
  wrap_final_chunk(value.message_type, payload)
}

///|
/// Decode one final MSG or CLO chunk.
pub fn decode_symmetric_chunk(
  data : Array[Int32],
) -> Result[SymmetricChunk, String] {
  let common = match @uatcp.decode_header(data) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if common.message_type != "MSG" && common.message_type != "CLO" {
    return Err("securechannel: expected MSG or CLO chunk")
  }
  if common.chunk_type != 0x46 ||
    common.message_size != data.length().to_int64() {
    return Err("securechannel: expected one complete final symmetric chunk")
  }
  let (secure_channel_id, p1) = match @uatcp.read_u32_le(data, 8) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (token_id, p2) = match @uatcp.read_u32_le(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (sequence_header, p3) = match read_sequence_header(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok({
    message_type: common.message_type,
    security_header: { secure_channel_id, token_id, },
    sequence_header,
    body: copy_range(data, p3, data.length()),
  })
}

///|
fn push_sequence_header(out : Array[Int32], value : SequenceHeader) -> Unit {
  push_conversation_u32(out, value.sequence_number)
  push_conversation_u32(out, value.request_id)
}

///|
fn read_sequence_header(
  data : Array[Int32],
  start : Int32,
) -> Result[(SequenceHeader, Int32), String] {
  let (sequence_number, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (request_id, end) = match @uatcp.read_u32_le(data, next) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(({ sequence_number, request_id, }, end))
}

///|
fn wrap_final_chunk(
  message_type : String,
  payload : Array[Int32],
) -> Array[Int32] {
  let header = @uatcp.MessageHeader::new(
    message_type,
    0x46,
    payload.length().to_int64() + 8L,
  ).unwrap()
  let out = @uatcp.encode_header(header)
  out.append(payload)
  out
}

///|
fn validate_final_chunk(
  data : Array[Int32],
  message_type : String,
) -> Result[@uatcp.MessageHeader, String] {
  let header = match @uatcp.decode_header(data) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if header.message_type != message_type || header.chunk_type != 0x46 {
    return Err("securechannel: unexpected chunk type")
  }
  if header.message_size != data.length().to_int64() {
    return Err("securechannel: chunk length does not match header")
  }
  Ok(header)
}

///|
fn push_conversation_u32(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("securechannel: UInt32 value is outside its wire range")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_conversation_string(out : Array[Int32], value : String) -> Unit {
  let bytes = @uatcp.utf8_encode(value)
  push_conversation_u32(out, bytes.length().to_int64())
  out.append(bytes)
}

///|
fn push_nullable_bytes(out : Array[Int32], value : Array[Int32]?) -> Unit {
  match value {
    None => {
      out.push(0xFF)
      out.push(0xFF)
      out.push(0xFF)
      out.push(0xFF)
    }
    Some(bytes) => {
      push_conversation_u32(out, bytes.length().to_int64())
      for b in bytes {
        if b < 0 || b > 255 {
          abort("securechannel: ByteString contains a non-byte value")
        }
        out.push(b)
      }
    }
  }
}

///|
fn read_nullable_bytes(
  data : Array[Int32],
  start : Int32,
) -> Result[(Array[Int32]?, Int32), String] {
  let (length, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if length == 0xFFFF_FFFFL {
    return Ok((None, next))
  }
  if length > 0x7FFF_FFFFL || next + length.to_int() > data.length() {
    return Err("securechannel: invalid or truncated ByteString")
  }
  Ok(
    (
      Some(copy_range(data, next, next + length.to_int())),
      next + length.to_int(),
    ),
  )
}

///|
fn copy_range(data : Array[Int32], start : Int32, end : Int32) -> Array[Int32] {
  let out : Array[Int32] = []
  for i in start..<end {
    out.push(data[i])
  }
  out
}

///|
test "SecurityPolicy None OPN chunk roundtrips null certificates" {
  let value : OpenChunk = {
    secure_channel_id: 0L,
    security_header: {
      security_policy_uri: security_policy_none_uri(),
      sender_certificate: None,
      receiver_certificate_thumbprint: None,
    },
    sequence_header: { sequence_number: 1L, request_id: 1L, },
    body: [1, 2, 3, 4],
  }
  let encoded = encode_open_chunk(value)
  assert_eq(decode_open_chunk(encoded), Ok(value))
}

///|
test "MSG and CLO chunks preserve channel token and body" {
  for message_type in ["MSG", "CLO"] {
    let value : SymmetricChunk = {
      message_type,
      security_header: { secure_channel_id: 42L, token_id: 9L, },
      sequence_header: { sequence_number: 17L, request_id: 5L, },
      body: [0x01, 0x00, 0xBE, 0x01],
    }
    assert_eq(decode_symmetric_chunk(encode_symmetric_chunk(value)), Ok(value))
  }
}

///|
test "Secure Conversation decoder rejects mismatched lengths" {
  let value : OpenChunk = {
    secure_channel_id: 0L,
    security_header: {
      security_policy_uri: security_policy_none_uri(),
      sender_certificate: None,
      receiver_certificate_thumbprint: None,
    },
    sequence_header: { sequence_number: 1L, request_id: 1L, },
    body: [],
  }
  let encoded = encode_open_chunk(value)
  encoded.push(0)
  assert_eq(
    decode_open_chunk(encoded),
    Err("securechannel: chunk length does not match header"),
  )
}
