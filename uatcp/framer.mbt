///| Incremental UA-TCP stream framer with explicit resource limits.

///|
/// TCP may split one UA message across reads or combine several messages into
/// one read. `Framer` retains only the trailing incomplete frame and returns
/// every complete frame in arrival order.
pub struct Framer {
  buffer : Array[Int32]
  max_frame_size : Int32
  max_buffer_size : Int32
}

///|
/// Create a framer. Limits include the 8-byte UA-TCP header.
pub fn Framer::new(
  max_frame_size : Int32,
  max_buffer_size : Int32,
) -> Result[Framer, String] {
  if max_frame_size < 8 {
    return Err("uatcp: maximum frame size must be at least 8")
  }
  if max_buffer_size < max_frame_size {
    return Err("uatcp: maximum buffer size must cover one maximum frame")
  }
  Ok({ buffer: [], max_frame_size, max_buffer_size, })
}

///|
/// Number of bytes retained for an incomplete frame.
pub fn Framer::buffered_bytes(self : Framer) -> Int32 {
  self.buffer.length()
}

///|
/// Discard an incomplete frame after a transport reset.
pub fn Framer::reset(self : Framer) -> Unit {
  self.buffer.clear()
}

///|
/// Feed one TCP read and return zero or more complete UA-TCP frames.
pub fn Framer::feed(
  self : Framer,
  incoming : Array[Int32],
) -> Result[Array[Array[Int32]], String] {
  if self.buffer.length() + incoming.length() > self.max_buffer_size {
    self.buffer.clear()
    return Err("uatcp: receive buffer limit exceeded")
  }
  for b in incoming {
    if b < 0 || b > 0xFF {
      self.buffer.clear()
      return Err("uatcp: input contains a non-byte value")
    }
    self.buffer.push(b)
  }
  let frames : Array[Array[Int32]] = []
  let mut offset = 0
  while self.buffer.length() - offset >= 8 {
    let header_data : Array[Int32] = []
    for i in 0..<8 {
      header_data.push(self.buffer[offset + i])
    }
    let header = match decode_header(header_data) {
      Err(e) => {
        self.buffer.clear()
        return Err(e)
      }
      Ok(value) => value
    }
    if header.message_size > self.max_frame_size.to_int64() {
      self.buffer.clear()
      return Err("uatcp: declared frame size exceeds configured maximum")
    }
    let frame_size = header.message_size.to_int()
    if offset + frame_size > self.buffer.length() {
      break
    }
    let frame : Array[Int32] = []
    for i in 0..<frame_size {
      frame.push(self.buffer[offset + i])
    }
    frames.push(frame)
    offset = offset + frame_size
  }
  if offset > 0 {
    let remainder : Array[Int32] = []
    for i in offset..<self.buffer.length() {
      remainder.push(self.buffer[i])
    }
    self.buffer.clear()
    self.buffer.append(remainder)
  }
  Ok(frames)
}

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
