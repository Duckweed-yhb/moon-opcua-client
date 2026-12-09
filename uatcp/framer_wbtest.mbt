///|
test "incremental framer emits only complete frames" {
  let ack : Acknowledge = {
    protocol_version: 0L,
    receive_buffer_size: 8192L,
    send_buffer_size: 8192L,
    max_message_size: 0L,
    max_chunk_count: 0L,
  }
  let frame = encode_acknowledge(ack)
  let framer = Framer::new(1024, 2048).unwrap()
  let first : Array[Int32] = []
  for i in 0..<10 {
    first.push(frame[i])
  }
  assert_eq(framer.feed(first).unwrap().length(), 0)
  assert_eq(framer.buffered_bytes(), 10)
  let rest : Array[Int32] = []
  for i in 10..<frame.length() {
    rest.push(frame[i])
  }
  rest.append(frame)
  let frames = framer.feed(rest).unwrap()
  assert_eq(frames.length(), 2)
  assert_eq(frames[0], frame)
  assert_eq(frames[1], frame)
  assert_eq(framer.buffered_bytes(), 0)
}

///|
test "framer rejects a header below the minimum frame size" {
  let framer = Framer::new(32, 64).unwrap()
  // MSG chunk F with a declared size of 7 (below the 8-byte header minimum).
  let too_small = [0x4D, 0x53, 0x47, 0x46, 0x07, 0x00, 0x00, 0x00]
  assert_eq(
    framer.feed(too_small),
    Err("uatcp: message size is outside the UA-TCP range"),
  )
  assert_eq(framer.buffered_bytes(), 0)
}

///|
test "framer rejects an unknown message type" {
  let framer = Framer::new(32, 64).unwrap()
  let unknown = [0x58, 0x58, 0x58, 0x46, 0x10, 0x00, 0x00, 0x00]
  assert_true(framer.feed(unknown) is Err(_))
  assert_eq(framer.buffered_bytes(), 0)
}

///|
test "framer enforces declared frame and buffer limits" {
  let framer = Framer::new(32, 64).unwrap()
  let oversized = [0x4D, 0x53, 0x47, 0x46, 0x40, 0x00, 0x00, 0x00]
  assert_eq(
    framer.feed(oversized),
    Err("uatcp: declared frame size exceeds configured maximum"),
  )
  assert_eq(framer.buffered_bytes(), 0)
  let large : Array[Int32] = []
  for _ in 0..<65 {
    large.push(0)
  }
  assert_eq(framer.feed(large), Err("uatcp: receive buffer limit exceeded"))
}
