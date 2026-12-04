///|
/// Direction used by one BrowseDescription.
#derive(Eq, Debug)
pub enum BrowseDirection {
  Forward
  Inverse
  Both
}

///|
/// One node and reference filter in a Browse request.
#derive(Eq, Debug)
pub(all) struct BrowseDescription {
  node_id : @uabinary.NodeId
  browse_direction : BrowseDirection
  reference_type_id : @uabinary.NodeId
  include_subtypes : Bool
  node_class_mask : Int64
  result_mask : Int64
}

///|
/// BrowseRequest without continuation-point follow-up.
#derive(Eq, Debug)
pub(all) struct BrowseRequest {
  request_header : RequestHeader
  view_id : @uabinary.NodeId
  view_timestamp : Int64
  view_version : Int64
  requested_max_references_per_node : Int64
  nodes_to_browse : Array[BrowseDescription]
}

///|
/// Build a request against the default server view.
pub fn BrowseRequest::default_view(
  request_header : RequestHeader,
  requested_max_references_per_node : Int64,
  nodes_to_browse : Array[BrowseDescription],
) -> Result[BrowseRequest, String] {
  if requested_max_references_per_node < 0L ||
    requested_max_references_per_node > 0xFFFF_FFFFL {
    return Err("services: maximum references per node is outside UInt32")
  }
  if nodes_to_browse.length() == 0 {
    return Err("services: Browse requires at least one node")
  }
  Ok({
    request_header,
    view_id: @uabinary.numeric_node_id(0, 0L).unwrap(),
    view_timestamp: 0L,
    view_version: 0L,
    requested_max_references_per_node,
    nodes_to_browse,
  })
}

///|
/// Convenient forward browse using the standard References type (i=31).
pub fn forward_browse(node_id : @uabinary.NodeId) -> BrowseDescription {
  {
    node_id,
    browse_direction: BrowseDirection::Forward,
    reference_type_id: @uabinary.numeric_node_id(0, 31L).unwrap(),
    include_subtypes: true,
    node_class_mask: 0L,
    result_mask: 0x3FL,
  }
}

///|
/// Encode TypeId 527 and BrowseRequest.
pub fn encode_browse_request(value : BrowseRequest) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 527L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  out.append(@uabinary.encode_node_id(value.view_id))
  push_browse_i64(out, value.view_timestamp)
  push_browse_u32(out, value.view_version)
  push_browse_u32(out, value.requested_max_references_per_node)
  push_browse_u32(out, value.nodes_to_browse.length().to_int64())
  for description in value.nodes_to_browse {
    out.append(@uabinary.encode_node_id(description.node_id))
    push_browse_u32(
      out,
      match description.browse_direction {
        BrowseDirection::Forward => 0L
        BrowseDirection::Inverse => 1L
        BrowseDirection::Both => 2L
      },
    )
    out.append(@uabinary.encode_node_id(description.reference_type_id))
    out.push(if description.include_subtypes { 1 } else { 0 })
    push_browse_u32(out, description.node_class_mask)
    push_browse_u32(out, description.result_mask)
  }
  out
}

///|
fn push_browse_u32(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("services: Browse UInt32 field is outside range")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_browse_i64(out : Array[Int32], value : Int64) -> Unit {
  let bits = value.reinterpret_as_uint64()
  for shift in [0, 8, 16, 24, 32, 40, 48, 56] {
    out.push(((bits >> shift) & 0xFFUL).to_int())
  }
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
