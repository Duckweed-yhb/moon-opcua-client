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

///|
test "UA DateTime epoch offset matches 1601-01-01" {
  // Unix epoch 0 is 11644473600 seconds after the UA epoch.
  assert_eq(ua_datetime_from_unix_millis(0L), 116_444_736_000_000_000L)
  assert_eq(unix_millis_from_ua_datetime(116_444_736_000_000_000L), 0L)
}

///|
test "UA DateTime roundtrips a real wall-clock reading" {
  // 2026-12-09T12:00:00Z = 1796817600000 ms since the Unix epoch.
  let millis = 1_796_817_600_000L
  let datetime = ua_datetime_from_unix_millis(millis)
  assert_eq(datetime, 134_412_912_000_000_000L)
  assert_eq(unix_millis_from_ua_datetime(datetime), millis)
}

///|
test "RequestHeader carries a non-zero timestamp through the wire" {
  let stamp = ua_datetime_from_unix_millis(1_796_817_600_000L)
  let header = RequestHeader::anonymous(stamp, 7L, 10_000L).unwrap()
  let encoded = encode_request_header(header)
  assert_eq(decode_request_header(encoded, 0), Ok((header, encoded.length())))
}
