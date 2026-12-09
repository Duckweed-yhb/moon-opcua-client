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
test "unsupported Variant and reserved DataValue flags fail explicitly" {
  assert_eq(
    decode_variant([0x8B], 0),
    Err("uabinary: array or matrix Variant is not implemented"),
  )
  assert_eq(
    decode_data_value([0x40], 0),
    Err("uabinary: reserved DataValue encoding bits are set"),
  )
}
