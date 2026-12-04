///|
/// Timestamp selection for Read responses.
#derive(Eq, Debug)
pub enum TimestampsToReturn {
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
