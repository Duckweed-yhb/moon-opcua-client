///|
test "supported ResponseHeader subset roundtrips" {
  let header : ResponseHeader = {
    timestamp: 133_801_632_000_000_000L,
    request_handle: 17L,
    service_result: 0L,
    string_table: [],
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
    string_table: [],
  }
  let encoded = encode_response_header(header)
  encoded[16] = 1
  assert_eq(
    decode_response_header(encoded, 0),
    Err("services: non-empty ServiceDiagnostics is not implemented"),
  )
}

///|
test "ResponseHeader keeps a non-empty server locale StringTable" {
  // open62541 answers CreateSession with its locale list; asyncua and
  // node-opcua send an empty table. Both must decode.
  let header : ResponseHeader = {
    timestamp: 0L,
    request_handle: 9L,
    service_result: 0L,
    string_table: ["en-US", "de-DE"],
  }
  let encoded = encode_response_header(header)
  assert_eq(decode_response_header(encoded, 0), Ok((header, encoded.length())))
}

///|
test "ResponseHeader accepts a null entry inside the StringTable" {
  let header : ResponseHeader = {
    timestamp: 0L,
    request_handle: 1L,
    service_result: 0L,
    string_table: ["en-US"],
  }
  let encoded = encode_response_header(header)
  // StringTable count sits right after the 17-byte fixed prefix.
  assert_eq(encoded[17], 1)
  // Rewrite the single entry length as the null marker -1.
  encoded[21] = 0xFF
  encoded[22] = 0xFF
  encoded[23] = 0xFF
  encoded[24] = 0xFF
  let trimmed : Array[Int32] = []
  for i in 0..<25 {
    trimmed.push(encoded[i])
  }
  for i in (25 + 5)..<encoded.length() {
    trimmed.push(encoded[i])
  }
  let expected : ResponseHeader = {
    timestamp: 0L,
    request_handle: 1L,
    service_result: 0L,
    string_table: [""],
  }
  assert_eq(
    decode_response_header(trimmed, 0),
    Ok((expected, trimmed.length())),
  )
}

///|
test "ResponseHeader accepts a null StringTable as no locales" {
  // open62541 encodes the table as a null array (length -1) rather than 0.
  let header : ResponseHeader = {
    timestamp: 0L,
    request_handle: 3L,
    service_result: 0L,
    string_table: [],
  }
  let encoded = encode_response_header(header)
  encoded[17] = 0xFF
  encoded[18] = 0xFF
  encoded[19] = 0xFF
  encoded[20] = 0xFF
  assert_eq(decode_response_header(encoded, 0), Ok((header, encoded.length())))
}

///|
test "ResponseHeader rejects a StringTable beyond the decode cap" {
  let header : ResponseHeader = {
    timestamp: 0L,
    request_handle: 1L,
    service_result: 0L,
    string_table: [],
  }
  let encoded = encode_response_header(header)
  // count = 4097, one past the cap, little endian at offset 17.
  encoded[17] = 0x01
  encoded[18] = 0x10
  encoded[19] = 0
  encoded[20] = 0
  assert_eq(
    decode_response_header(encoded, 0),
    Err("services: response StringTable exceeds the decode cap"),
  )
}
