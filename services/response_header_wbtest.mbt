///|
test "supported ResponseHeader subset roundtrips" {
  let header : ResponseHeader = {
    timestamp: 133_801_632_000_000_000L,
    request_handle: 17L,
    service_result: 0L,
  }
  let encoded = encode_response_header(header)
  assert_eq(decode_response_header(encoded, 0), Ok((header, encoded.length())))
}

///|
test "ResponseHeader rejects diagnostic extensions explicitly" {
  let header : ResponseHeader = {
    timestamp: 0L,
    request_handle: 1L,
    service_result: 0x8000_0000L,
  }
  let encoded = encode_response_header(header)
  encoded[16] = 1
  assert_eq(
    decode_response_header(encoded, 0),
    Err("services: non-empty ServiceDiagnostics is not implemented"),
  )
}
