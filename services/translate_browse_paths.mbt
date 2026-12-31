///|
/// Decode-time and request-side caps for TranslateBrowsePathsToNodeIds
/// payloads. A malicious or faulty peer must not drive unbounded allocation.
let max_translate_browse_paths : Int32 = 100_000

///|
let max_translate_path_elements : Int32 = 100_000

///|
let max_translate_results : Int32 = 100_000

///|
let max_translate_targets : Int32 = 100_000

///|
/// One step of a RelativePath (OPC 10000-4 §7.30, referenced by §5.8.4).
///
/// `reference_type_id` identifies the ReferenceType to follow; a null NodeId
/// (ns=0;i=0) includes all References and ignores `include_subtypes`.
/// `is_inverse` selects inverse (true) or forward (false) references.
/// `target_name` is the BrowseName of the target node. For this service the
/// last element shall always specify a targetName (§5.8.4); the same rule is
/// applied to every element because earlier empty names cannot identify a
/// target BrowseName.
#derive(Eq, Debug)
pub(all) struct RelativePathElement {
  reference_type_id : @uabinary.NodeId
  is_inverse : Bool
  include_subtypes : Bool
  target_name : QualifiedName
}

///|
/// Ordered sequence of RelativePathElement steps (OPC 10000-4 §7.30).
/// The element list shall not be empty.
#derive(Eq, Debug)
pub(all) struct RelativePath {
  elements : Array[RelativePathElement]
}

///|
/// One starting node plus the RelativePath to translate.
#derive(Eq, Debug)
pub(all) struct BrowsePath {
  starting_node : @uabinary.NodeId
  relative_path : RelativePath
}

///|
/// TranslateBrowsePathsToNodeIdsRequest service model (Part 4 §5.8.4).
#derive(Eq, Debug)
pub(all) struct TranslateBrowsePathsToNodeIdsRequest {
  request_header : RequestHeader
  browse_paths : Array[BrowsePath]
}

///|
/// Build a validated TranslateBrowsePathsToNodeIds request.
///
/// OPC 10000-4 §5.8.4 Table 40 requires at least one BrowsePath. Table 42
/// reports Bad_NothingToDo for an empty relativePath and Bad_BrowseNameInvalid
/// when a TargetName is missing, so both are rejected locally before any bytes
/// reach the wire. A null ReferenceTypeId is legal and means "any Reference".
pub fn TranslateBrowsePathsToNodeIdsRequest::new(
  request_header : RequestHeader,
  browse_paths : Array[BrowsePath],
) -> Result[TranslateBrowsePathsToNodeIdsRequest, String] {
  if browse_paths.is_empty() {
    return Err(
      "services: TranslateBrowsePathsToNodeIds requires at least one browse path",
    )
  }
  if browse_paths.length() > max_translate_browse_paths {
    return Err(
      "services: TranslateBrowsePathsToNodeIds accepts at most 100000 browse paths",
    )
  }
  for path in browse_paths {
    match validate_translate_browse_path(path) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  Ok({ request_header, browse_paths, })
}

///|
fn validate_translate_browse_path(path : BrowsePath) -> Result[Unit, String] {
  let elements = path.relative_path.elements
  if elements.is_empty() {
    return Err(
      "services: TranslateBrowsePathsToNodeIds relative path must not be empty",
    )
  }
  if elements.length() > max_translate_path_elements {
    return Err(
      "services: TranslateBrowsePathsToNodeIds accepts at most 100000 elements per relative path",
    )
  }
  for element in elements {
    match validate_translate_target_name(element.target_name) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  Ok(())
}

///|
fn validate_translate_target_name(
  target_name : QualifiedName,
) -> Result[Unit, String] {
  if target_name.namespace_index < 0 || target_name.namespace_index > 0xFFFF {
    return Err("services: QualifiedName namespace index is outside UInt16")
  }
  if target_name.name.is_empty() {
    return Err(
      "services: TranslateBrowsePathsToNodeIds target name must not be null",
    )
  }
  Ok(())
}

///|
/// One target returned for a BrowsePath.
///
/// `remaining_path_index` is the Index (UInt32) of the first unprocessed
/// element; it is 0xFFFFFFFF when all elements were processed.
#derive(Eq, Debug)
pub(all) struct BrowsePathTarget {
  target_id : @uabinary.ExpandedNodeId
  remaining_path_index : Int64
}

///|
/// Result for one requested BrowsePath.
#derive(Eq, Debug)
pub(all) struct BrowsePathResult {
  status_code : Int64
  targets : Array[BrowsePathTarget]
}

///|
/// TranslateBrowsePathsToNodeIdsResponse service model (Part 4 §5.8.4). The
/// server's DiagnosticInfo array is decoded and exposed alongside the results.
#derive(Eq, Debug)
pub(all) struct TranslateBrowsePathsToNodeIdsResponse {
  response_header : ResponseHeader
  results : Array[BrowsePathResult]
  diagnostics : Array[@uabinary.DiagnosticInfo]
}

///|
/// Encode TypeId 554 and TranslateBrowsePathsToNodeIdsRequest.
pub fn encode_translate_browse_paths_to_node_ids_request(
  value : TranslateBrowsePathsToNodeIdsRequest,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 554L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  push_translate_u32(out, value.browse_paths.length().to_int64())
  for path in value.browse_paths {
    out.append(@uabinary.encode_node_id(path.starting_node))
    let elements = path.relative_path.elements
    push_translate_u32(out, elements.length().to_int64())
    for element in elements {
      out.append(@uabinary.encode_node_id(element.reference_type_id))
      out.push(if element.is_inverse { 1 } else { 0 })
      out.push(if element.include_subtypes { 1 } else { 0 })
      push_translate_qualified_name(out, element.target_name)
    }
  }
  out
}

///|
/// Decode TypeId 554 and TranslateBrowsePathsToNodeIdsRequest. This mirrors
/// the encoder for deterministic fixtures and round-trip tests.
pub fn decode_translate_browse_paths_to_node_ids_request(
  data : Array[Int32],
  start : Int32,
) -> Result[(TranslateBrowsePathsToNodeIdsRequest, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 554L).unwrap() {
    return Err(
      "services: expected TranslateBrowsePathsToNodeIdsRequest binary TypeId 554, got " +
      describe_type_id(type_id) +
      describe_service_fault(data, p1, type_id),
    )
  }
  let (request_header, p2) = match decode_request_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (path_count, p3) = match
    read_browse_array_length(
      data, p2, "TranslateBrowsePaths browse paths", false,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if path_count == 0 {
    return Err(
      "services: TranslateBrowsePathsToNodeIds requires at least one browse path",
    )
  }
  if path_count > max_translate_browse_paths {
    return Err(
      "services: TranslateBrowsePathsToNodeIds accepts at most 100000 browse paths",
    )
  }
  let mut position = p3
  let browse_paths : Array[BrowsePath] = []
  for _ in 0..<path_count {
    let (starting_node, p4) = match @uabinary.decode_node_id(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (element_count, p5) = match
      read_browse_array_length(data, p4, "TranslateBrowsePaths elements", false) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if element_count == 0 {
      return Err(
        "services: TranslateBrowsePathsToNodeIds relative path must not be empty",
      )
    }
    if element_count > max_translate_path_elements {
      return Err(
        "services: TranslateBrowsePathsToNodeIds accepts at most 100000 elements per relative path",
      )
    }
    position = p5
    let elements : Array[RelativePathElement] = []
    for _ in 0..<element_count {
      let (reference_type_id, e1) = match
        @uabinary.decode_node_id(data, position) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      let (is_inverse, e2) = match read_translate_bool(data, e1) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      let (include_subtypes, e3) = match read_translate_bool(data, e2) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      let (target_name, e4) = match read_translate_qualified_name(data, e3) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      match validate_translate_target_name(target_name) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
      elements.push({
        reference_type_id,
        is_inverse,
        include_subtypes,
        target_name,
      })
      position = e4
    }
    browse_paths.push({ starting_node, relative_path: { elements, }, })
  }
  Ok(({ request_header, browse_paths, }, position))
}

///|
/// Decode TypeId 557 and every BrowsePathResult / BrowsePathTarget entry.
pub fn decode_translate_browse_paths_to_node_ids_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(TranslateBrowsePathsToNodeIdsResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 557L).unwrap() {
    return Err(
      "services: expected TranslateBrowsePathsToNodeIdsResponse binary TypeId 557, got " +
      describe_type_id(type_id) +
      describe_service_fault(data, p1, type_id),
    )
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (result_count, p3) = match
    read_browse_array_length(data, p2, "TranslateBrowsePaths results", false) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if result_count > max_translate_results {
    return Err(
      "services: TranslateBrowsePaths result count exceeds configured maximum",
    )
  }
  let mut position = p3
  let results : Array[BrowsePathResult] = []
  for _ in 0..<result_count {
    let (status_code, p4) = match @uatcp.read_u32_le(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (target_count, p5) = match
      read_browse_array_length(data, p4, "TranslateBrowsePaths targets", true) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if target_count > max_translate_targets {
      return Err(
        "services: TranslateBrowsePaths target count exceeds configured maximum",
      )
    }
    position = p5
    let targets : Array[BrowsePathTarget] = []
    for _ in 0..<target_count {
      let (target_id, t1) = match
        @uabinary.decode_expanded_node_id(data, position) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      let (remaining_path_index, t2) = match @uatcp.read_u32_le(data, t1) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      targets.push({ target_id, remaining_path_index, })
      position = t2
    }
    results.push({ status_code, targets, })
  }
  let (diagnostic_count, diagnostic_start) = match
    read_browse_array_length(
      data, position, "TranslateBrowsePaths diagnostics", true,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (diagnostics, response_end) = match
    @uabinary.decode_diagnostic_info_array(
      data, diagnostic_start, diagnostic_count,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(({ response_header, results, diagnostics, }, response_end))
}

///|
/// Encode TypeId 557 and a TranslateBrowsePathsToNodeIdsResponse. This helper
/// supports deterministic protocol fixtures and white-box round-trip tests.
pub fn encode_translate_browse_paths_to_node_ids_response(
  value : TranslateBrowsePathsToNodeIdsResponse,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 557L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_translate_u32(out, value.results.length().to_int64())
  for result in value.results {
    push_translate_u32(out, result.status_code)
    push_translate_u32(out, result.targets.length().to_int64())
    for target in result.targets {
      out.append(encode_translate_expanded_node_id(target.target_id))
      push_translate_u32(out, target.remaining_path_index)
    }
  }
  out.append(@uabinary.encode_diagnostic_info_array(value.diagnostics))
  out
}

///|
fn read_translate_bool(
  data : Array[Int32],
  start : Int32,
) -> Result[(Bool, Int32), String] {
  if start < 0 || start >= data.length() {
    return Err("services: truncated TranslateBrowsePaths Boolean")
  }
  match data[start] {
    0 => Ok((false, start + 1))
    1 => Ok((true, start + 1))
    _ => Err("services: TranslateBrowsePaths Boolean must be 0 or 1")
  }
}

///|
fn read_translate_qualified_name(
  data : Array[Int32],
  start : Int32,
) -> Result[(QualifiedName, Int32), String] {
  if start < 0 || start + 2 > data.length() {
    return Err(
      "services: truncated TranslateBrowsePaths QualifiedName namespace",
    )
  }
  let namespace_index = data[start] | (data[start + 1] << 8)
  let (name, end) = match @uatcp.read_string(data, start + 2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(({ namespace_index, name, }, end))
}

///|
fn push_translate_qualified_name(
  out : Array[Int32],
  value : QualifiedName,
) -> Unit {
  if value.namespace_index < 0 || value.namespace_index > 0xFFFF {
    abort("services: QualifiedName namespace index is outside UInt16")
  }
  out.push(value.namespace_index & 0xFF)
  out.push((value.namespace_index >> 8) & 0xFF)
  let bytes = @uatcp.utf8_encode(value.name)
  push_translate_u32(out, bytes.length().to_int64())
  out.append(bytes)
}

///|
fn encode_translate_expanded_node_id(
  value : @uabinary.ExpandedNodeId,
) -> Array[Int32] {
  let node_bytes = @uabinary.encode_node_id(value.node_id)
  let mut mask = node_bytes[0] & 0x3F
  match value.namespace_uri {
    Some(_) => mask = mask | 0x80
    None => ()
  }
  match value.server_index {
    Some(_) => mask = mask | 0x40
    None => ()
  }
  let out : Array[Int32] = [mask]
  for i in 1..<node_bytes.length() {
    out.push(node_bytes[i])
  }
  match value.namespace_uri {
    Some(uri) => {
      let bytes = @uatcp.utf8_encode(uri)
      push_translate_u32(out, bytes.length().to_int64())
      out.append(bytes)
    }
    None => ()
  }
  match value.server_index {
    Some(index) => push_translate_u32(out, index)
    None => ()
  }
  out
}

///|
fn push_translate_u32(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("services: TranslateBrowsePaths UInt32 field is outside range")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}
