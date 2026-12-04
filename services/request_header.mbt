///|
/// Common OPC UA RequestHeader used by service requests.
#derive(Eq, Debug)
pub(all) struct RequestHeader {
  authentication_token : @uabinary.NodeId
  timestamp : Int64
  request_handle : Int64
  return_diagnostics : Int64
  audit_entry_id : String
  timeout_hint : Int64
}

///|
/// Construct the common unauthenticated header used before Session activation.
pub fn RequestHeader::anonymous(
  timestamp : Int64,
  request_handle : Int64,
  timeout_hint : Int64,
) -> Result[RequestHeader, String] {
  if request_handle < 0L || request_handle > 0xFFFF_FFFFL {
    return Err("services: request handle is outside UInt32")
  }
  if timeout_hint < 0L || timeout_hint > 0xFFFF_FFFFL {
    return Err("services: timeout hint is outside UInt32")
  }
  Ok({
    authentication_token: @uabinary.numeric_node_id(0, 0L).unwrap(),
    timestamp,
    request_handle,
    return_diagnostics: 0L,
    audit_entry_id: "",
    timeout_hint,
  })
}

///|
/// Encode RequestHeader and a null AdditionalHeader ExtensionObject.
pub fn encode_request_header(value : RequestHeader) -> Array[Int32] {
  let out : Array[Int32] = []
  out.append(@uabinary.encode_node_id(value.authentication_token))
  push_i64_le(out, value.timestamp)
  push_u32_le(out, value.request_handle)
  push_u32_le(out, value.return_diagnostics)
  push_string(out, value.audit_entry_id)
  push_u32_le(out, value.timeout_hint)
  // AdditionalHeader: null TypeId NodeId followed by ExtensionObject encoding 0.
  out.push(0x00)
  out.push(0x00)
  out.push(0x00)
  out
}

///|
/// Decode RequestHeader. Non-null AdditionalHeader bodies are rejected until
/// ExtensionObject support is introduced.
pub fn decode_request_header(
  data : Array[Int32],
  start : Int32,
) -> Result[(RequestHeader, Int32), String] {
  let (authentication_token, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (timestamp, p2) = match read_i64_le(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (request_handle, p3) = match @uatcp.read_u32_le(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (return_diagnostics, p4) = match @uatcp.read_u32_le(data, p3) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (audit_entry_id, p5) = match @uatcp.read_string(data, p4) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (timeout_hint, p6) = match @uatcp.read_u32_le(data, p5) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (_, p7) = match @uabinary.decode_node_id(data, p6) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if p7 >= data.length() {
    return Err("services: truncated AdditionalHeader encoding")
  }
  if data[p7] != 0 {
    return Err("services: non-null AdditionalHeader is not implemented")
  }
  Ok(
    (
      {
        authentication_token,
        timestamp,
        request_handle,
        return_diagnostics,
        audit_entry_id,
        timeout_hint,
      },
      p7 + 1,
    ),
  )
}

///|
fn push_u32_le(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("services: UInt32 field is outside its wire range")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_i64_le(out : Array[Int32], value : Int64) -> Unit {
  let bits = value.reinterpret_as_uint64()
  for shift in [0, 8, 16, 24, 32, 40, 48, 56] {
    out.push(((bits >> shift) & 0xFFUL).to_int())
  }
}

///|
fn read_i64_le(
  data : Array[Int32],
  start : Int32,
) -> Result[(Int64, Int32), String] {
  if start < 0 || start + 8 > data.length() {
    return Err("services: truncated Int64")
  }
  let mut bits = 0UL
  for i in 0..<8 {
    bits = bits | (data[start + i].to_uint64() << (i * 8))
  }
  Ok((bits.reinterpret_as_int64(), start + 8))
}

///|
fn push_string(out : Array[Int32], value : String) -> Unit {
  let encoded = @uatcp.utf8_encode(value)
  push_u32_le(out, encoded.length().to_int64())
  out.append(encoded)
}

///|
test "anonymous RequestHeader roundtrips" {
  let header = RequestHeader::anonymous(133_801_632_000_000_000L, 7L, 5000L).unwrap()
  let encoded = encode_request_header(header)
  assert_eq(decode_request_header(encoded, 0), Ok((header, encoded.length())))
}

///|
test "RequestHeader preserves authentication token and audit id" {
  let header : RequestHeader = {
    authentication_token: @uabinary.numeric_node_id(2, 1234L).unwrap(),
    timestamp: -1L,
    request_handle: 0xFFFF_FFFFL,
    return_diagnostics: 0x3FFL,
    audit_entry_id: "gateway-启动",
    timeout_hint: 60_000L,
  }
  let encoded = encode_request_header(header)
  assert_eq(decode_request_header(encoded, 0), Ok((header, encoded.length())))
}

///|
test "RequestHeader rejects unsupported AdditionalHeader body" {
  let header = RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  let encoded = encode_request_header(header)
  encoded[encoded.length() - 1] = 1
  assert_eq(
    decode_request_header(encoded, 0),
    Err("services: non-null AdditionalHeader is not implemented"),
  )
}
