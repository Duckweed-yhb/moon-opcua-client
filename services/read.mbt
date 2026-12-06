///|
/// Timestamp selection for Read responses.
#derive(Eq, Debug)
pub(all) enum TimestampsToReturn {
  Source
  Server
  Both
  Neither
}

///|
/// QualifiedName used for the optional data-encoding field.
#derive(Eq, Debug)
pub(all) struct QualifiedName {
  namespace_index : Int32
  name : String
}

///|
/// One node attribute requested by Read.
#derive(Eq, Debug)
pub(all) struct ReadValueId {
  node_id : @uabinary.NodeId
  attribute_id : Int64
  index_range : String
  data_encoding : QualifiedName
}

///|
/// ReadRequest service model.
#derive(Eq, Debug)
pub(all) struct ReadRequest {
  request_header : RequestHeader
  max_age : Double
  timestamps_to_return : TimestampsToReturn
  nodes_to_read : Array[ReadValueId]
}

///|
/// ReadResponse service model. DiagnosticInfo entries are intentionally kept
/// outside this focused client milestone; the decoder rejects non-empty
/// diagnostic arrays instead of silently discarding server information.
#derive(Eq, Debug)
pub(all) struct ReadResponse {
  response_header : ResponseHeader
  results : Array[@uabinary.DataValue]
}

///|
/// A decoded value paired with the exact node and attribute that requested it.
/// Pairing is performed only after cardinality validation, preventing a short
/// or oversized server response from being silently associated with the wrong
/// node.
#derive(Eq, Debug)
pub(all) struct ReadResult {
  node_id : @uabinary.NodeId
  attribute_id : Int64
  data_value : @uabinary.DataValue
}

///|
/// Read the Value attribute (AttributeId 13) without an index range or custom
/// data encoding.
pub fn read_value(node_id : @uabinary.NodeId) -> ReadValueId {
  {
    node_id,
    attribute_id: 13L,
    index_range: "",
    data_encoding: { namespace_index: 0, name: "", },
  }
}

///|
/// Construct a Read request with input validation.
pub fn ReadRequest::new(
  request_header : RequestHeader,
  max_age : Double,
  timestamps_to_return : TimestampsToReturn,
  nodes_to_read : Array[ReadValueId],
) -> Result[ReadRequest, String] {
  if max_age < 0.0 {
    return Err("services: Read max_age cannot be negative")
  }
  if nodes_to_read.length() == 0 {
    return Err("services: Read requires at least one node")
  }
  Ok({ request_header, max_age, timestamps_to_return, nodes_to_read, })
}

///|
/// Match an ordered ReadResponse back to this request.
///
/// OPC UA defines positional correspondence between `nodesToRead` and
/// `results`. This helper makes that invariant explicit and rejects a response
/// with a different result count before application code consumes any value.
pub fn ReadRequest::pair_response(
  self : ReadRequest,
  response : ReadResponse,
) -> Result[Array[ReadResult], String] {
  if response.results.length() != self.nodes_to_read.length() {
    return Err(
      "services: ReadResponse result count " +
      response.results.length().to_string() +
      " does not match request count " +
      self.nodes_to_read.length().to_string(),
    )
  }
  let paired : Array[ReadResult] = []
  for i = 0; i < self.nodes_to_read.length(); i = i + 1 {
    let request = self.nodes_to_read[i]
    paired.push({
      node_id: request.node_id,
      attribute_id: request.attribute_id,
      data_value: response.results[i],
    })
  }
  Ok(paired)
}

///|
/// Encode TypeId 631 and ReadRequest.
pub fn encode_read_request(value : ReadRequest) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 631L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  push_read_double(out, value.max_age)
  push_read_u32(
    out,
    match value.timestamps_to_return {
      TimestampsToReturn::Source => 0L
      TimestampsToReturn::Server => 1L
      TimestampsToReturn::Both => 2L
      TimestampsToReturn::Neither => 3L
    },
  )
  push_read_u32(out, value.nodes_to_read.length().to_int64())
  for item in value.nodes_to_read {
    out.append(@uabinary.encode_node_id(item.node_id))
    push_read_u32(out, item.attribute_id)
    push_read_string(out, item.index_range)
    if item.data_encoding.namespace_index < 0 ||
      item.data_encoding.namespace_index > 0xFFFF {
      abort("services: QualifiedName namespace index is outside UInt16")
    }
    out.push(item.data_encoding.namespace_index & 0xFF)
    out.push((item.data_encoding.namespace_index >> 8) & 0xFF)
    push_read_string(out, item.data_encoding.name)
  }
  out
}

///|
/// Encode TypeId 634 and a ReadResponse with an empty diagnostic array.
/// This helper is primarily useful for deterministic protocol fixtures and
/// mock-server tests.
pub fn encode_read_response(value : ReadResponse) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 634L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_read_u32(out, value.results.length().to_int64())
  for result in value.results {
    out.append(@uabinary.encode_data_value(result))
  }
  // DiagnosticInfos[]
  push_read_u32(out, 0L)
  out
}

///|
/// Decode TypeId 634 and return all DataValue results. The result order is the
/// same as the ReadValueId order in the corresponding request.
pub fn decode_read_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(ReadResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 634L).unwrap() {
    return Err("services: expected ReadResponse binary TypeId 634")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (result_count, first_result) = match
    read_read_array_length(data, p2, "Read results") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut position = first_result
  let results : Array[@uabinary.DataValue] = []
  for _ in 0..<result_count {
    let (result, next) = match @uabinary.decode_data_value(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    results.push(result)
    position = next
  }
  let (diagnostic_count, end) = match
    read_read_array_length(data, position, "Read diagnostics") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if diagnostic_count != 0 {
    return Err("services: ReadResponse DiagnosticInfo is not implemented")
  }
  Ok(({ response_header, results, }, end))
}

///|
fn push_read_u32(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("services: Read UInt32 field is outside range")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_read_double(out : Array[Int32], value : Double) -> Unit {
  let bits = value.reinterpret_as_uint64()
  for shift in [0, 8, 16, 24, 32, 40, 48, 56] {
    out.push(((bits >> shift) & 0xFFUL).to_int())
  }
}

///|
fn push_read_string(out : Array[Int32], value : String) -> Unit {
  let bytes = @uatcp.utf8_encode(value)
  push_read_u32(out, bytes.length().to_int64())
  out.append(bytes)
}

///|
fn read_read_array_length(
  data : Array[Int32],
  start : Int32,
  field : String,
) -> Result[(Int32, Int32), String] {
  let (length, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if length > 0x7FFF_FFFFL {
    return Err("services: null or oversized " + field + " array")
  }
  Ok((length.to_int(), next))
}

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
    response_header: { timestamp: 0L, request_handle: 17L, service_result: 0L, },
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
    Err("services: expected ReadResponse binary TypeId 634"),
  )
  let response : ReadResponse = {
    response_header: { timestamp: 0L, request_handle: 1L, service_result: 0L, },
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
    response_header: { timestamp: 0L, request_handle: 9L, service_result: 0L, },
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
    response_header: { timestamp: 0L, request_handle: 10L, service_result: 0L, },
    results: [],
  }
  assert_eq(
    request.pair_response(response),
    Err("services: ReadResponse result count 0 does not match request count 1"),
  )
}
