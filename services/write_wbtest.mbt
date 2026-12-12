///|
test "Write Value request uses TypeId 673 and AttributeId 13" {
  let header = RequestHeader::anonymous(0L, 6L, 5000L).unwrap()
  let temperature = @uabinary.string_node_id(2, "Demo.Temperature").unwrap()
  let value : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(24.5)),
    None,
  )
  let request = WriteRequest::new(header, [write_value(temperature, value)]).unwrap()
  let encoded = encode_write_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[1], 0x00)
  assert_eq(encoded[2], 0xA1)
  assert_eq(encoded[3], 0x02)
  assert_true(encoded.length() > 40)
}

///|
test "Write constructor rejects an empty node list" {
  let header = RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  assert_eq(
    WriteRequest::new(header, []),
    Err("services: Write requires at least one node"),
  )
}

///|
test "WriteResponse decodes ordered status codes" {
  let response : WriteResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 6L,
      service_result: 0L,
      string_table: [],
    },
    results: [0L, 0x8034_0000L],
    diagnostics: [],
  }
  let encoded = encode_write_response(response)
  assert_eq(decode_write_response(encoded, 0), Ok((response, encoded.length())))
}

///|
test "WriteResponse rejects a wrong service TypeId" {
  assert_eq(
    decode_write_response(
      @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 673L).unwrap()),
      0,
    ),
    Err("services: expected WriteResponse binary TypeId 676, got ns=0;i=673"),
  )
  let response : WriteResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
    results: [0x801F_0000L],
    diagnostics: [@uabinary.empty_diagnostic_info()],
  }
  let encoded = encode_write_response(response)
  assert_eq(decode_write_response(encoded, 0), Ok((response, encoded.length())))
}

///|
test "Write response pairing preserves order and rejects missing results" {
  let header = RequestHeader::anonymous(0L, 7L, 5000L).unwrap()
  let first = @uabinary.string_node_id(2, "Demo.Temperature").unwrap()
  let second = @uabinary.string_node_id(2, "Demo.Pressure").unwrap()
  let value : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(1.0)),
    None,
  )
  let request = WriteRequest::new(header, [
    write_value(first, value),
    write_value(second, value),
  ]).unwrap()
  let response : WriteResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 7L,
      service_result: 0L,
      string_table: [],
    },
    results: [0L, 0L],
    diagnostics: [],
  }
  assert_eq(request.pair_response(response), Ok([0L, 0L]))
  let short : WriteResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 7L,
      service_result: 0L,
      string_table: [],
    },
    results: [0L],
    diagnostics: [],
  }
  assert_eq(
    request.pair_response(short),
    Err("services: WriteResponse result count 1 does not match request count 2"),
  )
}
