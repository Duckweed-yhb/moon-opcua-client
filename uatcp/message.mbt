///|
/// The common 8-byte UA-TCP message header.
#derive(Eq, Debug)
pub(all) struct MessageHeader {
  message_type : String
  chunk_type : Int32
  message_size : Int64
}

///|
/// Construct and validate a UA-TCP message header.
pub fn MessageHeader::new(
  message_type : String,
  chunk_type : Int32,
  message_size : Int64,
) -> Result[MessageHeader, String] {
  if !is_message_type(message_type) {
    return Err("uatcp: unsupported message type " + message_type)
  }
  if chunk_type != 0x46 && chunk_type != 0x43 && chunk_type != 0x41 {
    return Err("uatcp: chunk type must be F, C, or A")
  }
  if message_size < 8L || message_size > 0xFFFF_FFFFL {
    return Err("uatcp: message size is outside the UA-TCP range")
  }
  Ok({ message_type, chunk_type, message_size, })
}

///|
fn is_message_type(value : String) -> Bool {
  value == "HEL" ||
  value == "ACK" ||
  value == "ERR" ||
  value == "RHE" ||
  value == "OPN" ||
  value == "CLO" ||
  value == "MSG"
}

///|
/// Encode the common header.
pub fn encode_header(header : MessageHeader) -> Array[Int32] {
  let out = ByteWriter::new()
  out.append(utf8_encode(header.message_type))
  out.push_u8(header.chunk_type)
  out.push_u32_le(header.message_size)
  out.finish()
}

///|
/// Decode and validate the common header.
pub fn decode_header(data : Array[Int32]) -> Result[MessageHeader, String] {
  if data.length() < 8 {
    return Err("uatcp: truncated message header")
  }
  match utf8_decode(data, 0, 3) {
    Err(e) => Err(e)
    Ok(message_type) =>
      match read_u32_le(data, 4) {
        Err(e) => Err(e)
        Ok((message_size, _)) =>
          MessageHeader::new(message_type, data[3], message_size)
      }
  }
}

///|
/// UA-TCP Hello body (Part 6, transport protocol).
#derive(Eq, Debug)
pub(all) struct Hello {
  protocol_version : Int64
  receive_buffer_size : Int64
  send_buffer_size : Int64
  max_message_size : Int64
  max_chunk_count : Int64
  endpoint_url : String
}

///|
/// Encode a complete final `HEL` message.
pub fn encode_hello(hello : Hello) -> Array[Int32] {
  let body = ByteWriter::new()
  body.push_u32_le(hello.protocol_version)
  body.push_u32_le(hello.receive_buffer_size)
  body.push_u32_le(hello.send_buffer_size)
  body.push_u32_le(hello.max_message_size)
  body.push_u32_le(hello.max_chunk_count)
  body.push_string(hello.endpoint_url)
  let body_bytes = body.finish()
  let header = match
    MessageHeader::new("HEL", 0x46, body_bytes.length().to_int64() + 8L) {
    Ok(value) => value
    Err(e) => abort(e)
  }
  let frame = ByteWriter::new()
  frame.append(encode_header(header))
  frame.append(body_bytes)
  frame.finish()
}

///|
/// Decode one complete final `HEL` message.
pub fn decode_hello(data : Array[Int32]) -> Result[Hello, String] {
  match decode_header(data) {
    Err(e) => Err(e)
    Ok(header) => {
      if header.message_type != "HEL" || header.chunk_type != 0x46 {
        return Err("uatcp: expected a final HEL message")
      }
      if header.message_size != data.length().to_int64() {
        return Err("uatcp: HEL size does not match the frame length")
      }
      match read_five_u32(data, 8) {
        Err(e) => Err(e)
        Ok((a, b, c, d, e, next)) =>
          match read_string(data, next) {
            Err(reason) => Err(reason)
            Ok((endpoint_url, end)) => {
              if end != data.length() {
                return Err("uatcp: trailing bytes after HEL body")
              }
              Ok({
                protocol_version: a,
                receive_buffer_size: b,
                send_buffer_size: c,
                max_message_size: d,
                max_chunk_count: e,
                endpoint_url,
              })
            }
          }
      }
    }
  }
}

///|
/// UA-TCP Acknowledge body.
#derive(Eq, Debug)
pub(all) struct Acknowledge {
  protocol_version : Int64
  receive_buffer_size : Int64
  send_buffer_size : Int64
  max_message_size : Int64
  max_chunk_count : Int64
}

///|
/// Encode a complete final `ACK` message.
pub fn encode_acknowledge(value : Acknowledge) -> Array[Int32] {
  let body = ByteWriter::new()
  body.push_u32_le(value.protocol_version)
  body.push_u32_le(value.receive_buffer_size)
  body.push_u32_le(value.send_buffer_size)
  body.push_u32_le(value.max_message_size)
  body.push_u32_le(value.max_chunk_count)
  let header = match MessageHeader::new("ACK", 0x46, 28L) {
    Ok(h) => h
    Err(e) => abort(e)
  }
  let frame = ByteWriter::new()
  frame.append(encode_header(header))
  frame.append(body.finish())
  frame.finish()
}

///|
/// Decode one complete final `ACK` message.
pub fn decode_acknowledge(data : Array[Int32]) -> Result[Acknowledge, String] {
  match decode_header(data) {
    Err(e) => Err(e)
    Ok(header) => {
      if header.message_type != "ACK" || header.chunk_type != 0x46 {
        return Err("uatcp: expected a final ACK message")
      }
      if header.message_size != 28L || data.length() != 28 {
        return Err("uatcp: ACK must contain exactly 28 bytes")
      }
      match read_five_u32(data, 8) {
        Err(e) => Err(e)
        Ok((a, b, c, d, e, _)) =>
          Ok({
            protocol_version: a,
            receive_buffer_size: b,
            send_buffer_size: c,
            max_message_size: d,
            max_chunk_count: e,
          })
      }
    }
  }
}

///|
/// A UA-TCP Error message returned before or during channel establishment.
#derive(Eq, Debug)
pub(all) struct ErrorMessage {
  error : Int64
  reason : String
}

///|
/// Encode a complete final `ERR` message.
pub fn encode_error(value : ErrorMessage) -> Array[Int32] {
  let body = ByteWriter::new()
  body.push_u32_le(value.error)
  body.push_string(value.reason)
  let body_bytes = body.finish()
  let header = match
    MessageHeader::new("ERR", 0x46, body_bytes.length().to_int64() + 8L) {
    Ok(h) => h
    Err(e) => abort(e)
  }
  let frame = ByteWriter::new()
  frame.append(encode_header(header))
  frame.append(body_bytes)
  frame.finish()
}

///|
/// Decode one complete final `ERR` message.
pub fn decode_error(data : Array[Int32]) -> Result[ErrorMessage, String] {
  match decode_header(data) {
    Err(e) => Err(e)
    Ok(header) => {
      if header.message_type != "ERR" || header.chunk_type != 0x46 {
        return Err("uatcp: expected a final ERR message")
      }
      if header.message_size != data.length().to_int64() {
        return Err("uatcp: ERR size does not match the frame length")
      }
      match read_u32_le(data, 8) {
        Err(e) => Err(e)
        Ok((error, next)) =>
          match read_string(data, next) {
            Err(e) => Err(e)
            Ok((reason, end)) => {
              if end != data.length() {
                return Err("uatcp: trailing bytes after ERR body")
              }
              Ok({ error, reason, })
            }
          }
      }
    }
  }
}

///|
/// Extract all complete frames and retain a trailing partial frame.
pub fn split_complete_frames(
  data : Array[Int32],
) -> Result[(Array[Array[Int32]], Array[Int32]), String] {
  let frames : Array[Array[Int32]] = []
  let mut offset = 0
  while data.length() - offset >= 8 {
    let header_bytes : Array[Int32] = []
    for i in 0..<8 {
      header_bytes.push(data[offset + i])
    }
    let header = match decode_header(header_bytes) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if header.message_size > 0x7FFF_FFFFL {
      return Err("uatcp: frame is too large for this runtime")
    }
    let size = header.message_size.to_int()
    if offset + size > data.length() {
      break
    }
    let frame : Array[Int32] = []
    for i in 0..<size {
      frame.push(data[offset + i])
    }
    frames.push(frame)
    offset = offset + size
  }
  let remainder : Array[Int32] = []
  for i in offset..<data.length() {
    remainder.push(data[i])
  }
  Ok((frames, remainder))
}

///|
fn read_five_u32(
  data : Array[Int32],
  start : Int32,
) -> Result[(Int64, Int64, Int64, Int64, Int64, Int32), String] {
  match read_u32_le(data, start) {
    Err(e) => Err(e)
    Ok((a, p1)) =>
      match read_u32_le(data, p1) {
        Err(e) => Err(e)
        Ok((b, p2)) =>
          match read_u32_le(data, p2) {
            Err(e) => Err(e)
            Ok((c, p3)) =>
              match read_u32_le(data, p3) {
                Err(e) => Err(e)
                Ok((d, p4)) =>
                  match read_u32_le(data, p4) {
                    Err(e) => Err(e)
                    Ok((e, p5)) => Ok((a, b, c, d, e, p5))
                  }
              }
          }
      }
  }
}
