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
    decode_variant([0x9A], 0),
    Err("uabinary: unsupported Variant type 26"),
  )
  assert_eq(
    decode_data_value([0x40], 0),
    Err("uabinary: reserved DataValue encoding bits are set"),
  )
}

///|
test "Variant inside Variant roundtrips" {
  let value = Variant::Nested({ value: Variant::Int32(7), })
  let encoded = encode_variant(value)
  assert_eq(encoded, [24, 6, 7, 0, 0, 0])
  assert_eq(decode_variant(encoded, 0), Ok((value, encoded.length())))
}

///|
test "Variant[] keeps heterogeneous element types" {
  let value = variant_array_variant([
    Variant::Int32(1),
    Variant::String("设备"),
    Variant::Boolean(true),
    Variant::Double(2.5),
  ]).unwrap()
  let encoded = encode_variant(value)
  // 0x80 array flag | 24 Variant element type, then 4 complete nested Variants.
  assert_eq(encoded[0], 0x98)
  assert_eq(encoded[1], 4)
  assert_eq(encoded[2], 0)
  assert_eq(encoded[3], 0)
  assert_eq(encoded[4], 0)
  assert_eq(decode_variant(encoded, 0), Ok((value, encoded.length())))
}

///|
test "Variant[] nested two levels deep roundtrips" {
  let inner = variant_array_variant([Variant::Int32(5), Variant::Int32(6)]).unwrap()
  let value = variant_array_variant([
    Variant::String("outer"),
    Variant::Nested({ value: inner, }),
  ]).unwrap()
  let encoded = encode_variant(value)
  assert_eq(decode_variant(encoded, 0), Ok((value, encoded.length())))
}

///|
test "Variant nesting at the Part 6 floor of 100 levels decodes" {
  // 100 chained Variant masks (depth 0..99), then an Int32 payload.
  let data : Array[Int32] = []
  for _ in 0..<100 {
    data.push(24)
  }
  data.push(6)
  data.push(1)
  data.push(0)
  data.push(0)
  data.push(0)
  let (decoded, consumed) = decode_variant(data, 0).unwrap()
  assert_eq(consumed, data.length())
  // Walk back down: 100 wrappers, innermost Int32(1).
  let mut cursor = decoded
  let mut levels = 0
  while true {
    match cursor {
      Nested(item) => {
        cursor = item.value
        levels = levels + 1
      }
      Int32(value) => {
        assert_eq(value, 1)
        break
      }
      _ => abort("unexpected Variant at depth " + levels.to_string())
    }
  }
  assert_eq(levels, 100)
  assert_eq(validate_variant(decoded), Ok(()))
}

///|
test "Variant nesting deeper than the bound is rejected" {
  // 101 chained Variant masks, then an Int32 payload: the 101st container
  // entry is at depth 100 and hits the bound.
  let data : Array[Int32] = []
  for _ in 0..<101 {
    data.push(24)
  }
  data.push(6)
  data.push(1)
  data.push(0)
  data.push(0)
  data.push(0)
  assert_eq(
    decode_variant(data, 0),
    Err("uabinary: Variant nesting exceeds 100 levels"),
  )
}

///|
test "Variant value nested 101 levels fails validation with the same bound" {
  let mut value : Variant = Variant::Int32(1)
  for _ in 0..<101 {
    value = Variant::Nested({ value, })
  }
  assert_eq(
    validate_variant(value),
    Err("uabinary: Variant nesting exceeds 100 levels"),
  )
}

///|
test "DataValue carrying a nested Variant roundtrips" {
  let nested = Variant::Nested({
    value: variant_array_variant([Variant::Int32(1), Variant::String("x")]).unwrap(),
  })
  let value = data_value(Some(nested), Some(0L))
  let encoded = encode_data_value(value)
  assert_eq(encoded[0], 0x03)
  assert_eq(decode_data_value(encoded, 0), Ok((value, encoded.length())))
}

///|
test "DiagnosticInfo inside a Variant roundtrips" {
  let value = Variant::DiagnosticInfo(empty_diagnostic_info())
  let encoded = encode_variant(value)
  assert_eq(encoded[0], 25)
  assert_eq(decode_variant(encoded, 0), Ok((value, encoded.length())))
}
