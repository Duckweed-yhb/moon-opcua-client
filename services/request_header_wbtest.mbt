///|
test "anonymous RequestHeader roundtrips" {
  let header = RequestHeader::anonymous(133_801_632_000_000_000L, 7L, 5000L).unwrap()
  let encoded = encode_request_header(header)
  assert_eq(decode_request_header(encoded, 0), Ok((header, encoded.length())))
}

///|
test "RequestHeader preserves authentication token and audit id" {
  let header : RequestHeader = {
    authentication_token: @uabinary.numeric_node_id(2, 1234L).unwrap(),
    timestamp: -1L,
    request_handle: 0xFFFF_FFFFL,
    return_diagnostics: 0x3FFL,
    audit_entry_id: "gateway-启动",
    timeout_hint: 60_000L,
  }
  let encoded = encode_request_header(header)
  assert_eq(decode_request_header(encoded, 0), Ok((header, encoded.length())))
}

///|
test "RequestHeader rejects unsupported AdditionalHeader body" {
  let header = RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  let encoded = encode_request_header(header)
  encoded[encoded.length() - 1] = 1
  assert_eq(
    decode_request_header(encoded, 0),
    Err("services: non-null AdditionalHeader is not implemented"),
  )
}
