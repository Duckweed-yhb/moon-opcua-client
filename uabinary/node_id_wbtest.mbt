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
