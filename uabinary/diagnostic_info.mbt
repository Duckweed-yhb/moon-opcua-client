///|
/// One decoded OPC UA DiagnosticInfo (Part 6 binary encoding). Every field is
/// optional because it carries its own EncodingMask bit, and
/// `inner_diagnostic_info` recurses once per bit 0x40.
#derive(Eq, Debug)
pub(all) struct DiagnosticInfo {
  symbolic_id : Int32?
  namespace_uri : Int32?
  localized_text : Int32?
  locale : Int32?
  additional_info : String?
  inner_status_code : Int64?
  inner_diagnostic_info : DiagnosticInfo?
}

///|
/// Deepest nested InnerDiagnosticInfo this decoder follows. One level deeper is
/// rejected with an explicit error instead of being truncated, which keeps
/// recursion bounded on a hostile response.
pub const MAX_DIAGNOSTIC_INFO_DEPTH : Int32 = 8

///|
/// An all-unset DiagnosticInfo, which encodes as a single zero mask byte.
pub fn empty_diagnostic_info() -> DiagnosticInfo {
  {
    symbolic_id: None,
    namespace_uri: None,
    localized_text: None,
    locale: None,
    additional_info: None,
    inner_status_code: None,
    inner_diagnostic_info: None,
  }
}

///|
/// Decode one DiagnosticInfo starting at `start` and return the position after
/// it. All seven fields are exposed; none is consumed only for wire position.
pub fn decode_diagnostic_info(
  data : Array[Int32],
  start : Int32,
) -> Result[(DiagnosticInfo, Int32), String] {
  decode_diagnostic_info_at(data, start, 0)
}

///|
fn decode_diagnostic_info_at(
  data : Array[Int32],
  start : Int32,
  depth : Int32,
) -> Result[(DiagnosticInfo, Int32), String] {
  if depth > MAX_DIAGNOSTIC_INFO_DEPTH {
    return Err(
      "uabinary: DiagnosticInfo nesting exceeds " +
      MAX_DIAGNOSTIC_INFO_DEPTH.to_string(),
    )
  }
  if start < 0 || start >= data.length() {
    return Err("uabinary: truncated DiagnosticInfo encoding mask")
  }
  let mask = data[start]
  if (mask & 0x80) != 0 {
    return Err("uabinary: reserved DiagnosticInfo encoding bit is set")
  }
  let mut position = start + 1
  let mut symbolic_id : Int32? = None
  if (mask & 0x01) != 0 {
    let (value, next) = match read_diagnostic_i32(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    symbolic_id = Some(value)
    position = next
  }
  let mut namespace_uri : Int32? = None
  if (mask & 0x02) != 0 {
    let (value, next) = match read_diagnostic_i32(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    namespace_uri = Some(value)
    position = next
  }
  let mut localized_text : Int32? = None
  if (mask & 0x04) != 0 {
    let (value, next) = match read_diagnostic_i32(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    localized_text = Some(value)
    position = next
  }
  let mut locale : Int32? = None
  if (mask & 0x08) != 0 {
    let (value, next) = match read_diagnostic_i32(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    locale = Some(value)
    position = next
  }
  let mut additional_info : String? = None
  if (mask & 0x10) != 0 {
    let (value, next) = match @uatcp.read_string(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    additional_info = Some(value)
    position = next
  }
  let mut inner_status_code : Int64? = None
  if (mask & 0x20) != 0 {
    let (value, next) = match @uatcp.read_u32_le(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    inner_status_code = Some(value)
    position = next
  }
  let mut inner_diagnostic_info : DiagnosticInfo? = None
  if (mask & 0x40) != 0 {
    let (value, next) = match
      decode_diagnostic_info_at(data, position, depth + 1) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    inner_diagnostic_info = Some(value)
    position = next
  }
  Ok(
    (
      {
        symbolic_id,
        namespace_uri,
        localized_text,
        locale,
        additional_info,
        inner_status_code,
        inner_diagnostic_info,
      },
      position,
    ),
  )
}

///|
/// Upper bound on how many DiagnosticInfo entries one response may carry, so a
/// hostile or broken server cannot drive unbounded decoding work.
pub const MAX_DIAGNOSTIC_INFO_ENTRIES : Int32 = 4096

///|
/// Decode `count` consecutive DiagnosticInfo entries starting at `start` and
/// return them with the position after the last one. Every service response
/// that carries a DiagnosticInfo array uses this, so the cap and the error text
/// stay in one place.
pub fn decode_diagnostic_info_array(
  data : Array[Int32],
  start : Int32,
  count : Int32,
) -> Result[(Array[DiagnosticInfo], Int32), String] {
  if count < 0 {
    return Err("uabinary: negative DiagnosticInfo count")
  }
  if count > MAX_DIAGNOSTIC_INFO_ENTRIES {
    return Err("uabinary: diagnostic array exceeds the decode cap")
  }
  let mut position = start
  let diagnostics : Array[DiagnosticInfo] = []
  for _ in 0..<count {
    let (diagnostic, next) = match decode_diagnostic_info(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    diagnostics.push(diagnostic)
    position = next
  }
  Ok((diagnostics, position))
}

///|
/// Encode a DiagnosticInfo array: the length prefix followed by each entry, so
/// a decoded response can be re-encoded by the fixture encoders.
pub fn encode_diagnostic_info_array(
  values : Array[DiagnosticInfo],
) -> Array[Int32] {
  let out : Array[Int32] = []
  push_diagnostic_u32(out, values.length().to_int64())
  for value in values {
    push_diagnostic_info(out, value, 0)
  }
  out
}

///|
/// Encode one DiagnosticInfo, including nested inner diagnostics. Used by
/// deterministic fixtures and the read-response encoder.
pub fn encode_diagnostic_info(value : DiagnosticInfo) -> Array[Int32] {
  let out : Array[Int32] = []
  push_diagnostic_info(out, value, 0)
  out
}

///|
fn push_diagnostic_info(
  out : Array[Int32],
  value : DiagnosticInfo,
  depth : Int32,
) -> Unit {
  if depth > MAX_DIAGNOSTIC_INFO_DEPTH {
    abort("uabinary: DiagnosticInfo nesting exceeds the decode limit")
  }
  let mut mask = 0
  match value.symbolic_id {
    Some(_) => mask = mask | 0x01
    None => ()
  }
  match value.namespace_uri {
    Some(_) => mask = mask | 0x02
    None => ()
  }
  match value.localized_text {
    Some(_) => mask = mask | 0x04
    None => ()
  }
  match value.locale {
    Some(_) => mask = mask | 0x08
    None => ()
  }
  match value.additional_info {
    Some(_) => mask = mask | 0x10
    None => ()
  }
  match value.inner_status_code {
    Some(_) => mask = mask | 0x20
    None => ()
  }
  match value.inner_diagnostic_info {
    Some(_) => mask = mask | 0x40
    None => ()
  }
  out.push(mask)
  match value.symbolic_id {
    Some(item) => push_diagnostic_i32(out, item)
    None => ()
  }
  match value.namespace_uri {
    Some(item) => push_diagnostic_i32(out, item)
    None => ()
  }
  match value.localized_text {
    Some(item) => push_diagnostic_i32(out, item)
    None => ()
  }
  match value.locale {
    Some(item) => push_diagnostic_i32(out, item)
    None => ()
  }
  match value.additional_info {
    Some(item) => {
      let bytes = @uatcp.utf8_encode(item)
      push_diagnostic_u32(out, bytes.length().to_int64())
      out.append(bytes)
    }
    None => ()
  }
  match value.inner_status_code {
    Some(item) => push_diagnostic_u32(out, item)
    None => ()
  }
  match value.inner_diagnostic_info {
    Some(item) => push_diagnostic_info(out, item, depth + 1)
    None => ()
  }
}

///|
fn read_diagnostic_i32(
  data : Array[Int32],
  start : Int32,
) -> Result[(Int32, Int32), String] {
  let (raw, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok((diagnostic_i32(raw), next))
}

///|
fn diagnostic_i32(raw : Int64) -> Int32 {
  if raw > 0x7FFF_FFFFL {
    (raw - 0x1_0000_0000L).to_int()
  } else {
    raw.to_int()
  }
}

///|
fn push_diagnostic_i32(out : Array[Int32], value : Int32) -> Unit {
  let raw : Int64 = if value < 0 {
    value.to_int64() + 0x1_0000_0000L
  } else {
    value.to_int64()
  }
  push_diagnostic_u32(out, raw)
}

///|
fn push_diagnostic_u32(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("uabinary: DiagnosticInfo UInt32 field is outside its wire range")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}
