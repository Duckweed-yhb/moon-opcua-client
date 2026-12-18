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

///|
/// A message that stops after a `C` continuation (connection loss or abort)
/// must be rejected as a whole and never decoded as a partial service body.
test "reassembler rejects a continuation without a final chunk" {
  let frames : Array[Array[Int32]] = [
    test_sym_frame(7L, 3L, 1L, 5L, 0x43, [1, 2]),
  ]
  assert_eq(
    reassemble_symmetric(frames),
    Err("securechannel: message ends without a final chunk"),
  )
  let aborted : Array[Array[Int32]] = [
    test_sym_frame(7L, 3L, 1L, 5L, 0x43, [1, 2]),
    test_sym_frame(7L, 3L, 2L, 5L, 0x41, [0, 0, 5, 0x80]),
  ]
  assert_eq(
    reassemble_symmetric(aborted),
    Err("securechannel: abort chunk cannot be reassembled"),
  )
}
