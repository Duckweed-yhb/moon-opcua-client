///|
/// Encode a MoonBit string as UTF-8 byte values.
pub fn utf8_encode(s : String) -> Array[Int32] {
  let out : Array[Int32] = []
  for c in s {
    let cp = c.to_int()
    if cp < 0x80 {
      out.push(cp)
    } else if cp < 0x800 {
      out.push(0xC0 | (cp >> 6))
      out.push(0x80 | (cp & 0x3F))
    } else if cp < 0x10000 {
      out.push(0xE0 | (cp >> 12))
      out.push(0x80 | ((cp >> 6) & 0x3F))
      out.push(0x80 | (cp & 0x3F))
    } else {
      out.push(0xF0 | (cp >> 18))
      out.push(0x80 | ((cp >> 12) & 0x3F))
      out.push(0x80 | ((cp >> 6) & 0x3F))
      out.push(0x80 | (cp & 0x3F))
    }
  }
  out
}

///|
/// Decode a strict UTF-8 byte range.
pub fn utf8_decode(
  data : Array[Int32],
  start : Int32,
  len : Int32,
) -> Result[String, String] {
  let end = start + len
  if start < 0 || len < 0 || end > data.length() {
    return Err("uatcp: UTF-8 range is outside the buffer")
  }
  let mut text = ""
  let mut i = start
  while i < end {
    let b0 = data[i]
    let (cp, width) = if b0 < 0x80 {
      (b0, 1)
    } else if (b0 & 0xE0) == 0xC0 && i + 1 < end {
      let b1 = data[i + 1]
      if (b1 & 0xC0) != 0x80 {
        return Err("uatcp: invalid UTF-8 continuation byte")
      }
      (((b0 & 0x1F) << 6) | (b1 & 0x3F), 2)
    } else if (b0 & 0xF0) == 0xE0 && i + 2 < end {
      let b1 = data[i + 1]
      let b2 = data[i + 2]
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 {
        return Err("uatcp: invalid UTF-8 continuation byte")
      }
      (((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F), 3)
    } else if (b0 & 0xF8) == 0xF0 && i + 3 < end {
      let b1 = data[i + 1]
      let b2 = data[i + 2]
      let b3 = data[i + 3]
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80 {
        return Err("uatcp: invalid UTF-8 continuation byte")
      }
      (
        ((b0 & 0x07) << 18) |
        ((b1 & 0x3F) << 12) |
        ((b2 & 0x3F) << 6) |
        (b3 & 0x3F),
        4,
      )
    } else {
      return Err("uatcp: truncated or invalid UTF-8 sequence")
    }
    if (width == 2 && cp < 0x80) ||
      (width == 3 && cp < 0x800) ||
      (width == 4 && cp < 0x10000) ||
      (cp >= 0xD800 && cp <= 0xDFFF) ||
      cp > 0x10FFFF {
      return Err("uatcp: non-canonical UTF-8 sequence")
    }
    text = text + Int32::unsafe_to_char(cp).to_string()
    i = i + width
  }
  Ok(text)
}

///|
/// Mutable byte accumulator used only inside pure encoders.
priv struct ByteWriter {
  bytes : Array[Int32]
}

///|
fn ByteWriter::new() -> ByteWriter {
  { bytes: [], }
}

///|
fn ByteWriter::push_u8(self : ByteWriter, value : Int32) -> Unit {
  if value < 0 || value > 0xFF {
    abort("uatcp: byte value is outside 0..255")
  }
  self.bytes.push(value)
}

///|
/// UA Binary unsigned 32-bit value, encoded little-endian.
fn ByteWriter::push_u32_le(self : ByteWriter, value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("uatcp: UInt32 value is outside its wire range")
  }
  self.bytes.push((value & 0xFFL).to_int())
  self.bytes.push(((value >> 8) & 0xFFL).to_int())
  self.bytes.push(((value >> 16) & 0xFFL).to_int())
  self.bytes.push(((value >> 24) & 0xFFL).to_int())
}

///|
/// UA Binary Int32 value, encoded little-endian.
fn ByteWriter::push_i32_le(self : ByteWriter, value : Int32) -> Unit {
  let bits = value.reinterpret_as_uint().to_int64()
  self.bytes.push((bits & 0xFFL).to_int())
  self.bytes.push(((bits >> 8) & 0xFFL).to_int())
  self.bytes.push(((bits >> 16) & 0xFFL).to_int())
  self.bytes.push(((bits >> 24) & 0xFFL).to_int())
}

///|
/// UA Binary String: signed byte length followed by UTF-8 bytes.
fn ByteWriter::push_string(self : ByteWriter, value : String) -> Unit {
  let encoded = utf8_encode(value)
  self.push_i32_le(encoded.length())
  for b in encoded {
    self.bytes.push(b)
  }
}

///|
fn ByteWriter::append(self : ByteWriter, data : Array[Int32]) -> Unit {
  for b in data {
    self.push_u8(b)
  }
}

///|
fn ByteWriter::finish(self : ByteWriter) -> Array[Int32] {
  self.bytes
}

///|
/// Read a little-endian UInt32 into Int64 so the full wire range is preserved.
pub fn read_u32_le(
  data : Array[Int32],
  start : Int32,
) -> Result[(Int64, Int32), String] {
  if start < 0 || start + 4 > data.length() {
    return Err("uatcp: truncated UInt32")
  }
  for i in start..<(start + 4) {
    if data[i] < 0 || data[i] > 0xFF {
      return Err("uatcp: buffer contains a non-byte value")
    }
  }
  let value = data[start].to_int64() |
    (data[start + 1].to_int64() << 8) |
    (data[start + 2].to_int64() << 16) |
    (data[start + 3].to_int64() << 24)
  Ok((value, start + 4))
}

///|
/// Read a non-negative UA Binary String.
pub fn read_string(
  data : Array[Int32],
  start : Int32,
) -> Result[(String, Int32), String] {
  match read_u32_le(data, start) {
    Err(e) => Err(e)
    Ok((length, next)) => {
      if length > 0x7FFF_FFFFL {
        return Err("uatcp: null or negative String is not valid in this field")
      }
      let n = length.to_int()
      if next + n > data.length() {
        return Err("uatcp: String exceeds the remaining buffer")
      }
      match utf8_decode(data, next, n) {
        Err(e) => Err(e)
        Ok(value) => Ok((value, next + n))
      }
    }
  }
}
