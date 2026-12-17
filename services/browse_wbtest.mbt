///|
fn push_browse_string(out : Array[Int32], value : String) -> Unit {
  let bytes = @uatcp.utf8_encode(value)
  push_browse_u32(out, bytes.length().to_int64())
  out.append(bytes)
}

///|
fn browse_next_reference_wire() -> Array[Int32] {
  let wire : Array[Int32] = []
  wire.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 35L).unwrap()),
  )
  wire.push(1) // forward
  wire.append(
    @uabinary.encode_node_id(@uabinary.string_node_id(2, "Demo.Next").unwrap()),
  )
  wire.push(2)
  wire.push(0)
  push_browse_string(wire, "Next")
  wire.push(0x02) // LocalizedText: text only
  push_browse_string(wire, "Next")
  push_browse_u32(wire, 1L) // Object
  wire.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 58L).unwrap()),
  )
  wire
}

///|
test "default forward Browse request uses TypeId 527" {
  let header = RequestHeader::anonymous(0L, 3L, 5000L).unwrap()
  let objects = @uabinary.numeric_node_id(0, 85L).unwrap()
  let request = BrowseRequest::default_view(header, 100L, [
    forward_browse(objects),
  ]).unwrap()
  let encoded = encode_browse_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[1], 0x00)
  assert_eq(encoded[2], 0x0F)
  assert_eq(encoded[3], 0x02)
  // ObjectsFolder is compact TwoByte NodeId 00 55 and must occur in payload.
  let mut found_objects = false
  for i in 0..<(encoded.length() - 1) {
    if encoded[i] == 0x00 && encoded[i + 1] == 0x55 {
      found_objects = true
    }
  }
  assert_true(found_objects)
}

///|
test "Browse encodes inverse and bidirectional filters" {
  let header = RequestHeader::anonymous(0L, 4L, 5000L).unwrap()
  let node = @uabinary.numeric_node_id(2, 1001L).unwrap()
  let reference = @uabinary.numeric_node_id(0, 33L).unwrap()
  let inverse : BrowseDescription = {
    node_id: node,
    browse_direction: BrowseDirection::Inverse,
    reference_type_id: reference,
    include_subtypes: false,
    node_class_mask: 1L,
    result_mask: 3L,
  }
  let both : BrowseDescription = {
    node_id: node,
    browse_direction: BrowseDirection::Both,
    reference_type_id: reference,
    include_subtypes: true,
    node_class_mask: 0L,
    result_mask: 0x3FL,
  }
  let request = BrowseRequest::default_view(header, 0L, [inverse, both]).unwrap()
  assert_true(encode_browse_request(request).length() > 60)
}

///|
test "Browse constructor rejects an empty node list" {
  let header = RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  assert_eq(
    BrowseRequest::default_view(header, 0L, []),
    Err("services: Browse requires at least one node"),
  )
}

///|
test "BrowseResponse decodes reference identity and display metadata" {
  let wire = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 530L).unwrap(),
  )
  wire.append(
    encode_response_header({
      timestamp: 0L,
      request_handle: 7L,
      service_result: 0L,
      string_table: [],
    }),
  )
  push_browse_u32(wire, 1L) // results
  push_browse_u32(wire, 0L) // status Good
  push_browse_u32(wire, 0xFFFF_FFFFL) // no continuation point
  push_browse_u32(wire, 1L) // one reference
  wire.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 35L).unwrap()),
  )
  wire.push(1) // forward
  wire.append(
    @uabinary.encode_node_id(@uabinary.string_node_id(2, "Demo").unwrap()),
  )
  wire.push(2)
  wire.push(0)
  push_browse_string(wire, "Demo")
  wire.push(0x02) // LocalizedText: text only
  push_browse_string(wire, "Demo")
  push_browse_u32(wire, 1L) // Object
  wire.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 58L).unwrap()),
  )
  push_browse_u32(wire, 0L) // diagnostics

  let (response, end) = decode_browse_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(response.results.length(), 1)
  let reference = response.results[0].references[0]
  assert_eq(reference.browse_name.name, "Demo")
  assert_eq(reference.display_name.text, Some("Demo"))
  assert_eq(reference.node_class, 1L)
  assert_true(reference.is_forward)
}

///|
test "BrowseResponse rejects a wrong service and malformed Boolean" {
  assert_eq(
    decode_browse_response(
      @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 527L).unwrap()),
      0,
    ),
    Err("services: expected BrowseResponse binary TypeId 530, got ns=0;i=527"),
  )
  assert_eq(
    read_browse_bool([2], 0),
    Err("services: Browse Boolean must be 0 or 1"),
  )
}

///|
test "BrowseResponse preserves indexed continuation points for BrowseNext" {
  let header : ResponseHeader = {
    timestamp: 0L,
    request_handle: 1L,
    service_result: 0L,
    string_table: [],
  }
  let response : BrowseResponse = {
    response_header: header,
    results: [
      { status_code: 0L, continuation_point: None, references: [], },
      { status_code: 0L, continuation_point: Some([1, 2, 3]), references: [], },
    ],
    diagnostics: [],
  }
  let pending = response.pending_continuations()
  assert_eq(pending.length(), 1)
  assert_eq(pending[0].0, 1)
  assert_eq(pending[0].1, [1, 2, 3])
}

///|
test "BrowseNext validates and encodes continuation points" {
  let header = RequestHeader::anonymous(0L, 7L, 5000L).unwrap()
  let request = BrowseNextRequest::new(header, false, [[1, 2], [3]]).unwrap()
  let wire = encode_browse_next_request(request)
  let (type_id, _) = @uabinary.decode_node_id(wire, 0).unwrap()
  assert_eq(type_id, @uabinary.numeric_node_id(0, 533L).unwrap())
  assert_true(BrowseNextRequest::new(header, false, []) is Err(_))
  assert_true(BrowseNextRequest::new(header, true, [[]]) is Err(_))
}

///|
test "BrowseNextResponse decodes continued references and indexed CP" {
  let wire = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 536L).unwrap(),
  )
  wire.append(
    encode_response_header({
      timestamp: 0L,
      request_handle: 8L,
      service_result: 0L,
      string_table: [],
    }),
  )
  push_browse_u32(wire, 1L) // results
  push_browse_u32(wire, 0L) // status Good
  push_browse_u32(wire, 2L) // continuation point bytes
  wire.append([9, 9])
  push_browse_u32(wire, 1L) // one reference
  wire.append(browse_next_reference_wire())
  push_browse_u32(wire, 0L) // diagnostics

  let (response, end) = decode_browse_next_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(response.results.length(), 1)
  assert_eq(response.results[0].continuation_point, Some([9, 9]))
  assert_eq(response.pending_continuations(), [(0, [9, 9])])
  assert_eq(response.results[0].references[0].browse_name.name, "Next")
}

///|
test "BrowseNextResponse rejects another service TypeId" {
  assert_eq(
    decode_browse_next_response(
      @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 530L).unwrap()),
      0,
    ),
    Err(
      "services: expected BrowseNextResponse binary TypeId 536, got ns=0;i=530",
    ),
  )
}

///|
test "BrowseNextResponse rejects truncated result list and oversized counts" {
  // TypeId + header only: the results length UInt32 is missing.
  let header_only = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 536L).unwrap(),
  )
  header_only.append(
    encode_response_header({
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    }),
  )
  assert_true(decode_browse_next_response(header_only, 0) is Err(_))

  // Declared result count above the decode-time resource cap.
  let too_many = header_only.copy()
  push_browse_u32(too_many, 200_000L)
  assert_eq(
    decode_browse_next_response(too_many, 0),
    Err("services: Browse result count exceeds configured maximum"),
  )

  // Declared reference count above the per-result reference cap.
  let many_refs = header_only.copy()
  push_browse_u32(many_refs, 1L) // one result
  push_browse_u32(many_refs, 0L) // status Good
  push_browse_u32(many_refs, 0xFFFF_FFFFL) // null CP
  push_browse_u32(many_refs, 200_000L)
  assert_eq(
    decode_browse_next_response(many_refs, 0),
    Err("services: Browse reference count exceeds configured maximum"),
  )
}

///|
test "BrowseNextResponse rejects an oversized continuation point" {
  let wire = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 536L).unwrap(),
  )
  wire.append(
    encode_response_header({
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    }),
  )
  push_browse_u32(wire, 1L) // result
  push_browse_u32(wire, 0L) // status
  push_browse_u32(wire, 65_536L) // CP byte length above the 64 KiB cap
  assert_eq(
    decode_browse_next_response(wire, 0),
    Err("services: invalid Browse ByteString length"),
  )
}

///|
test "BrowseNext constructor rejects empty and over-limit continuation points" {
  let header = RequestHeader::anonymous(0L, 7L, 5000L).unwrap()
  assert_eq(
    BrowseNextRequest::new(header, false, []),
    Err("services: BrowseNext requires at least one continuation point"),
  )
  assert_eq(
    BrowseNextRequest::new(header, true, [[]]),
    Err("services: BrowseNext continuation point must not be empty"),
  )
  // 100_001 entries exceeds the request-side array cap.
  let point = [1]
  let too_many : Array[Array[Int32]] = []
  for _ in 0..<100_001 {
    too_many.push(point)
  }
  assert_eq(
    BrowseNextRequest::new(header, false, too_many),
    Err("services: BrowseNext accepts at most 100000 continuation points"),
  )
  // A 65536-byte token exceeds the 64 KiB continuation-point cap.
  let huge : Array[Int32] = []
  for i in 0..<65_536 {
    huge.push(i & 0xFF)
  }
  assert_eq(
    BrowseNextRequest::new(header, false, [huge]),
    Err("services: BrowseNext continuation point exceeds 65535 bytes"),
  )
  // Boundaries that stay inside both caps are still accepted.
  let boundary : Array[Int32] = []
  for i in 0..<65_535 {
    boundary.push(i & 0xFF)
  }
  let max_points : Array[Array[Int32]] = []
  for _ in 0..<100_000 {
    max_points.push(point)
  }
  assert_true(BrowseNextRequest::new(header, false, max_points) is Ok(_))
  assert_true(BrowseNextRequest::new(header, false, [boundary]) is Ok(_))
}
