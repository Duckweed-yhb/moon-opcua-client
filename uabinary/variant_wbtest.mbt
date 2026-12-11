///|
test "scalar Variant forms roundtrip" {
  let values = [
    Variant::Null,
    Variant::Boolean(true),
    Variant::SByte(-128),
    Variant::Byte(255),
    Variant::Int16(-32768),
    Variant::UInt16(65535),
    Variant::Int32(-42),
    Variant::UInt32(4_000_000_000L),
    Variant::Int64(-9_000_000_000L),
    Variant::UInt64(18_000_000_000UL),
    Variant::Float(1.5F),
    Variant::Double(230.5),
    Variant::String("设备温度"),
    Variant::NullString,
    Variant::DateTime(133_801_632_000_000_000L),
    Variant::Guid([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]),
    Variant::ByteString(Some([0, 127, 255])),
    Variant::ByteString(None),
    Variant::XmlElement(Some("<value>42</value>")),
    Variant::NodeId(numeric_node_id(2, 42).unwrap()),
    Variant::ExpandedNodeId({
      node_id: string_node_id(2, "sensor").unwrap(),
      namespace_uri: None,
      server_index: None,
    }),
    Variant::StatusCode(0x8034_0000L),
    Variant::QualifiedName({ namespace_index: 2, name: "Temperature", }),
    Variant::LocalizedText({ locale: Some("zh-CN"), text: Some("温度"), }),
    Variant::ExtensionObject({
      type_id: numeric_node_id(0, 0).unwrap(),
      body: VariantExtensionBody::NoBody,
    }),
  ]
  for value in values {
    let encoded = encode_variant(value)
    assert_eq(decode_variant(encoded, 0), Ok((value, encoded.length())))
  }
}

///|
test "Float arrays and matrices roundtrip" {
  let array = array_variant([
    Variant::Float(1.25F),
    Variant::Float(2.5F),
    Variant::Float(3.75F),
  ])
  match array {
    Ok(value) => {
      let encoded = encode_variant(value)
      assert_eq(decode_variant(encoded, 0), Ok((value, encoded.length())))
    }
    Err(error) => fail(error)
  }

  let matrix = matrix_variant(
    [
      Variant::Double(1.0),
      Variant::Double(2.0),
      Variant::Double(3.0),
      Variant::Double(4.0),
    ],
    [2, 2],
  )
  match matrix {
    Ok(value) => {
      let encoded = encode_variant(value)
      assert_eq(decode_variant(encoded, 0), Ok((value, encoded.length())))
    }
    Err(error) => fail(error)
  }
}

///|
test "empty arrays retain an explicit element type" {
  let value = empty_array_variant(10)
  match value {
    Ok(value) => {
      let encoded = encode_variant(value)
      assert_eq(encoded, [0x8A, 0, 0, 0, 0])
      assert_eq(decode_variant(encoded, 0), Ok((value, encoded.length())))
    }
    Err(error) => fail(error)
  }
}

///|
test "Variant arrays reject mixed values and invalid matrix dimensions" {
  assert_eq(
    array_variant([Variant::Float(1.0F), Variant::Double(2.0)]),
    Err("uabinary: Variant array elements must be homogeneous"),
  )
  assert_eq(
    matrix_variant([Variant::Float(1.0F), Variant::Float(2.0F)], [2, 2]),
    Err("uabinary: Variant matrix dimensions exceed value count"),
  )
}

///|
test "DataValue preserves value and bad status code" {
  let value : DataValue = data_value(
    Some(Variant::Double(12.75)),
    Some(0x8034_0000L),
  )
  let encoded = encode_data_value(value)
  assert_eq(encoded[0], 0x03)
  assert_eq(decode_data_value(encoded, 0), Ok((value, encoded.length())))
}

///|
test "DataValue timestamps and picosecond fractions roundtrip" {
  let value : DataValue = {
    value: Some(Variant::Double(23.5)),
    status_code: Some(0L),
    source_timestamp: Some(133_801_632_000_000_000L),
    server_timestamp: Some(133_801_632_000_100_000L),
    source_picoseconds: Some(9999),
    server_picoseconds: Some(1),
  }
  let encoded = encode_data_value(value)
  assert_eq(encoded[0], 0x3F)
  assert_eq(decode_data_value(encoded, 0), Ok((value, encoded.length())))
}

///|
test "DataValue rejects a picosecond fraction without its timestamp" {
  // Mask 0x10 sets SourcePicoseconds only, which Part 6 forbids.
  assert_eq(
    decode_data_value([0x10, 0x01, 0x00], 0),
    Err("uabinary: malformed DataValue"),
  )
}

///|
test "unsupported Variant and reserved DataValue flags fail explicitly" {
  assert_eq(
    decode_variant([0x97], 0),
    Err("uabinary: unsupported Variant type 23"),
  )
  assert_eq(
    decode_data_value([0x40], 0),
    Err("uabinary: reserved DataValue encoding bits are set"),
  )
}
