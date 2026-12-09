///| Common response metadata used by the initial OPC UA client services.

///|
/// The supported ResponseHeader subset keeps an empty DiagnosticInfo and a
/// null AdditionalHeader; non-empty diagnostic extensions are still rejected
/// explicitly rather than silently skipped.
///
/// `string_table` carries the server's locale id list. It is decoded and kept
/// rather than required to be empty: open62541 answers CreateSession with a
/// non-empty table while asyncua and node-opcua send an empty one, so demanding
/// emptiness made the client fail against a conforming third stack.
#derive(Eq, Debug)
pub(all) struct ResponseHeader {
  timestamp : Int64
  request_handle : Int64
  service_result : Int64
  string_table : Array[String]
}

///|
/// Decode-time cap for the ResponseHeader locale list. A faulty or hostile
/// server must not be able to drive unbounded allocation from one header.
let max_response_string_table : Int32 = 4096

///|
/// Encode the supported ResponseHeader subset.
pub fn encode_response_header(value : ResponseHeader) -> Array[Int32] {
  let out : Array[Int32] = []
  push_response_i64(out, value.timestamp)
  push_response_u32(out, value.request_handle)
  push_response_u32(out, value.service_result)
  out.push(0x00) // empty DiagnosticInfo encoding mask
  push_response_u32(out, value.string_table.length().to_int64())
  for entry in value.string_table {
    let bytes = @uatcp.utf8_encode(entry)
    push_response_u32(out, bytes.length().to_int64())
    out.append(bytes)
  }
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
  let (string_count, p4_start) = match @uatcp.read_u32_le(data, p3 + 1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  // A null array (length -1) is a legal StringTable and means "no locales".
  // open62541 sends it that way; asyncua and node-opcua send length 0.
  let string_table : Array[String] = []
  let mut p4 = p4_start
  if string_count != 0xFFFF_FFFFL {
    if string_count > max_response_string_table.to_int64() {
      return Err("services: response StringTable exceeds the decode cap")
    }
    for _ in 0..<string_count.to_int() {
      // A null UA String (length -1) is legal inside the table; keep the slot
      // as an empty locale id instead of failing the whole header.
      let (raw_length, after_length) = match @uatcp.read_u32_le(data, p4) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      if raw_length == 0xFFFF_FFFFL {
        string_table.push("")
        p4 = after_length
        continue
      }
      let (entry, next) = match @uatcp.read_string(data, p4) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      string_table.push(entry)
      p4 = next
    }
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
  Ok(({ timestamp, request_handle, service_result, string_table, }, p5 + 1))
}

///|
/// Render a decoded TypeId so a mismatch says what actually arrived.
fn describe_type_id(id : @uabinary.NodeId) -> String {
  match id {
    Numeric(namespace_index~, identifier~) =>
      "ns=" + namespace_index.to_string() + ";i=" + identifier.to_string()
    String(namespace_index~, identifier~) =>
      "ns=" + namespace_index.to_string() + ";s=" + identifier
    Guid(namespace_index~, identifier~) =>
      "ns=" +
      namespace_index.to_string() +
      ";g=" +
      identifier.length().to_string() +
      " bytes"
    ByteString(namespace_index~, identifier~) =>
      "ns=" +
      namespace_index.to_string() +
      ";b=" +
      identifier.length().to_string() +
      " bytes"
  }
}

///|
/// A server may answer any request with ServiceFault (TypeId 397), whose body
/// is just a ResponseHeader. Report its StatusCode instead of leaving the
/// caller with an unexplained TypeId mismatch.
fn describe_service_fault(
  data : Array[Int32],
  start : Int32,
  type_id : @uabinary.NodeId,
) -> String {
  if type_id != @uabinary.numeric_node_id(0, 397L).unwrap() {
    return ""
  }
  match decode_response_header(data, start) {
    Ok((header, _)) =>
      " (ServiceFault service_result=" +
      format_status_code(header.service_result) +
      ")"
    Err(_) => " (ServiceFault with an undecodable ResponseHeader)"
  }
}

///|
/// StatusCodes are conventionally read in hex.
fn format_status_code(value : Int64) -> String {
  let bits = value.reinterpret_as_uint64()
  let digits = "0123456789ABCDEF"
  let mut out = "0x"
  for shift in [28, 24, 20, 16, 12, 8, 4, 0] {
    let nibble = ((bits >> shift) & 0xFUL).to_int()
    out = out + digits[nibble:nibble + 1].to_owned()
  }
  out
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
