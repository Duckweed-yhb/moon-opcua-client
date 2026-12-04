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
  let upstream = match value {
    NodeId::Numeric(namespace_index~, identifier~) =>
      @moonua.NodeId::numeric(
        namespace_index.reinterpret_as_uint().to_uint16(),
        identifier.to_uint(),
      )
    NodeId::String(namespace_index~, identifier~) =>
      @moonua.NodeId::string(
        namespace_index.reinterpret_as_uint().to_uint16(),
        identifier,
      )
  }
  let writer = @moonua.UaWriter::new()
  writer.write_node_id(upstream) catch {
    _ => abort("uabinary: MoonUA rejected a validated NodeId")
  }
  let encoded = bytes_to_wire(writer.to_bytes())
  // moonua 0.3.0 emits an extra zero namespace byte for TwoByte NodeIds.
  // Normalize it here to OPC UA Part 6: mask + UInt8 identifier.
  if encoded.length() == 3 && encoded[0] == 0 && encoded[1] == 0 {
    [encoded[0], encoded[2]]
  } else {
    encoded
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
  if mask < 0 || mask > 3 {
    return Err("uabinary: unsupported NodeId encoding mask " + mask.to_string())
  }
  let source = if mask == 0 && start + 2 <= data.length() {
    // Compensate for moonua 0.3.0's symmetric TwoByte decoder quirk.
    Bytes::from_array([b'\x00', b'\x00', data[start + 1].to_byte()])
  } else {
    wire_to_bytes(data, start)
  }
  let reader = @moonua.UaReader::from_bytes(source)
  let decoded = reader.read_node_id() catch {
    _ => return Err("uabinary: malformed NodeId")
  }
  let value = match decoded.identifier {
    @moonua.NodeIdIdentifier::Numeric(identifier) =>
      NodeId::Numeric(
        namespace_index=decoded.namespace_index.to_int(),
        identifier=identifier.to_int64(),
      )
    @moonua.NodeIdIdentifier::String(identifier) =>
      NodeId::String(
        namespace_index=decoded.namespace_index.to_int(),
        identifier~,
      )
    _ => return Err("uabinary: unsupported NodeId form")
  }
  let consumed = if mask == 0 { 2 } else { reader.position() }
  Ok((value, start + consumed))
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
    Err("uabinary: unsupported NodeId encoding mask 5"),
  )
}
