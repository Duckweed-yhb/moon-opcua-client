///|
test "Read Value request uses TypeId 631 and AttributeId 13" {
  let header = RequestHeader::anonymous(0L, 5L, 5000L).unwrap()
  let temperature = @uabinary.string_node_id(2, "Machine/Temperature").unwrap()
  let request = ReadRequest::new(header, 0.0, TimestampsToReturn::Both, [
    read_value(temperature),
  ]).unwrap()
  let encoded = encode_read_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[1], 0x00)
  assert_eq(encoded[2], 0x77)
  assert_eq(encoded[3], 0x02)
  assert_true(encoded.length() > 70)
}

///|
test "Read accepts every timestamp selection" {
  let node = @uabinary.numeric_node_id(0, 2258L).unwrap()
  for
    selection in [
      TimestampsToReturn::Source,
      TimestampsToReturn::Server,
      TimestampsToReturn::Both,
      TimestampsToReturn::Neither,
    ] {
    let header = RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
    let request = ReadRequest::new(header, 100.0, selection, [read_value(node)]).unwrap()
    assert_true(encode_read_request(request).length() > 40)
  }
}

///|
test "Read constructor rejects invalid work" {
  let header = RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  assert_eq(
    ReadRequest::new(header, -1.0, TimestampsToReturn::Neither, []),
    Err("services: Read max_age cannot be negative"),
  )
}

///|
test "ReadResponse decodes ordered values and status codes" {
  let response : ReadResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 17L,
      service_result: 0L,
      string_table: [],
    },
    results: [
      { value: Some(@uabinary.double_variant(23.75)), status_code: None, },
      {
        value: Some(@uabinary.boolean_variant(false)),
        status_code: Some(0x8034_0000L),
      },
    ],
  }
  let encoded = encode_read_response(response)
  assert_eq(decode_read_response(encoded, 0), Ok((response, encoded.length())))
}

///|
test "ReadResponse rejects wrong service and unsupported diagnostics" {
  assert_eq(
    decode_read_response(
      @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 631L).unwrap()),
      0,
    ),
    Err("services: expected ReadResponse binary TypeId 634, got ns=0;i=631"),
  )
  let response : ReadResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
    results: [],
  }
  let encoded = encode_read_response(response)
  encoded[encoded.length() - 4] = 1
  assert_eq(
    decode_read_response(encoded, 0),
    Err("services: ReadResponse DiagnosticInfo is not implemented"),
  )
}

///|
test "Read response pairing preserves node identity and order" {
  let header = RequestHeader::anonymous(0L, 9L, 5000L).unwrap()
  let first = @uabinary.string_node_id(2, "Demo.Temperature").unwrap()
  let second = @uabinary.string_node_id(2, "Demo.Pressure").unwrap()
  let request = ReadRequest::new(header, 0.0, TimestampsToReturn::Both, [
    read_value(first),
    read_value(second),
  ]).unwrap()
  let response : ReadResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 9L,
      service_result: 0L,
      string_table: [],
    },
    results: [
      { value: Some(@uabinary.double_variant(23.5)), status_code: None, },
      { value: Some(@uabinary.double_variant(101.3)), status_code: None, },
    ],
  }
  let paired = request.pair_response(response).unwrap()
  assert_eq(paired.length(), 2)
  assert_eq(paired[0].node_id, first)
  assert_eq(paired[1].node_id, second)
  assert_eq(paired[0].attribute_id, 13L)
}

///|
test "Read response pairing rejects missing results" {
  let header = RequestHeader::anonymous(0L, 10L, 5000L).unwrap()
  let request = ReadRequest::new(header, 0.0, TimestampsToReturn::Neither, [
    read_value(@uabinary.numeric_node_id(0, 2258L).unwrap()),
  ]).unwrap()
  let response : ReadResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 10L,
      service_result: 0L,
      string_table: [],
    },
    results: [],
  }
  assert_eq(
    request.pair_response(response),
    Err("services: ReadResponse result count 0 does not match request count 1"),
  )
}
