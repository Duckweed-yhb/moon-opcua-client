///|
/// Scalar Variant values required by the initial Read client.
#derive(Eq, Debug)
pub enum Variant {
  Null
  Boolean(Bool)
  Int32(Int32)
  UInt32(Int64)
  Double(Double)
  String(String)
}

///|
/// Encode one scalar OPC UA Variant, including its type encoding byte.
pub fn encode_variant(value : Variant) -> Array[Int32] {
  let out : Array[Int32] = []
  match value {
    Variant::Null => out.push(0)
    Variant::Boolean(value) => {
      out.push(1)
      out.push(if value { 1 } else { 0 })
    }
    Variant::Int32(value) => {
      out.push(6)
      push_u32(out, value.reinterpret_as_uint().to_int64())
    }
    Variant::UInt32(value) => {
      if value < 0L || value > 0xFFFF_FFFFL {
        abort("uabinary: UInt32 Variant is outside its wire range")
      }
      out.push(7)
      push_u32(out, value)
    }
    Variant::Double(value) => {
      out.push(11)
      push_u64(out, value.reinterpret_as_uint64())
    }
    Variant::String(value) => {
      out.push(12)
      let encoded = @uatcp.utf8_encode(value)
      push_u32(out, encoded.length().to_int64())
      out.append(encoded)
    }
  }
  out
}

///|
/// Decode one scalar Variant and return the next position.
pub fn decode_variant(
  data : Array[Int32],
  start : Int32,
) -> Result[(Variant, Int32), String] {
  if start < 0 || start >= data.length() {
    return Err("uabinary: truncated Variant encoding byte")
  }
  let encoding = data[start]
  // Array and dimensions flags are deliberately outside the first milestone.
  if (encoding & 0xC0) != 0 {
    return Err("uabinary: array or matrix Variant is not implemented")
  }
  let type_id = encoding & 0x3F
  if type_id == 0 {
    Ok((Variant::Null, start + 1))
  } else if type_id == 1 {
    if start + 2 > data.length() {
      Err("uabinary: truncated Boolean Variant")
    } else if data[start + 1] == 0 {
      Ok((Variant::Boolean(false), start + 2))
    } else if data[start + 1] == 1 {
      Ok((Variant::Boolean(true), start + 2))
    } else {
      Err("uabinary: Boolean Variant must be encoded as 0 or 1")
    }
  } else if type_id == 6 || type_id == 7 {
    match @uatcp.read_u32_le(data, start + 1) {
      Err(e) => Err(e)
      Ok((bits, next)) =>
        if type_id == 6 {
          Ok((Variant::Int32(bits.to_uint().reinterpret_as_int()), next))
        } else {
          Ok((Variant::UInt32(bits), next))
        }
    }
  } else if type_id == 11 {
    match read_u64(data, start + 1) {
      Err(e) => Err(e)
      Ok((bits, next)) =>
        Ok((Variant::Double(bits.reinterpret_as_double()), next))
    }
  } else if type_id == 12 {
    match @uatcp.read_string(data, start + 1) {
      Err(e) => Err(e)
      Ok((value, next)) => Ok((Variant::String(value), next))
    }
  } else {
    Err("uabinary: unsupported scalar Variant type " + type_id.to_string())
  }
}

///|
/// A focused DataValue representation for Read responses.
#derive(Eq, Debug)
pub(all) struct DataValue {
  value : Variant?
  status_code : Int64?
}

///|
/// Encode Value and StatusCode fields. Timestamp and picosecond fields are
/// rejected by design until DateTime support is added.
pub fn encode_data_value(value : DataValue) -> Array[Int32] {
  let out : Array[Int32] = []
  let mut mask = 0
  if value.value is Some(_) {
    mask = mask | 0x01
  }
  if value.status_code is Some(_) {
    mask = mask | 0x02
  }
  out.push(mask)
  match value.value {
    Some(item) => out.append(encode_variant(item))
    None => ()
  }
  match value.status_code {
    Some(code) => push_u32(out, code)
    None => ()
  }
  out
}

///|
/// Decode a DataValue containing Value and optional StatusCode.
pub fn decode_data_value(
  data : Array[Int32],
  start : Int32,
) -> Result[(DataValue, Int32), String] {
  if start < 0 || start >= data.length() {
    return Err("uabinary: truncated DataValue encoding mask")
  }
  let mask = data[start]
  if (mask & 0xFC) != 0 {
    return Err("uabinary: timestamped DataValue is not implemented")
  }
  let mut next = start + 1
  let value : Variant? = if (mask & 0x01) != 0 {
    match decode_variant(data, next) {
      Err(e) => return Err(e)
      Ok((item, end)) => {
        next = end
        Some(item)
      }
    }
  } else {
    None
  }
  let status_code : Int64? = if (mask & 0x02) != 0 {
    match @uatcp.read_u32_le(data, next) {
      Err(e) => return Err(e)
      Ok((code, end)) => {
        next = end
        Some(code)
      }
    }
  } else {
    None
  }
  Ok(({ value, status_code, }, next))
}

///|
fn push_u32(out : Array[Int32], value : Int64) -> Unit {
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_u64(out : Array[Int32], value : UInt64) -> Unit {
  for shift in [0, 8, 16, 24, 32, 40, 48, 56] {
    out.push(((value >> shift) & 0xFFUL).to_int())
  }
}

///|
fn read_u64(
  data : Array[Int32],
  start : Int32,
) -> Result[(UInt64, Int32), String] {
  if start < 0 || start + 8 > data.length() {
    return Err("uabinary: truncated UInt64")
  }
  let mut value = 0UL
  for i in 0..<8 {
    value = value | (data[start + i].to_uint64() << (i * 8))
  }
  Ok((value, start + 8))
}

///|
test "scalar Variant forms roundtrip" {
  let values = [
    Variant::Null,
    Variant::Boolean(true),
    Variant::Int32(-42),
    Variant::UInt32(4_000_000_000L),
    Variant::Double(230.5),
    Variant::String("设备温度"),
  ]
  for value in values {
    let encoded = encode_variant(value)
    assert_eq(decode_variant(encoded, 0), Ok((value, encoded.length())))
  }
}

///|
test "DataValue preserves value and bad status code" {
  let value : DataValue = {
    value: Some(Variant::Double(12.75)),
    status_code: Some(0x8034_0000L),
  }
  let encoded = encode_data_value(value)
  assert_eq(encoded[0], 0x03)
  assert_eq(decode_data_value(encoded, 0), Ok((value, encoded.length())))
}

///|
test "unsupported Variant and DataValue flags fail explicitly" {
  assert_eq(
    decode_variant([0x8B], 0),
    Err("uabinary: array or matrix Variant is not implemented"),
  )
  assert_eq(
    decode_data_value([0x04], 0),
    Err("uabinary: timestamped DataValue is not implemented"),
  )
}
