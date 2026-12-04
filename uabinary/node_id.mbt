///|
/// NodeId forms required by the initial Browse and Read client.
#derive(Eq, Debug)
pub enum NodeId {
  Numeric(namespace_index~ : Int32, identifier~ : Int64)
  String(namespace_index~ : Int32, identifier~ : String)
}

///|
/// Construct a numeric NodeId with range validation.
pub fn numeric_node_id(
  namespace_index : Int32,
  identifier : Int64,
) -> Result[NodeId, String] {
  if namespace_index < 0 || namespace_index > 0xFFFF {
    return Err("uabinary: namespace index is outside UInt16")
  }
  if identifier < 0L || identifier > 0xFFFF_FFFFL {
    return Err("uabinary: numeric NodeId identifier is outside UInt32")
  }
  Ok(NodeId::Numeric(namespace_index~, identifier~))
}

///|
/// Construct a string NodeId with range validation.
pub fn string_node_id(
  namespace_index : Int32,
  identifier : String,
) -> Result[NodeId, String] {
  if namespace_index < 0 || namespace_index > 0xFFFF {
    return Err("uabinary: namespace index is outside UInt16")
  }
  Ok(NodeId::String(namespace_index~, identifier~))
}

///|
/// Encode a NodeId using the smallest standard numeric representation.
pub fn encode_node_id(value : NodeId) -> Array[Int32] {
  let out : Array[Int32] = []
  match value {
    NodeId::Numeric(namespace_index~, identifier~) =>
      if namespace_index == 0 && identifier <= 0xFFL {
        out.push(0x00)
        out.push(identifier.to_int())
      } else if namespace_index <= 0xFF && identifier <= 0xFFFFL {
        out.push(0x01)
        out.push(namespace_index)
        push_u16_le(out, identifier.to_int())
      } else {
        out.push(0x02)
        push_u16_le(out, namespace_index)
        push_u32_le(out, identifier)
      }
    NodeId::String(namespace_index~, identifier~) => {
      out.push(0x03)
      push_u16_le(out, namespace_index)
      let encoded = @uatcp.utf8_encode(identifier)
      push_u32_le(out, encoded.length().to_int64())
      out.append(encoded)
    }
  }
  out
}

///|
/// Decode one NodeId and return the position immediately after it.
pub fn decode_node_id(
  data : Array[Int32],
  start : Int32,
) -> Result[(NodeId, Int32), String] {
  if start < 0 || start >= data.length() {
    return Err("uabinary: truncated NodeId encoding mask")
  }
  let mask = data[start]
  if mask == 0x00 {
    if start + 2 > data.length() {
      return Err("uabinary: truncated TwoByte NodeId")
    }
    Ok(
      (
        NodeId::Numeric(
          namespace_index=0,
          identifier=data[start + 1].to_int64(),
        ),
        start + 2,
      ),
    )
  } else if mask == 0x01 {
    if start + 4 > data.length() {
      return Err("uabinary: truncated FourByte NodeId")
    }
    let namespace_index = data[start + 1]
    let identifier = data[start + 2] | (data[start + 3] << 8)
    Ok(
      (
        NodeId::Numeric(namespace_index~, identifier=identifier.to_int64()),
        start + 4,
      ),
    )
  } else if mask == 0x02 {
    match read_u16_le(data, start + 1) {
      Err(e) => Err(e)
      Ok((namespace_index, next)) =>
        match @uatcp.read_u32_le(data, next) {
          Err(e) => Err(e)
          Ok((identifier, end)) =>
            Ok((NodeId::Numeric(namespace_index~, identifier~), end))
        }
    }
  } else if mask == 0x03 {
    match read_u16_le(data, start + 1) {
      Err(e) => Err(e)
      Ok((namespace_index, next)) =>
        match @uatcp.read_string(data, next) {
          Err(e) => Err(e)
          Ok((identifier, end)) =>
            Ok((NodeId::String(namespace_index~, identifier~), end))
        }
    }
  } else {
    Err("uabinary: unsupported NodeId encoding mask " + mask.to_string())
  }
}

///|
fn push_u16_le(out : Array[Int32], value : Int32) -> Unit {
  out.push(value & 0xFF)
  out.push((value >> 8) & 0xFF)
}

///|
fn push_u32_le(out : Array[Int32], value : Int64) -> Unit {
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn read_u16_le(
  data : Array[Int32],
  start : Int32,
) -> Result[(Int32, Int32), String] {
  if start < 0 || start + 2 > data.length() {
    Err("uabinary: truncated UInt16")
  } else {
    Ok((data[start] | (data[start + 1] << 8), start + 2))
  }
}

///|
test "numeric NodeId selects compact encodings" {
  let two = numeric_node_id(0, 85L).unwrap()
  assert_eq(encode_node_id(two), [0x00, 0x55])
  assert_eq(decode_node_id([0x00, 0x55], 0), Ok((two, 2)))
  let four = numeric_node_id(2, 500L).unwrap()
  assert_eq(encode_node_id(four), [0x01, 0x02, 0xF4, 0x01])
  assert_eq(decode_node_id(encode_node_id(four), 0), Ok((four, 4)))
  let full = numeric_node_id(300, 70000L).unwrap()
  assert_eq(decode_node_id(encode_node_id(full), 0), Ok((full, 7)))
}

///|
test "string NodeId roundtrips UTF-8 identifiers" {
  let value = string_node_id(4, "设备/温度").unwrap()
  let encoded = encode_node_id(value)
  assert_eq(encoded[0], 0x03)
  assert_eq(decode_node_id(encoded, 0), Ok((value, encoded.length())))
}

///|
test "NodeId constructors and decoder reject invalid ranges" {
  assert_eq(
    numeric_node_id(65536, 1L),
    Err("uabinary: namespace index is outside UInt16"),
  )
  assert_eq(
    numeric_node_id(0, 0x1_0000_0000L),
    Err("uabinary: numeric NodeId identifier is outside UInt32"),
  )
  assert_eq(
    decode_node_id([0x05], 0),
    Err("uabinary: unsupported NodeId encoding mask 5"),
  )
}
