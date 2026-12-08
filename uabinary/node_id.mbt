///|
/// NodeId forms required by the initial Browse and Read client.
#derive(Eq, Debug)
pub enum NodeId {
  Numeric(namespace_index~ : Int32, identifier~ : Int64)
  String(namespace_index~ : Int32, identifier~ : String)
  Guid(namespace_index~ : Int32, identifier~ : Bytes)
  ByteString(namespace_index~ : Int32, identifier~ : Bytes)
}

///|
/// ExpandedNodeId used by Browse reference descriptions. Namespace URI and
/// server index are optional additions to the embedded NodeId.
#derive(Eq, Debug)
pub(all) struct ExpandedNodeId {
  node_id : NodeId
  namespace_uri : String?
  server_index : Int64?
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
  match value {
    NodeId::Numeric(namespace_index~, identifier~) =>
      if namespace_index == 0 && identifier <= 0xFFL {
        [0, identifier.to_int()]
      } else if namespace_index <= 0xFF && identifier <= 0xFFFFL {
        [
          1,
          namespace_index,
          (identifier & 0xFFL).to_int(),
          ((identifier >> 8) & 0xFFL).to_int(),
        ]
      } else {
        [
          2,
          namespace_index & 0xFF,
          (namespace_index >> 8) & 0xFF,
          (identifier & 0xFFL).to_int(),
          ((identifier >> 8) & 0xFFL).to_int(),
          ((identifier >> 16) & 0xFFL).to_int(),
          ((identifier >> 24) & 0xFFL).to_int(),
        ]
      }
    NodeId::String(namespace_index~, identifier~) => {
      let bytes = @uatcp.utf8_encode(identifier)
      let length = bytes.length()
      let out = [
        3,
        namespace_index & 0xFF,
        (namespace_index >> 8) & 0xFF,
        length & 0xFF,
        (length >> 8) & 0xFF,
        (length >> 16) & 0xFF,
        (length >> 24) & 0xFF,
      ]
      out.append(bytes)
      out
    }
    // Server-assigned session tokens are echoed back verbatim in request headers.
    NodeId::Guid(namespace_index~, identifier~) => {
      let body = identifier.to_array().map(byte => byte.to_int())
      let out = [4, namespace_index & 0xFF, (namespace_index >> 8) & 0xFF]
      out.append(body)
      out
    }
    NodeId::ByteString(namespace_index~, identifier~) => {
      let body = identifier.to_array()
      let out = [5, namespace_index & 0xFF, (namespace_index >> 8) & 0xFF]
      if body.length() == 0 {
        out.append([0xFF, 0xFF, 0xFF, 0xFF])
      } else {
        let length = body.length()
        out.append([
          length & 0xFF,
          (length >> 8) & 0xFF,
          (length >> 16) & 0xFF,
          (length >> 24) & 0xFF,
        ])
        out.append(body.map(byte => byte.to_int()))
      }
      out
    }
  }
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
  if mask < 0 || mask > 5 {
    return Err("uabinary: unsupported NodeId encoding mask " + mask.to_string())
  }
  match mask {
    0 => {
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
    }
    1 => {
      if start + 4 > data.length() {
        return Err("uabinary: truncated FourByte NodeId")
      }
      let identifier = data[start + 2].to_int64() |
        (data[start + 3].to_int64() << 8)
      Ok(
        (
          NodeId::Numeric(namespace_index=data[start + 1], identifier~),
          start + 4,
        ),
      )
    }
    2 => {
      if start + 7 > data.length() {
        return Err("uabinary: truncated Numeric NodeId")
      }
      let namespace_index = data[start + 1] | (data[start + 2] << 8)
      let identifier = data[start + 3].to_int64() |
        (data[start + 4].to_int64() << 8) |
        (data[start + 5].to_int64() << 16) |
        (data[start + 6].to_int64() << 24)
      Ok((NodeId::Numeric(namespace_index~, identifier~), start + 7))
    }
    3 => {
      if start + 3 > data.length() {
        return Err("uabinary: truncated String NodeId namespace")
      }
      let namespace_index = data[start + 1] | (data[start + 2] << 8)
      let (identifier, end) = match @uatcp.read_string(data, start + 3) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      Ok((NodeId::String(namespace_index~, identifier~), end))
    }
    4 => {
      if start + 19 > data.length() {
        return Err("uabinary: truncated Guid NodeId")
      }
      let namespace_index = data[start + 1] | (data[start + 2] << 8)
      let guid_bytes = data[start + 3:start + 19]
      let identifier = Bytes::from_array(
        guid_bytes.map(value => value.to_byte()),
      )
      Ok((NodeId::Guid(namespace_index~, identifier~), start + 19))
    }
    5 => {
      if start + 3 > data.length() {
        return Err("uabinary: truncated ByteString NodeId namespace")
      }
      let namespace_index = data[start + 1] | (data[start + 2] << 8)
      let (length, next) = match @uatcp.read_u32_le(data, start + 3) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      if length == 0xFFFF_FFFFL {
        let identifier = Bytes::from_array([])
        Ok((NodeId::ByteString(namespace_index~, identifier~), next))
      } else if length > 0x7FFF_FFFFL {
        Err("uabinary: invalid ByteString NodeId identifier length")
      } else if next + length.to_int() > data.length() {
        Err("uabinary: truncated ByteString NodeId identifier")
      } else {
        let raw = data[next:next + length.to_int()]
        let identifier = Bytes::from_array(raw.map(value => value.to_byte()))
        Ok(
          (
            NodeId::ByteString(namespace_index~, identifier~),
            next + length.to_int(),
          ),
        )
      }
    }
    _ => abort("unreachable NodeId encoding mask")
  }
}

///|
/// Decode an ExpandedNodeId, including optional namespace URI and server index
/// flags carried in the NodeId encoding byte.
pub fn decode_expanded_node_id(
  data : Array[Int32],
  start : Int32,
) -> Result[(ExpandedNodeId, Int32), String] {
  if start < 0 || start >= data.length() {
    return Err("uabinary: truncated ExpandedNodeId encoding mask")
  }
  let mask = data[start]
  let base_mask = mask & 0x3F
  if base_mask > 3 {
    return Err(
      "uabinary: unsupported ExpandedNodeId encoding mask " +
      base_mask.to_string(),
    )
  }
  let normalized : Array[Int32] = []
  for i in start..<data.length() {
    normalized.push(data[i])
  }
  normalized[0] = base_mask
  let (node_id, used) = match decode_node_id(normalized, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut position = start + used
  let mut namespace_uri : String? = None
  if (mask & 0x80) != 0 {
    let (length, next) = match @uatcp.read_u32_le(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if length == 0xFFFF_FFFFL {
      position = next
    } else if length > 0x7FFF_FFFFL {
      return Err("uabinary: invalid ExpandedNodeId namespace URI length")
    } else {
      let n = length.to_int()
      if next + n > data.length() {
        return Err("uabinary: truncated ExpandedNodeId namespace URI")
      }
      let value = match @uatcp.utf8_decode(data, next, n) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      namespace_uri = Some(value)
      position = next + n
    }
  }
  let mut server_index : Int64? = None
  if (mask & 0x40) != 0 {
    let (value, next) = match @uatcp.read_u32_le(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    server_index = Some(value)
    position = next
  }
  Ok(({ node_id, namespace_uri, server_index, }, position))
}

///|
/// Convert the client's transport representation to MoonBit Bytes.
fn wire_to_bytes(data : Array[Int32], start : Int32) -> Bytes {
  Bytes::from_array(data[start:].map(value => value.to_byte()))
}

///|
/// Convert MoonBit Bytes back to the transport representation.
fn bytes_to_wire(data : Bytes) -> Array[Int32] {
  data.to_array().map(value => value.to_int())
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
    Err("uabinary: truncated ByteString NodeId namespace"),
  )
}

///|
test "Guid and ByteString NodeIds decode server-assigned session tokens" {
  // Guid: mask 4, namespace 1, 16-byte GUID.
  let guid_wire = [
    0x04, 0x01, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A,
    0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10,
  ]
  let (guid, guid_end) = decode_node_id(guid_wire, 0).unwrap()
  assert_eq(guid_end, guid_wire.length())
  let guid_ok = match guid {
    NodeId::Guid(namespace_index~, identifier~) =>
      namespace_index == 1 &&
      bytes_to_wire(identifier) ==
      [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
    _ => false
  }
  assert_eq(guid_ok, true)

  // ByteString: mask 5, namespace 2, length 3, three identifier bytes.
  let byte_wire = [0x05, 0x02, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x02, 0x03]
  let (byte_id, byte_end) = decode_node_id(byte_wire, 0).unwrap()
  assert_eq(byte_end, byte_wire.length())
  let byte_ok = match byte_id {
    NodeId::ByteString(namespace_index~, identifier~) =>
      namespace_index == 2 && bytes_to_wire(identifier) == [1, 2, 3]
    _ => false
  }
  assert_eq(byte_ok, true)

  // Null ByteString identifier decodes to an empty identifier.
  let null_wire = [0x05, 0x02, 0x00, 0xFF, 0xFF, 0xFF, 0xFF]
  let (null_id, null_end) = decode_node_id(null_wire, 0).unwrap()
  assert_eq(null_end, null_wire.length())
  let null_ok = match null_id {
    NodeId::ByteString(namespace_index~, identifier~) =>
      namespace_index == 2 && bytes_to_wire(identifier) == []
    _ => false
  }
  assert_eq(null_ok, true)
}

///|
test "ExpandedNodeId decodes namespace URI and server index flags" {
  // Numeric ns=2;i=500 plus URI "urn:x" and server index 7.
  let wire = [
    0xC1, 0x02, 0xF4, 0x01, 0x05, 0x00, 0x00, 0x00, 0x75, 0x72, 0x6E, 0x3A, 0x78,
    0x07, 0x00, 0x00, 0x00,
  ]
  let decoded = decode_expanded_node_id(wire, 0).unwrap()
  assert_eq(decoded.0, {
    node_id: numeric_node_id(2, 500L).unwrap(),
    namespace_uri: Some("urn:x"),
    server_index: Some(7L),
  })
  assert_eq(decoded.1, wire.length())
}
