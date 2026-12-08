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
  wrap_symmetric_chunk(
    value.message_type,
    value.security_header,
    value.sequence_header.sequence_number,
    value.sequence_header.request_id,
    value.body,
    0x46,
  )
}

///|
/// Split one symmetric message into `C` continuation chunks followed by one
/// `F` final chunk. Every chunk repeats the symmetric security header and the
/// sequence header; the SequenceNumber increments per chunk while the RequestId
/// stays constant across the whole message. `max_payload` bounds the service
/// body bytes per chunk; the fixed headers are outside that limit.
///
/// A body that fits in one chunk yields a single `F` chunk, matching
/// `encode_symmetric_chunk`. Sequence numbers are drawn from the channel's
/// `SequenceState`, so split chunks stay consecutive on the wire.
pub fn encode_symmetric_chunks(
  state : SequenceState,
  message_type : String,
  security_header : SymmetricSecurityHeader,
  request_id : Int64,
  body : Array[Int32],
  max_payload : Int32,
) -> Result[Array[Array[Int32]], String] {
  if message_type != "MSG" && message_type != "CLO" {
    return Err("securechannel: symmetric chunk type must be MSG or CLO")
  }
  if max_payload < 1 {
    return Err("securechannel: maximum chunk payload must be positive")
  }
  if request_id < 0L || request_id > 0xFFFF_FFFFL {
    return Err("securechannel: RequestId is outside UInt32")
  }
  let chunks : Array[Array[Int32]] = []
  let total = body.length()
  if total == 0 {
    let frame = wrap_symmetric_chunk(
      message_type,
      security_header,
      state.allocate_sequence(),
      request_id,
      [],
      0x46,
    )
    chunks.push(frame)
    return Ok(chunks)
  }
  let mut offset = 0
  while offset < total {
    let remaining = total - offset
    let is_final = remaining <= max_payload
    let slice_len = if is_final { remaining } else { max_payload }
    let sequence_number = state.allocate_sequence()
    let slice : Array[Int32] = []
    for i in offset..<(offset + slice_len) {
      slice.push(body[i])
    }
    let chunk_type = if is_final { 0x46 } else { 0x43 }
    chunks.push(
      wrap_symmetric_chunk(
        message_type, security_header, sequence_number, request_id, slice, chunk_type,
      ),
    )
    offset = offset + slice_len
  }
  Ok(chunks)
}

///|
/// Assemble one symmetric chunk frame from its per-chunk fields.
fn wrap_symmetric_chunk(
  message_type : String,
  security_header : SymmetricSecurityHeader,
  sequence_number : Int64,
  request_id : Int64,
  slice : Array[Int32],
  chunk_type : Int32,
) -> Array[Int32] {
  let payload : Array[Int32] = []
  push_conversation_u32(payload, security_header.secure_channel_id)
  push_conversation_u32(payload, security_header.token_id)
  push_sequence_header(payload, { sequence_number, request_id, })
  payload.append(slice)
  let header = match
    @uatcp.MessageHeader::new(
      message_type,
      chunk_type,
      payload.length().to_int64() + 8L,
    ) {
    Ok(value) => value
    Err(e) => abort(e)
  }
  let frame = @uatcp.encode_header(header)
  frame.append(payload)
  frame
}

///|
/// Reassemble one inbound MSG/CLO message from its `C` continuation chunks
/// and final `F` chunk. Each chunk repeats the symmetric security header and
/// sequence header; only the service body portions are concatenated.
///
/// Validation: message type is constant across chunks; channel id and token
/// id match; RequestId is constant; SequenceNumbers are consecutive. The
/// returned `sequence_header.sequence_number` is the last chunk's number, so
/// the inbound tracker baseline advances to the end of the message. An `A`
/// abort chunk is rejected here; abort state is handled by the transport
/// assembler instead.
pub fn reassemble_symmetric(
  frames : Array[Array[Int32]],
) -> Result[SymmetricChunk, String] {
  if frames.length() == 0 {
    return Err("securechannel: no symmetric chunks to reassemble")
  }
  let mut message_type : String? = None
  let mut channel_id = 0L
  let mut token_id = 0L
  let mut request_id = 0L
  let mut last_sequence = 0L
  let mut prev_was_final = false
  let body : Array[Int32] = []
  for frame in frames {
    let header = match @uatcp.decode_header(frame) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if header.message_size != frame.length().to_int64() {
      return Err("securechannel: chunk length does not match header")
    }
    if header.message_type != "MSG" && header.message_type != "CLO" {
      return Err("securechannel: expected MSG or CLO chunk")
    }
    if header.chunk_type == 0x41 {
      return Err("securechannel: abort chunk cannot be reassembled")
    }
    if prev_was_final {
      return Err("securechannel: chunk follows the final chunk")
    }
    let (channel, p1) = match @uatcp.read_u32_le(frame, 8) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (token, p2) = match @uatcp.read_u32_le(frame, p1) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (sequence, p3) = match @uatcp.read_u32_le(frame, p2) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (rid, p4) = match @uatcp.read_u32_le(frame, p3) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if p4 != 24 {
      return Err("securechannel: symmetric header layout mismatch")
    }
    match message_type {
      None => {
        message_type = Some(header.message_type)
        channel_id = channel
        token_id = token
        request_id = rid
        last_sequence = sequence
      }
      Some(active) => {
        if active != header.message_type {
          return Err("securechannel: message type changed before final chunk")
        }
        if channel != channel_id || token != token_id {
          return Err("securechannel: chunk uses an unexpected channel token")
        }
        if rid != request_id {
          return Err(
            "securechannel: chunk RequestId does not match the message",
          )
        }
        if sequence != next_u32_nonzero(last_sequence) {
          return Err("securechannel: chunk SequenceNumber is not consecutive")
        }
        last_sequence = sequence
      }
    }
    for i in 24..<frame.length() {
      body.push(frame[i])
    }
    if header.chunk_type == 0x46 {
      prev_was_final = true
    } else if header.chunk_type != 0x43 {
      return Err("securechannel: unsupported chunk type")
    }
  }
  if !prev_was_final {
    return Err("securechannel: message ends without a final chunk")
  }
  Ok({
    message_type: match message_type {
      Some(value) => value
      None => abort("securechannel: internal reassembly state is empty")
    },
    security_header: { secure_channel_id: channel_id, token_id, },
    sequence_header: { sequence_number: last_sequence, request_id, },
    body,
  })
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
test "symmetric splitter keeps one final chunk when the body fits" {
  let state = SequenceState::new()
  let security : SymmetricSecurityHeader = {
    secure_channel_id: 42L,
    token_id: 9L,
  }
  let body = [1, 2, 3]
  let chunks = encode_symmetric_chunks(state, "MSG", security, 5L, body, 100).unwrap()
  assert_eq(chunks.length(), 1)
  let header = @uatcp.decode_header(chunks[0]).unwrap()
  assert_eq(header.chunk_type, 0x46)
  let decoded = decode_symmetric_chunk(chunks[0]).unwrap()
  assert_eq(decoded.body, body)
  assert_eq(decoded.sequence_header.request_id, 5L)
}

///|
test "symmetric splitter emits continuation chunks with consecutive sequences" {
  let state = SequenceState::new()
  let security : SymmetricSecurityHeader = {
    secure_channel_id: 7L,
    token_id: 3L,
  }
  let body : Array[Int32] = [1, 2, 3, 4, 5, 6, 7]
  let chunks = encode_symmetric_chunks(state, "MSG", security, 11L, body, 3).unwrap()
  // 7 bytes at 3 bytes per chunk: C(3), C(3), F(1).
  assert_eq(chunks.length(), 3)
  let types = [0x43, 0x43, 0x46]
  let sequences = [1L, 2L, 3L]
  let reassembled : Array[Int32] = []
  for index, frame in chunks {
    let header = @uatcp.decode_header(frame).unwrap()
    assert_eq(header.chunk_type, types[index])
    let (channel, p1) = @uatcp.read_u32_le(frame, 8).unwrap()
    let (token, p2) = @uatcp.read_u32_le(frame, p1).unwrap()
    let (sequence, p3) = @uatcp.read_u32_le(frame, p2).unwrap()
    let (request_id, p4) = @uatcp.read_u32_le(frame, p3).unwrap()
    assert_eq(channel, 7L)
    assert_eq(token, 3L)
    assert_eq(sequence, sequences[index])
    assert_eq(request_id, 11L)
    for i in p4..<frame.length() {
      reassembled.push(frame[i])
    }
  }
  assert_eq(reassembled, body)
}

///|
test "symmetric splitter rejects invalid type and payload limit" {
  let state = SequenceState::new()
  let security : SymmetricSecurityHeader = {
    secure_channel_id: 1L,
    token_id: 1L,
  }
  assert_eq(
    encode_symmetric_chunks(state, "OPN", security, 1L, [1], 10),
    Err("securechannel: symmetric chunk type must be MSG or CLO"),
  )
  assert_eq(
    encode_symmetric_chunks(state, "MSG", security, 1L, [1], 0),
    Err("securechannel: maximum chunk payload must be positive"),
  )
}

///|
test "reassembler joins continuation and final bodies" {
  let state = SequenceState::new()
  let security : SymmetricSecurityHeader = {
    secure_channel_id: 7L,
    token_id: 3L,
  }
  let body : Array[Int32] = [1, 2, 3, 4, 5, 6, 7]
  let frames = encode_symmetric_chunks(state, "MSG", security, 11L, body, 3).unwrap()
  assert_eq(frames.length(), 3)
  let assembled = reassemble_symmetric(frames).unwrap()
  assert_eq(assembled.body, body)
  assert_eq(assembled.message_type, "MSG")
  assert_eq(assembled.security_header, security)
  assert_eq(assembled.sequence_header.request_id, 11L)
  assert_eq(assembled.sequence_header.sequence_number, 3L)
}

///|
test "reassembler accepts a single final chunk" {
  let state = SequenceState::new()
  let security : SymmetricSecurityHeader = {
    secure_channel_id: 42L,
    token_id: 9L,
  }
  let body = [0x01, 0x00, 0xBE, 0x01]
  let frames = encode_symmetric_chunks(state, "CLO", security, 5L, body, 100).unwrap()
  let assembled = reassemble_symmetric(frames).unwrap()
  assert_eq(assembled.body, body)
  assert_eq(assembled.message_type, "CLO")
  assert_eq(assembled.sequence_header.request_id, 5L)
}

///|
fn test_sym_frame(
  channel : Int64,
  token : Int64,
  sequence : Int64,
  rid : Int64,
  chunk_type : Int32,
  body : Array[Int32],
) -> Array[Int32] {
  wrap_symmetric_chunk(
    "MSG",
    { secure_channel_id: channel, token_id: token, },
    sequence,
    rid,
    body,
    chunk_type,
  )
}

///|
test "reassembler rejects a changed RequestId across chunks" {
  let frames : Array[Array[Int32]] = [
    test_sym_frame(7L, 3L, 1L, 5L, 0x43, [1]),
    test_sym_frame(7L, 3L, 2L, 6L, 0x46, [2]),
  ]
  assert_eq(
    reassemble_symmetric(frames),
    Err("securechannel: chunk RequestId does not match the message"),
  )
}

///|
test "reassembler rejects a non-consecutive SequenceNumber" {
  let frames : Array[Array[Int32]] = [
    test_sym_frame(7L, 3L, 1L, 5L, 0x43, [1]),
    test_sym_frame(7L, 3L, 5L, 5L, 0x46, [2]),
  ]
  assert_eq(
    reassemble_symmetric(frames),
    Err("securechannel: chunk SequenceNumber is not consecutive"),
  )
}

///|
test "reassembler accepts SequenceNumber wrap from max back to one" {
  let frames : Array[Array[Int32]] = [
    test_sym_frame(7L, 3L, 0xFFFFFFFEL, 5L, 0x43, [1]),
    test_sym_frame(7L, 3L, 0xFFFF_FFFFL, 5L, 0x43, [2]),
    test_sym_frame(7L, 3L, 1L, 5L, 0x46, [3]),
  ]
  let assembled = reassemble_symmetric(frames).unwrap()
  assert_eq(assembled.body, [1, 2, 3])
  assert_eq(assembled.sequence_header.sequence_number, 1L)
}

///|
test "reassembler rejects a gap that skips the wrapped value" {
  let frames : Array[Array[Int32]] = [
    test_sym_frame(7L, 3L, 0xFFFF_FFFFL, 5L, 0x43, [1]),
    test_sym_frame(7L, 3L, 2L, 5L, 0x46, [2]),
  ]
  assert_eq(
    reassemble_symmetric(frames),
    Err("securechannel: chunk SequenceNumber is not consecutive"),
  )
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
