///|
/// One node attribute written by Write.
#derive(Eq, Debug)
pub(all) struct WriteValue {
  node_id : @uabinary.NodeId
  attribute_id : Int64
  index_range : String
  value : @uabinary.DataValue
}

///|
/// WriteRequest service model. NodesToWrite order defines the positional
/// correspondence with WriteResponse results.
#derive(Eq, Debug)
pub(all) struct WriteRequest {
  request_header : RequestHeader
  nodes_to_write : Array[WriteValue]
}

///|
/// WriteResponse carries one StatusCode per written node, in request order, plus
/// the server's DiagnosticInfo array. Both are decoded; nothing the server sent
/// is dropped.
#derive(Eq, Debug)
pub(all) struct WriteResponse {
  response_header : ResponseHeader
  results : Array[Int64]
  diagnostics : Array[@uabinary.DiagnosticInfo]
}

///|
/// Write the Value attribute (AttributeId 13) without an index range.
pub fn write_value(
  node_id : @uabinary.NodeId,
  value : @uabinary.DataValue,
) -> WriteValue {
  { node_id, attribute_id: 13L, index_range: "", value, }
}

///|
/// Construct a Write request with input validation.
pub fn WriteRequest::new(
  request_header : RequestHeader,
  nodes_to_write : Array[WriteValue],
) -> Result[WriteRequest, String] {
  if nodes_to_write.length() == 0 {
    return Err("services: Write requires at least one node")
  }
  Ok({ request_header, nodes_to_write, })
}

///|
/// Match a WriteResponse back to this request. OPC UA defines positional
/// correspondence between `nodesToWrite` and `results`; this helper rejects
/// a response with a different result count before application code consumes
/// any StatusCode.
pub fn WriteRequest::pair_response(
  self : WriteRequest,
  response : WriteResponse,
) -> Result[Array[Int64], String] {
  if response.results.length() != self.nodes_to_write.length() {
    return Err(
      "services: WriteResponse result count " +
      response.results.length().to_string() +
      " does not match request count " +
      self.nodes_to_write.length().to_string(),
    )
  }
  Ok(response.results)
}

///|
/// Encode TypeId 673 and WriteRequest.
pub fn encode_write_request(value : WriteRequest) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 673L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  push_write_u32(out, value.nodes_to_write.length().to_int64())
  for item in value.nodes_to_write {
    out.append(@uabinary.encode_node_id(item.node_id))
    push_write_u32(out, item.attribute_id)
    push_write_string(out, item.index_range)
    out.append(@uabinary.encode_data_value(item.value))
  }
  out
}

///|
/// Encode TypeId 676 and a WriteResponse.
/// This helper is primarily useful for deterministic protocol fixtures and
/// mock-server tests.
pub fn encode_write_response(value : WriteResponse) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 676L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_write_u32(out, value.results.length().to_int64())
  for result in value.results {
    push_write_u32(out, result)
  }
  out.append(@uabinary.encode_diagnostic_info_array(value.diagnostics))
  out
}

///|
/// Decode TypeId 676 and return the per-node StatusCode results. The result
/// order matches the WriteValue order in the corresponding request.
pub fn decode_write_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(WriteResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 676L).unwrap() {
    return Err(
      "services: expected WriteResponse binary TypeId 676, got " +
      describe_type_id(type_id) +
      describe_service_fault(data, p1, type_id),
    )
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (result_count, first_result) = match
    read_write_array_length(data, p2, "Write results") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut position = first_result
  let results : Array[Int64] = []
  for _ in 0..<result_count {
    let (status, next) = match @uatcp.read_u32_le(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    results.push(status)
    position = next
  }
  let (diagnostic_count, diagnostic_start) = match
    read_write_array_length(data, position, "Write diagnostics") {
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
fn push_write_u32(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("services: Write UInt32 field is outside range")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_write_string(out : Array[Int32], value : String) -> Unit {
  let bytes = @uatcp.utf8_encode(value)
  push_write_u32(out, bytes.length().to_int64())
  out.append(bytes)
}

///|
fn read_write_array_length(
  data : Array[Int32],
  start : Int32,
  field : String,
) -> Result[(Int32, Int32), String] {
  let (length, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if length == 0xFFFF_FFFFL {
    // A null array is the spec's encoding of "no elements"; open62541 uses it
    // where asyncua and node-opcua send an explicit zero length.
    return Ok((0, next))
  }
  if length > 0x7FFF_FFFFL {
    return Err("services: oversized " + field + " array")
  }
  Ok((length.to_int(), next))
}
