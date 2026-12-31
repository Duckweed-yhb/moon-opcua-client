///|
fn push_translate_test_u32(out : Array[Int32], value : Int64) -> Unit {
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn bake_path_element(
  reference_type_id : @uabinary.NodeId,
  is_inverse : Bool,
  include_subtypes : Bool,
  namespace_index : Int32,
  name : String,
) -> RelativePathElement {
  {
    reference_type_id,
    is_inverse,
    include_subtypes,
    target_name: { namespace_index, name, },
  }
}

///|
test "TranslateBrowsePaths request encodes TypeId 554 and round-trips" {
  let header = RequestHeader::anonymous(0L, 9L, 5000L).unwrap()
  let objects = @uabinary.numeric_node_id(0, 85L).unwrap()
  let organizes = @uabinary.numeric_node_id(0, 35L).unwrap()
  let has_component = @uabinary.numeric_node_id(0, 47L).unwrap()
  let path : BrowsePath = {
    starting_node: objects,
    relative_path: {
      elements: [
        bake_path_element(organizes, false, true, 2, "Demo"),
        bake_path_element(has_component, false, true, 0, "Temperature"),
      ],
    },
  }
  let request = TranslateBrowsePathsToNodeIdsRequest::new(header, [path]).unwrap()
  let wire = encode_translate_browse_paths_to_node_ids_request(request)
  // TypeId 554 (0x022A) in FourByte NodeId form.
  assert_eq(wire[0], 0x01)
  assert_eq(wire[1], 0x00)
  assert_eq(wire[2], 0x2A)
  assert_eq(wire[3], 0x02)
  let (decoded, end) = decode_translate_browse_paths_to_node_ids_request(
    wire, 0,
  ).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded, request)
  assert_eq(decoded.browse_paths.length(), 1)
  assert_eq(decoded.browse_paths[0].relative_path.elements.length(), 2)
  assert_eq(
    decoded.browse_paths[0].relative_path.elements[1].target_name.name,
    "Temperature",
  )
}

///|
test "TranslateBrowsePaths constructor rejects invalid BrowsePath shapes" {
  let header = RequestHeader::anonymous(0L, 10L, 5000L).unwrap()
  let objects = @uabinary.numeric_node_id(0, 85L).unwrap()
  let organizes = @uabinary.numeric_node_id(0, 35L).unwrap()
  assert_eq(
    TranslateBrowsePathsToNodeIdsRequest::new(header, []),
    Err(
      "services: TranslateBrowsePathsToNodeIds requires at least one browse path",
    ),
  )
  let empty_path : BrowsePath = {
    starting_node: objects,
    relative_path: { elements: [], },
  }
  assert_eq(
    TranslateBrowsePathsToNodeIdsRequest::new(header, [empty_path]),
    Err(
      "services: TranslateBrowsePathsToNodeIds relative path must not be empty",
    ),
  )
  let null_target_path : BrowsePath = {
    starting_node: objects,
    relative_path: {
      elements: [bake_path_element(organizes, false, true, 0, "")],
    },
  }
  assert_eq(
    TranslateBrowsePathsToNodeIdsRequest::new(header, [null_target_path]),
    Err("services: TranslateBrowsePathsToNodeIds target name must not be null"),
  )
  let empty_final_target_path : BrowsePath = {
    starting_node: objects,
    relative_path: {
      elements: [
        bake_path_element(organizes, false, true, 2, "Demo"),
        bake_path_element(organizes, false, true, 2, ""),
      ],
    },
  }
  assert_eq(
    TranslateBrowsePathsToNodeIdsRequest::new(header, [empty_final_target_path]),
    Err("services: TranslateBrowsePathsToNodeIds target name must not be null"),
  )
  let bad_namespace_path : BrowsePath = {
    starting_node: objects,
    relative_path: {
      elements: [bake_path_element(organizes, false, true, 65_536, "Demo")],
    },
  }
  assert_eq(
    TranslateBrowsePathsToNodeIdsRequest::new(header, [bad_namespace_path]),
    Err("services: QualifiedName namespace index is outside UInt16"),
  )
  // A null ReferenceTypeId (ns=0;i=0) is legal: all References are included.
  let null_ref_path : BrowsePath = {
    starting_node: objects,
    relative_path: {
      elements: [
        bake_path_element(
          @uabinary.numeric_node_id(0, 0L).unwrap(),
          false,
          false,
          2,
          "Demo",
        ),
      ],
    },
  }
  assert_true(
    TranslateBrowsePathsToNodeIdsRequest::new(header, [null_ref_path]) is Ok(_),
  )
}

///|
test "TranslateBrowsePaths request decoder reports precise malformed-field errors" {
  let header = RequestHeader::anonymous(0L, 11L, 5000L).unwrap()
  let wrong = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 527L).unwrap(),
  )
  assert_eq(
    decode_translate_browse_paths_to_node_ids_request(wrong, 0),
    Err(
      "services: expected TranslateBrowsePathsToNodeIdsRequest binary TypeId 554, got ns=0;i=527",
    ),
  )
  let header_only = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 554L).unwrap(),
  )
  header_only.append(encode_request_header(header))
  let truncated = header_only.copy()
  assert_eq(
    decode_translate_browse_paths_to_node_ids_request(truncated, 0),
    Err("uatcp: truncated UInt32"),
  )
  let null_paths = header_only.copy()
  push_translate_test_u32(null_paths, 0xFFFF_FFFFL)
  assert_eq(
    decode_translate_browse_paths_to_node_ids_request(null_paths, 0),
    Err("services: null or oversized TranslateBrowsePaths browse paths array"),
  )
  let zero_paths = header_only.copy()
  push_translate_test_u32(zero_paths, 0L)
  assert_eq(
    decode_translate_browse_paths_to_node_ids_request(zero_paths, 0),
    Err(
      "services: TranslateBrowsePathsToNodeIds requires at least one browse path",
    ),
  )
  let empty_elements = header_only.copy()
  push_translate_test_u32(empty_elements, 1L)
  empty_elements.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 85L).unwrap()),
  )
  push_translate_test_u32(empty_elements, 0L)
  assert_eq(
    decode_translate_browse_paths_to_node_ids_request(empty_elements, 0),
    Err(
      "services: TranslateBrowsePathsToNodeIds relative path must not be empty",
    ),
  )
  let bad_bool = header_only.copy()
  push_translate_test_u32(bad_bool, 1L)
  bad_bool.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 85L).unwrap()),
  )
  push_translate_test_u32(bad_bool, 1L)
  bad_bool.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 35L).unwrap()),
  )
  bad_bool.push(2)
  assert_eq(
    decode_translate_browse_paths_to_node_ids_request(bad_bool, 0),
    Err("services: TranslateBrowsePaths Boolean must be 0 or 1"),
  )
  let truncated_bool = header_only.copy()
  push_translate_test_u32(truncated_bool, 1L)
  truncated_bool.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 85L).unwrap()),
  )
  push_translate_test_u32(truncated_bool, 1L)
  truncated_bool.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 35L).unwrap()),
  )
  assert_eq(
    decode_translate_browse_paths_to_node_ids_request(truncated_bool, 0),
    Err("services: truncated TranslateBrowsePaths Boolean"),
  )
  let missing_target = header_only.copy()
  push_translate_test_u32(missing_target, 1L)
  missing_target.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 85L).unwrap()),
  )
  push_translate_test_u32(missing_target, 1L)
  missing_target.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 35L).unwrap()),
  )
  missing_target.push(0)
  missing_target.push(0)
  push_translate_test_u32(missing_target, 0L)
  push_translate_test_u32(missing_target, 0L)
  assert_eq(
    decode_translate_browse_paths_to_node_ids_request(missing_target, 0),
    Err("services: TranslateBrowsePathsToNodeIds target name must not be null"),
  )
}

///|
test "TranslateBrowsePaths response round-trips and preserves bad result codes" {
  let header : ResponseHeader = {
    timestamp: 0L,
    request_handle: 12L,
    service_result: 0L,
    string_table: [],
  }
  let target_id : @uabinary.ExpandedNodeId = {
    node_id: @uabinary.string_node_id(2, "Demo.Temperature").unwrap(),
    namespace_uri: None,
    server_index: None,
  }
  let remote_target : @uabinary.ExpandedNodeId = {
    node_id: @uabinary.numeric_node_id(2, 1L).unwrap(),
    namespace_uri: Some("urn:moonbit:moon-opcua-client:test"),
    server_index: Some(4L),
  }
  let response : TranslateBrowsePathsToNodeIdsResponse = {
    response_header: header,
    results: [
      {
        status_code: 0L,
        targets: [
          { target_id, remaining_path_index: 0xFFFF_FFFFL, },
          { target_id: remote_target, remaining_path_index: 1L, },
        ],
      },
      { status_code: 0x8034_0000L, targets: [], },
      { status_code: 0x806F_0000L, targets: [], },
      { status_code: 0x8060_0000L, targets: [], },
    ],
    diagnostics: [
      {
        symbolic_id: Some(7),
        namespace_uri: None,
        localized_text: None,
        locale: None,
        additional_info: None,
        inner_status_code: None,
        inner_diagnostic_info: None,
      },
    ],
  }
  let wire = encode_translate_browse_paths_to_node_ids_response(response)
  let (decoded, end) = decode_translate_browse_paths_to_node_ids_response(
    wire, 0,
  ).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded, response)
  assert_eq(decoded.results[0].targets.length(), 2)
  assert_eq(decoded.results[0].targets[0].remaining_path_index, 0xFFFF_FFFFL)
  assert_eq(
    decoded.results[0].targets[1].target_id.namespace_uri,
    Some("urn:moonbit:moon-opcua-client:test"),
  )
  assert_eq(decoded.results[0].targets[1].target_id.server_index, Some(4L))
  assert_eq(decoded.results[1].status_code, 0x8034_0000L) // Bad_NodeIdUnknown
  assert_true(decoded.results[1].targets.is_empty())
  assert_eq(decoded.results[2].status_code, 0x806F_0000L) // Bad_NoMatch
  assert_true(decoded.results[2].targets.is_empty())
  assert_eq(decoded.results[3].status_code, 0x8060_0000L) // Bad_BrowseNameInvalid
  assert_eq(decoded.diagnostics.length(), 1)
  assert_eq(decoded.diagnostics[0].symbolic_id, Some(7))
}

///|
test "TranslateBrowsePaths response decoder reports exact fixture errors" {
  let wrong = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 554L).unwrap(),
  )
  assert_eq(
    decode_translate_browse_paths_to_node_ids_response(wrong, 0),
    Err(
      "services: expected TranslateBrowsePathsToNodeIdsResponse binary TypeId 557, got ns=0;i=554",
    ),
  )
  let header = ResponseHeader::{
    timestamp: 0L,
    request_handle: 1L,
    service_result: 0L,
    string_table: [],
  }
  let header_only = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 557L).unwrap(),
  )
  header_only.append(encode_response_header(header))
  assert_eq(
    decode_translate_browse_paths_to_node_ids_response(header_only, 0),
    Err("uatcp: truncated UInt32"),
  )
  let null_results = header_only.copy()
  push_translate_test_u32(null_results, 0xFFFF_FFFFL)
  assert_eq(
    decode_translate_browse_paths_to_node_ids_response(null_results, 0),
    Err("services: null or oversized TranslateBrowsePaths results array"),
  )
  let too_many_results = header_only.copy()
  push_translate_test_u32(too_many_results, 200_000L)
  assert_eq(
    decode_translate_browse_paths_to_node_ids_response(too_many_results, 0),
    Err(
      "services: TranslateBrowsePaths result count exceeds configured maximum",
    ),
  )
  let too_many_targets = header_only.copy()
  push_translate_test_u32(too_many_targets, 1L)
  push_translate_test_u32(too_many_targets, 0L) // status Good
  push_translate_test_u32(too_many_targets, 200_000L)
  assert_eq(
    decode_translate_browse_paths_to_node_ids_response(too_many_targets, 0),
    Err(
      "services: TranslateBrowsePaths target count exceeds configured maximum",
    ),
  )
  let truncated_target = header_only.copy()
  push_translate_test_u32(truncated_target, 1L)
  push_translate_test_u32(truncated_target, 0L)
  push_translate_test_u32(truncated_target, 1L)
  assert_eq(
    decode_translate_browse_paths_to_node_ids_response(truncated_target, 0),
    Err("uabinary: truncated ExpandedNodeId encoding mask"),
  )
}

///|
test "Browse and BrowseNext codecs remain unchanged alongside TranslateBrowsePaths" {
  let header = RequestHeader::anonymous(0L, 13L, 5000L).unwrap()
  let objects = @uabinary.numeric_node_id(0, 85L).unwrap()
  let browse = BrowseRequest::default_view(header, 0L, [forward_browse(objects)]).unwrap()
  let browse_wire = encode_browse_request(browse)
  let (browse_type, _) = @uabinary.decode_node_id(browse_wire, 0).unwrap()
  assert_eq(browse_type, @uabinary.numeric_node_id(0, 527L).unwrap())
  let next = BrowseNextRequest::new(header, false, [[1, 2]]).unwrap()
  let next_wire = encode_browse_next_request(next)
  let (next_type, _) = @uabinary.decode_node_id(next_wire, 0).unwrap()
  assert_eq(next_type, @uabinary.numeric_node_id(0, 533L).unwrap())
}
