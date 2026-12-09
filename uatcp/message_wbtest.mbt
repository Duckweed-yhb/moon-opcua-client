///|
test "HEL roundtrip uses the UA-TCP wire layout" {
  let hello : Hello = {
    protocol_version: 0L,
    receive_buffer_size: 65535L,
    send_buffer_size: 65535L,
    max_message_size: 0L,
    max_chunk_count: 0L,
    endpoint_url: "opc.tcp://localhost:4840",
  }
  let encoded = encode_hello(hello)
  assert_eq(encoded[0], 0x48)
  assert_eq(encoded[1], 0x45)
  assert_eq(encoded[2], 0x4C)
  assert_eq(encoded[3], 0x46)
  assert_eq(decode_hello(encoded), Ok(hello))
}

///|
test "ACK roundtrip has the fixed 28-byte size" {
  let ack : Acknowledge = {
    protocol_version: 0L,
    receive_buffer_size: 65536L,
    send_buffer_size: 65536L,
    max_message_size: 16_777_216L,
    max_chunk_count: 256L,
  }
  let encoded = encode_acknowledge(ack)
  assert_eq(encoded.length(), 28)
  assert_eq(decode_acknowledge(encoded), Ok(ack))
}

///|
test "stream splitter handles sticky and partial frames" {
  let ack : Acknowledge = {
    protocol_version: 0L,
    receive_buffer_size: 8192L,
    send_buffer_size: 8192L,
    max_message_size: 0L,
    max_chunk_count: 0L,
  }
  let frame = encode_acknowledge(ack)
  let stream : Array[Int32] = []
  stream.append(frame)
  stream.append(frame)
  stream.push(0x41)
  stream.push(0x43)
  match split_complete_frames(stream) {
    Err(e) => fail(e)
    Ok((frames, remainder)) => {
      assert_eq(frames.length(), 2)
      assert_eq(remainder, [0x41, 0x43])
    }
  }
}

///|
test "malformed header and size are rejected" {
  assert_eq(decode_header([0x48, 0x45]), Err("uatcp: truncated message header"))
  let bad = [0x48, 0x45, 0x4C, 0x46, 0x07, 0x00, 0x00, 0x00]
  assert_eq(
    decode_header(bad),
    Err("uatcp: message size is outside the UA-TCP range"),
  )
}

///|
test "ERR roundtrip preserves status and UTF-8 reason" {
  let value : ErrorMessage = {
    error: 0x8080_0000L,
    reason: "连接参数无效",
  }
  let encoded = encode_error(value)
  assert_eq(encoded[0], 0x45)
  assert_eq(encoded[1], 0x52)
  assert_eq(encoded[2], 0x52)
  assert_eq(decode_error(encoded), Ok(value))
}

///|
test "ERR rejects trailing bytes" {
  let value : ErrorMessage = { error: 0x8000_0000L, reason: "bad", }
  let encoded = encode_error(value)
  encoded.push(0)
  assert_eq(
    decode_error(encoded),
    Err("uatcp: ERR size does not match the frame length"),
  )
}
