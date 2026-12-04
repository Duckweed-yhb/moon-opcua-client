///| Common response metadata used by the initial OPC UA client services.

///|
/// The first milestone supports an empty DiagnosticInfo, empty StringTable,
/// and null AdditionalHeader. Non-empty diagnostic extensions are rejected
/// explicitly rather than silently skipped.
#derive(Eq, Debug)
pub(all) struct ResponseHeader {
  timestamp : Int64
  request_handle : Int64
  service_result : Int64
}

///|
/// Encode the supported ResponseHeader subset.
pub fn encode_response_header(value : ResponseHeader) -> Array[Int32] {
  let out : Array[Int32] = []
  push_response_i64(out, value.timestamp)
  push_response_u32(out, value.request_handle)
  push_response_u32(out, value.service_result)
  out.push(0x00) // empty DiagnosticInfo encoding mask
  push_response_u32(out, 0L) // empty StringTable
  out.push(0x00) // null AdditionalHeader TypeId
  out.push(0x00)
  out.push(0x00) // ExtensionObject encoding: no body
  out
}

///|
/// Decode the supported ResponseHeader subset.
pub fn decode_response_header(
  data : Array[Int32],
  start : Int32,
) -> Result[(ResponseHeader, Int32), String] {
  let (timestamp, p1) = match read_response_i64(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (request_handle, p2) = match @uatcp.read_u32_le(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (service_result, p3) = match @uatcp.read_u32_le(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if p3 >= data.length() {
    return Err("services: truncated ServiceDiagnostics")
  }
  if data[p3] != 0 {
    return Err("services: non-empty ServiceDiagnostics is not implemented")
  }
  let (string_count, p4) = match @uatcp.read_u32_le(data, p3 + 1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if string_count != 0L {
    return Err("services: non-empty StringTable is not implemented")
  }
  let (_, p5) = match @uabinary.decode_node_id(data, p4) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if p5 >= data.length() {
    return Err("services: truncated response AdditionalHeader")
  }
  if data[p5] != 0 {
    return Err(
      "services: non-null response AdditionalHeader is not implemented",
    )
  }
  Ok(({ timestamp, request_handle, service_result, }, p5 + 1))
}

///|
fn push_response_u32(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("services: response UInt32 is outside its wire range")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_response_i64(out : Array[Int32], value : Int64) -> Unit {
  let bits = value.reinterpret_as_uint64()
  for shift in [0, 8, 16, 24, 32, 40, 48, 56] {
    out.push(((bits >> shift) & 0xFFUL).to_int())
  }
}

///|
fn read_response_i64(
  data : Array[Int32],
  start : Int32,
) -> Result[(Int64, Int32), String] {
  if start < 0 || start + 8 > data.length() {
    return Err("services: truncated response Int64")
  }
  let mut bits = 0UL
  for i in 0..<8 {
    bits = bits | (data[start + i].to_uint64() << (i * 8))
  }
  Ok((bits.reinterpret_as_int64(), start + 8))
}

///|
test "supported ResponseHeader subset roundtrips" {
  let header : ResponseHeader = {
    timestamp: 133_801_632_000_000_000L,
    request_handle: 17L,
    service_result: 0L,
  }
  let encoded = encode_response_header(header)
  assert_eq(decode_response_header(encoded, 0), Ok((header, encoded.length())))
}

///|
test "ResponseHeader rejects diagnostic extensions explicitly" {
  let header : ResponseHeader = {
    timestamp: 0L,
    request_handle: 1L,
    service_result: 0x8000_0000L,
  }
  let encoded = encode_response_header(header)
  encoded[16] = 1
  assert_eq(
    decode_response_header(encoded, 0),
    Err("services: non-empty ServiceDiagnostics is not implemented"),
  )
}
