///|
/// Direction used by one BrowseDescription.
#derive(Eq, Debug)
pub enum BrowseDirection {
  Forward
  Inverse
  Both
}

///|
/// Decode-time resource caps for Browse/BrowseNext payloads. A malicious or
/// faulty server must not be able to drive unbounded array allocation.
let max_browse_results : Int32 = 100_000

///|
let max_browse_references : Int32 = 100_000

///|
let max_continuation_point_bytes : Int32 = 65_535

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
/// BrowseNextRequest for consuming or releasing server continuation points.
#derive(Eq, Debug)
pub(all) struct BrowseNextRequest {
  request_header : RequestHeader
  release_continuation_points : Bool
  continuation_points : Array[Array[Int32]]
}

///|
pub fn BrowseNextRequest::new(
  request_header : RequestHeader,
  release_continuation_points : Bool,
  continuation_points : Array[Array[Int32]],
) -> Result[BrowseNextRequest, String] {
  if continuation_points.is_empty() {
    return Err("services: BrowseNext requires at least one continuation point")
  }
  for point in continuation_points {
    if point.is_empty() {
      return Err("services: BrowseNext continuation point must not be empty")
    }
  }
  Ok({ request_header, release_continuation_points, continuation_points, })
}

///|
/// OPC UA LocalizedText used by Browse reference descriptions.
#derive(Eq, Debug)
pub(all) struct LocalizedText {
  locale : String?
  text : String?
}

///|
/// One reference returned by Browse.
#derive(Eq, Debug)
pub(all) struct ReferenceDescription {
  reference_type_id : @uabinary.NodeId
  is_forward : Bool
  node_id : @uabinary.ExpandedNodeId
  browse_name : QualifiedName
  display_name : LocalizedText
  node_class : Int64
  type_definition : @uabinary.ExpandedNodeId
}

///|
/// Result for one requested BrowseDescription.
#derive(Eq, Debug)
pub(all) struct BrowseResult {
  status_code : Int64
  continuation_point : Array[Int32]?
  references : Array[ReferenceDescription]
}

///|
/// BrowseResponse service model. DiagnosticInfo entries are rejected until a
/// typed diagnostic model is available.
#derive(Eq, Debug)
pub(all) struct BrowseResponse {
  response_header : ResponseHeader
  results : Array[BrowseResult]
}

///|
/// Return continuation points with their result index. Keeping the index is
/// required because BrowseNext responses must be paired with the original
/// BrowseDescription rather than treated as an unordered token bag.
pub fn BrowseResponse::pending_continuations(
  self : BrowseResponse,
) -> Array[(Int32, Array[Int32])] {
  let out : Array[(Int32, Array[Int32])] = []
  for i in 0..<self.results.length() {
    match self.results[i].continuation_point {
      Some(bytes) if !bytes.is_empty() => out.push((i, bytes.copy()))
      _ => ()
    }
  }
  out
}

///|
/// BrowseNextResponse service model (Part 4 §5.8.3). It reuses the same
/// BrowseResult layout as BrowseResponse; diagnostic entries are rejected
/// until a typed diagnostic model is available.
#derive(Eq, Debug)
pub(all) struct BrowseNextResponse {
  response_header : ResponseHeader
  results : Array[BrowseResult]
}

///|
/// Return continuation points with their result index, matching the original
/// BrowseDescription order. The index keeps each server cursor bound to the
/// node that produced it instead of treating tokens as an unordered bag.
pub fn BrowseNextResponse::pending_continuations(
  self : BrowseNextResponse,
) -> Array[(Int32, Array[Int32])] {
  let out : Array[(Int32, Array[Int32])] = []
  for i in 0..<self.results.length() {
    match self.results[i].continuation_point {
      Some(bytes) if !bytes.is_empty() => out.push((i, bytes.copy()))
      _ => ()
    }
  }
  out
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
/// Encode TypeId 533 and BrowseNextRequest.
pub fn encode_browse_next_request(value : BrowseNextRequest) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 533L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  out.push(if value.release_continuation_points { 1 } else { 0 })
  push_browse_u32(out, value.continuation_points.length().to_int64())
  for point in value.continuation_points {
    push_browse_u32(out, point.length().to_int64())
    out.append(point)
  }
  out
}

///|
/// Decode TypeId 530 and all BrowseResult / ReferenceDescription entries.
pub fn decode_browse_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(BrowseResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 530L).unwrap() {
    return Err("services: expected BrowseResponse binary TypeId 530")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (results, position) = match decode_browse_result_array(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (diagnostic_count, end) = match
    read_browse_array_length(data, position, "Browse diagnostics", true) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if diagnostic_count != 0 {
    return Err("services: BrowseResponse DiagnosticInfo is not implemented")
  }
  Ok(({ response_header, results, }, end))
}

///|
/// Decode TypeId 531 and the BrowseNextResult list. Results keep the order of
/// the continuation points supplied in the BrowseNextRequest.
pub fn decode_browse_next_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(BrowseNextResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 531L).unwrap() {
    return Err("services: expected BrowseNextResponse binary TypeId 531")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (results, position) = match decode_browse_result_array(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (diagnostic_count, end) = match
    read_browse_array_length(data, position, "BrowseNext diagnostics", true) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if diagnostic_count != 0 {
    return Err("services: BrowseNextResponse DiagnosticInfo is not implemented")
  }
  Ok(({ response_header, results, }, end))
}

///|
/// Shared BrowseResult list decoder for BrowseResponse (530) and
/// BrowseNextResponse (531). Enforces per-list and per-result reference caps.
fn decode_browse_result_array(
  data : Array[Int32],
  start : Int32,
) -> Result[(Array[BrowseResult], Int32), String] {
  let (count, first_result) = match
    read_browse_array_length(data, start, "Browse results", false) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if count > max_browse_results {
    return Err("services: Browse result count exceeds configured maximum")
  }
  let mut position = first_result
  let results : Array[BrowseResult] = []
  for _ in 0..<count {
    let (status_code, p3) = match @uatcp.read_u32_le(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (continuation_point, p4) = match read_browse_bytes(data, p3) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (reference_count, p5) = match
      read_browse_array_length(data, p4, "Browse references", true) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if reference_count > max_browse_references {
      return Err("services: Browse reference count exceeds configured maximum")
    }
    position = p5
    let references : Array[ReferenceDescription] = []
    for _ in 0..<reference_count {
      let (reference_type_id, r1) = match
        @uabinary.decode_node_id(data, position) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      let (is_forward, r2) = match read_browse_bool(data, r1) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      let (node_id, r3) = match @uabinary.decode_expanded_node_id(data, r2) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      let (browse_name, r4) = match read_browse_qualified_name(data, r3) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      let (display_name, r5) = match read_browse_localized_text(data, r4) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      let (node_class, r6) = match @uatcp.read_u32_le(data, r5) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      let (type_definition, r7) = match
        @uabinary.decode_expanded_node_id(data, r6) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      references.push({
        reference_type_id,
        is_forward,
        node_id,
        browse_name,
        display_name,
        node_class,
        type_definition,
      })
      position = r7
    }
    results.push({ status_code, continuation_point, references, })
  }
  Ok((results, position))
}

///|
fn read_browse_bool(
  data : Array[Int32],
  start : Int32,
) -> Result[(Bool, Int32), String] {
  if start < 0 || start >= data.length() {
    return Err("services: truncated Browse Boolean")
  }
  match data[start] {
    0 => Ok((false, start + 1))
    1 => Ok((true, start + 1))
    _ => Err("services: Browse Boolean must be 0 or 1")
  }
}

///|
fn read_browse_bytes(
  data : Array[Int32],
  start : Int32,
) -> Result[(Array[Int32]?, Int32), String] {
  let (length, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if length == 0xFFFF_FFFFL {
    return Ok((None, next))
  }
  if length > max_continuation_point_bytes.to_int64() ||
    next + length.to_int() > data.length() {
    return Err("services: invalid Browse ByteString length")
  }
  let out : Array[Int32] = []
  for i in next..<(next + length.to_int()) {
    out.push(data[i])
  }
  Ok((Some(out), next + length.to_int()))
}

///|
fn read_browse_array_length(
  data : Array[Int32],
  start : Int32,
  field : String,
  null_as_empty : Bool,
) -> Result[(Int32, Int32), String] {
  let (length, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if length == 0xFFFF_FFFFL && null_as_empty {
    return Ok((0, next))
  }
  if length > 0x7FFF_FFFFL {
    return Err("services: null or oversized " + field + " array")
  }
  Ok((length.to_int(), next))
}

///|
fn read_browse_qualified_name(
  data : Array[Int32],
  start : Int32,
) -> Result[(QualifiedName, Int32), String] {
  if start < 0 || start + 2 > data.length() {
    return Err("services: truncated Browse QualifiedName namespace")
  }
  let namespace_index = data[start] | (data[start + 1] << 8)
  let (name, end) = match @uatcp.read_string(data, start + 2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(({ namespace_index, name, }, end))
}

///|
fn read_browse_optional_string(
  data : Array[Int32],
  start : Int32,
) -> Result[(String?, Int32), String] {
  let (length, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if length == 0xFFFF_FFFFL {
    return Ok((None, next))
  }
  if length > 0x7FFF_FFFFL || next + length.to_int() > data.length() {
    return Err("services: invalid LocalizedText String length")
  }
  match @uatcp.utf8_decode(data, next, length.to_int()) {
    Err(e) => Err(e)
    Ok(value) => Ok((Some(value), next + length.to_int()))
  }
}

///|
fn read_browse_localized_text(
  data : Array[Int32],
  start : Int32,
) -> Result[(LocalizedText, Int32), String] {
  if start < 0 || start >= data.length() {
    return Err("services: truncated LocalizedText mask")
  }
  let mask = data[start]
  if (mask & 0xFC) != 0 {
    return Err("services: reserved LocalizedText mask bits are set")
  }
  let mut position = start + 1
  let mut locale : String? = None
  let mut text : String? = None
  if (mask & 0x01) != 0 {
    let decoded = match read_browse_optional_string(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    locale = decoded.0
    position = decoded.1
  }
  if (mask & 0x02) != 0 {
    let decoded = match read_browse_optional_string(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    text = decoded.0
    position = decoded.1
  }
  Ok(({ locale, text, }, position))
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
fn push_browse_string(out : Array[Int32], value : String) -> Unit {
  let bytes = @uatcp.utf8_encode(value)
  push_browse_u32(out, bytes.length().to_int64())
  out.append(bytes)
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
    Err("services: expected BrowseResponse binary TypeId 530"),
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
  }
  let response : BrowseResponse = {
    response_header: header,
    results: [
      { status_code: 0L, continuation_point: None, references: [], },
      { status_code: 0L, continuation_point: Some([1, 2, 3]), references: [], },
    ],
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
test "BrowseNextResponse decodes continued references and indexed CP" {
  let wire = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 531L).unwrap(),
  )
  wire.append(
    encode_response_header({
      timestamp: 0L,
      request_handle: 8L,
      service_result: 0L,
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
    Err("services: expected BrowseNextResponse binary TypeId 531"),
  )
}

///|
test "BrowseNextResponse rejects truncated result list and oversized counts" {
  // TypeId + header only: the results length UInt32 is missing.
  let header_only = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 531L).unwrap(),
  )
  header_only.append(
    encode_response_header({
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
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
    @uabinary.numeric_node_id(0, 531L).unwrap(),
  )
  wire.append(
    encode_response_header({
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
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
