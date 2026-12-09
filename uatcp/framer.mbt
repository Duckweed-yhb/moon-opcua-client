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
