///|
test "DiagnosticInfo roundtrips every field including a nested inner entry" {
  let value : DiagnosticInfo = {
    symbolic_id: Some(42),
    namespace_uri: Some(7),
    localized_text: Some(3),
    locale: Some(1),
    additional_info: Some("设备温度越界"),
    inner_status_code: Some(0x8034_0000L),
    inner_diagnostic_info: Some({
      symbolic_id: Some(-1),
      namespace_uri: None,
      localized_text: None,
      locale: None,
      additional_info: None,
      inner_status_code: None,
      inner_diagnostic_info: None,
    }),
  }
  let encoded = encode_diagnostic_info(value)
  assert_eq(encoded[0], 0x7F)
  assert_eq(decode_diagnostic_info(encoded, 0), Ok((value, encoded.length())))
}

///|
test "An empty DiagnosticInfo is a single zero mask byte" {
  let value = empty_diagnostic_info()
  let encoded = encode_diagnostic_info(value)
  assert_eq(encoded, [0x00])
  assert_eq(decode_diagnostic_info(encoded, 0), Ok((value, 1)))
}

///|
test "DiagnosticInfo rejects the reserved encoding bit and truncation" {
  assert_eq(
    decode_diagnostic_info([0x80], 0),
    Err("uabinary: reserved DiagnosticInfo encoding bit is set"),
  )
  assert_eq(
    decode_diagnostic_info([0x10, 0x02, 0x00, 0x00, 0x00, 0x41], 0),
    Err("uatcp: String exceeds the remaining buffer"),
  )
}

///|
test "DiagnosticInfo nesting is bounded instead of unbounded recursion" {
  let deep : Array[Int32] = []
  for _ in 0..<9 {
    deep.push(0x40)
  }
  deep.push(0x00)
  assert_eq(
    decode_diagnostic_info(deep, 0),
    Err("uabinary: DiagnosticInfo nesting exceeds 8"),
  )
}
