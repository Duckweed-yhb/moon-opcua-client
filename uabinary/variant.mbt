///|
/// OPC UA scalar, array, and matrix values used by data-access services.
#derive(Eq, Debug)
pub enum Variant {
  Null
  Boolean(Bool)
  SByte(Int32)
  Byte(UInt32)
  Int16(Int32)
  UInt16(UInt16)
  Int32(Int32)
  UInt32(Int64)
  Int64(Int64)
  UInt64(UInt64)
  Float(Float)
  Double(Double)
  String(String)
  NullString
  DateTime(Int64)
  Guid(Array[Int32])
  ByteString(Array[Int32]?)
  XmlElement(String?)
  NodeId(NodeId)
  ExpandedNodeId(ExpandedNodeId)
  StatusCode(Int64)
  QualifiedName(VariantQualifiedName)
  LocalizedText(VariantLocalizedText)
  ExtensionObject(VariantExtensionObject)
  /// A DataValue carried inside a Variant (BuiltInType 23).
  DataValue(DataValue)
  /// A DiagnosticInfo carried inside a Variant (BuiltInType 25).
  DiagnosticInfo(DiagnosticInfo)
  /// A Variant carried inside a Variant (BuiltInType 24).
  Nested(VariantNested)
  Array(VariantArrayValue)
}

///|
#derive(Eq, Debug)
pub(all) struct VariantQualifiedName {
  namespace_index : Int32
  name : String
}

///|
#derive(Eq, Debug)
pub(all) struct VariantLocalizedText {
  locale : String?
  text : String?
}

///|
#derive(Eq, Debug)
pub enum VariantExtensionBody {
  NoBody
  ByteString(Array[Int32])
  XmlElement(String)
}

///|
#derive(Eq, Debug)
pub(all) struct VariantExtensionObject {
  type_id : NodeId
  body : VariantExtensionBody
}

///|
/// A homogeneous one-dimensional array or flattened matrix. When
/// `element_type` is 23, 24 or 25 the elements are DataValue, Variant and
/// DiagnosticInfo respectively, and are encoded as complete nested values.
#derive(Eq, Debug)
pub(all) struct VariantArrayValue {
  element_type : Int32
  values : Array[Variant]
  dimensions : Array[Int32]?
}

///|
/// One Variant nested directly inside another (BuiltInType 24). The struct
/// breaks the type recursion: `Variant` -> `VariantNested` -> `Variant`.
#derive(Eq, Debug)
pub(all) struct VariantNested {
  value : Variant
}

///|
/// Maximum nesting depth for Variant-in-Variant (a Variant whose value is
/// another Variant, directly or through a `Variant[]` element). Part 6
/// §5.1.9 requires decoders to support at least 100 nesting levels and to
/// report an error beyond what they support; this bound meets that floor.
/// Deeper values are rejected explicitly instead of recursing.
pub const MAX_VARIANT_NESTING : Int32 = 100

///|
/// Construct a Boolean scalar Variant across package boundaries.
pub fn boolean_variant(value : Bool) -> Variant {
  Variant::Boolean(value)
}

///|
/// Construct a Double scalar Variant across package boundaries.
pub fn double_variant(value : Double) -> Variant {
  Variant::Double(value)
}

///|
/// Construct a Float scalar Variant across package boundaries.
pub fn float_variant(value : Float) -> Variant {
  Variant::Float(value)
}

///|
/// Construct a String scalar Variant across package boundaries.
pub fn string_variant(value : String) -> Variant {
  Variant::String(value)
}

///|
/// Construct a validated homogeneous one-dimensional Variant array.
pub fn array_variant(values : Array[Variant]) -> Result[Variant, String] {
  if values.is_empty() {
    return Err("uabinary: empty Variant array requires an explicit type")
  }
  let array : VariantArrayValue = {
    element_type: variant_type_id(values[0]),
    values,
    dimensions: None,
  }
  match validate_variant_array(array) {
    Ok(_) => Ok(Variant::Array(array))
    Err(error) => Err(error)
  }
}

///|
/// Construct a validated empty one-dimensional array for a built-in type id.
pub fn empty_array_variant(element_type : Int32) -> Result[Variant, String] {
  let array : VariantArrayValue = {
    element_type,
    values: [],
    dimensions: None,
  }
  match validate_variant_array(array) {
    Ok(_) => Ok(Variant::Array(array))
    Err(error) => Err(error)
  }
}

///|
/// Construct a validated matrix from row-major flattened values.
pub fn matrix_variant(
  values : Array[Variant],
  dimensions : Array[Int32],
) -> Result[Variant, String] {
  if values.is_empty() {
    return Err("uabinary: Variant matrix cannot be empty")
  }
  let array : VariantArrayValue = {
    element_type: variant_type_id(values[0]),
    values,
    dimensions: Some(dimensions),
  }
  match validate_variant_array(array) {
    Ok(_) => Ok(Variant::Array(array))
    Err(error) => Err(error)
  }
}

///|
/// Encode one scalar, array, or matrix OPC UA Variant. Values that contain a
/// nested Variant, DataValue or DiagnosticInfo are written locally; everything
/// else is handed to MoonUA's writer.
pub fn encode_variant(value : Variant) -> Array[Int32] {
  match validate_variant(value) {
    Err(error) => abort(error)
    Ok(_) => ()
  }
  if variant_needs_local_codec(value) {
    return encode_variant_nested(value)
  }
  let writer = @moonua.UaWriter::new()
  writer.write_variant(to_moonua_variant(value)) catch {
    _ => abort("uabinary: MoonUA rejected a validated Variant")
  }
  bytes_to_wire(writer.to_bytes())
}

///|
/// Local writer for BuiltInType 23/24/25 and for arrays of them. Each nested
/// element is a complete encoding, including its own encoding mask.
fn encode_variant_nested(value : Variant) -> Array[Int32] {
  match value {
    Nested(inner) => {
      let out : Array[Int32] = [24]
      out.append(encode_variant(inner.value))
      out
    }
    DataValue(inner) => {
      let out : Array[Int32] = [23]
      out.append(encode_data_value(inner))
      out
    }
    DiagnosticInfo(inner) => {
      let out : Array[Int32] = [25]
      out.append(encode_diagnostic_info(inner))
      out
    }
    Array(array) => {
      let mask = 0x80 |
        (match array.dimensions {
          Some(_) => 0x40
          None => 0
        }) |
        array.element_type
      let out : Array[Int32] = [mask]
      push_variant_i32(out, array.values.length())
      for item in array.values {
        out.append(encode_variant(item))
      }
      match array.dimensions {
        Some(dimensions) => {
          push_variant_i32(out, dimensions.length())
          for dimension in dimensions {
            push_variant_i32(out, dimension)
          }
        }
        None => ()
      }
      out
    }
    _ => abort("uabinary: local Variant writer reached a scalar value")
  }
}

///|
/// Decode one scalar, array, or matrix Variant and return the next position.
pub fn decode_variant(
  data : Array[Int32],
  start : Int32,
) -> Result[(Variant, Int32), String] {
  decode_variant_at(data, start, 0)
}

///|
/// Depth-aware Variant decoder. BuiltInType 23/24/25 (DataValue, Variant,
/// DiagnosticInfo) are decoded locally, including arrays of them; the remaining
/// built-in types still go through MoonUA.
fn decode_variant_at(
  data : Array[Int32],
  start : Int32,
  depth : Int32,
) -> Result[(Variant, Int32), String] {
  if start < 0 || start >= data.length() {
    return Err("uabinary: truncated Variant encoding byte")
  }
  let encoding = data[start]
  let type_id = encoding & 0x3F
  let is_array = (encoding & 0x80) != 0
  let has_dimensions = (encoding & 0x40) != 0
  if has_dimensions && !is_array {
    return Err("uabinary: unsupported Variant type " + type_id.to_string())
  }
  if variant_is_container_type(type_id) {
    if depth >= MAX_VARIANT_NESTING {
      return Err(
        "uabinary: Variant nesting exceeds " +
        MAX_VARIANT_NESTING.to_string() +
        " levels",
      )
    }
    if !is_array {
      return decode_variant_element(data, start + 1, type_id, depth + 1)
    }
    let (length, after_length) = match read_variant_i32(data, start + 1) {
      Ok(item) => item
      Err(error) => return Err(error)
    }
    if length < 0 {
      return Err("uabinary: malformed Variant")
    }
    let values : Array[Variant] = []
    let mut cursor = after_length
    for _ in 0..<length {
      if type_id == 24 {
        // In a Variant[] the element type already says "Variant", so the
        // decoded element is the inner value itself, not a wrapper.
        let (item, next) = match decode_variant_at(data, cursor, depth + 1) {
          Ok(item) => item
          Err(error) => return Err(error)
        }
        values.push(item)
        cursor = next
      } else {
        let (item, next) = match
          decode_variant_element(data, cursor, type_id, depth + 1) {
          Ok(item) => item
          Err(error) => return Err(error)
        }
        values.push(item)
        cursor = next
      }
    }
    let dimensions = if has_dimensions {
      let (count, after_count) = match read_variant_i32(data, cursor) {
        Ok(item) => item
        Err(error) => return Err(error)
      }
      if count < 2 {
        return Err("uabinary: malformed Variant")
      }
      let dims : Array[Int32] = []
      let mut p = after_count
      for _ in 0..<count {
        let (dimension, next) = match read_variant_i32(data, p) {
          Ok(item) => item
          Err(error) => return Err(error)
        }
        dims.push(dimension)
        p = next
      }
      cursor = p
      Some(dims)
    } else {
      None
    }
    let array : VariantArrayValue = {
      element_type: type_id,
      values,
      dimensions,
    }
    match validate_variant_array(array) {
      Ok(_) => ()
      Err(error) => return Err(error)
    }
    return Ok((Variant::Array(array), cursor))
  }
  if !is_supported_variant_type(type_id) {
    return Err("uabinary: unsupported Variant type " + type_id.to_string())
  }
  let reader = @moonua.UaReader::from_bytes(wire_to_bytes(data, start))
  let decoded = reader.read_variant() catch {
    _ => return Err("uabinary: malformed Variant")
  }
  match from_moonua_variant(decoded) {
    Some(value) => Ok((value, start + reader.position()))
    None => Err("uabinary: unsupported Variant type " + type_id.to_string())
  }
}

///|
/// Decode one element of BuiltInType 23/24/25 at `pos`, which is a complete
/// encoding of that type (for Variant, including its own mask byte).
fn decode_variant_element(
  data : Array[Int32],
  pos : Int32,
  type_id : Int32,
  depth : Int32,
) -> Result[(Variant, Int32), String] {
  match type_id {
    24 => {
      let (inner, next) = match decode_variant_at(data, pos, depth) {
        Ok(item) => item
        Err(error) => return Err(error)
      }
      Ok((Variant::Nested({ value: inner, }), next))
    }
    23 => {
      let (inner, next) = match decode_data_value(data, pos) {
        Ok(item) => item
        Err(error) => return Err(error)
      }
      Ok((Variant::DataValue(inner), next))
    }
    25 => {
      let (inner, next) = match decode_diagnostic_info(data, pos) {
        Ok(item) => item
        Err(error) => return Err(error)
      }
      Ok((Variant::DiagnosticInfo(inner), next))
    }
    _ =>
      Err("uabinary: unsupported nested Variant element " + type_id.to_string())
  }
}

///|
/// A focused DataValue representation for Read responses: the value, the
/// status code, both timestamps, and their picosecond fractions. Every field
/// is optional because each one has its own wire encoding bit.
#derive(Eq, Debug)
pub(all) struct DataValue {
  value : Variant?
  status_code : Int64?
  /// Source timestamp in UA DateTime ticks (100 ns since 1601-01-01).
  source_timestamp : Int64?
  /// Server timestamp in UA DateTime ticks.
  server_timestamp : Int64?
  source_picoseconds : Int32?
  server_picoseconds : Int32?
}

///|
/// Encode Value, StatusCode, both timestamps, and their picosecond fractions.
/// A picosecond fraction outside 0..9999, or one without its timestamp, is a
/// caller precondition violation and aborts instead of being truncated. The
/// container is written locally so a nested Variant (BuiltInType 24) inside the
/// value round-trips.
pub fn encode_data_value(value : DataValue) -> Array[Int32] {
  match validate_data_value_picoseconds(value) {
    Err(error) => abort(error)
    Ok(_) => ()
  }
  let mask = (match value.value {
      Some(_) => 0x01
      None => 0
    }) |
    (match value.status_code {
      Some(_) => 0x02
      None => 0
    }) |
    (match value.source_timestamp {
      Some(_) => 0x04
      None => 0
    }) |
    (match value.server_timestamp {
      Some(_) => 0x08
      None => 0
    }) |
    (match value.source_picoseconds {
      Some(_) => 0x10
      None => 0
    }) |
    (match value.server_picoseconds {
      Some(_) => 0x20
      None => 0
    })
  let out : Array[Int32] = [mask]
  match value.value {
    Some(item) => out.append(encode_variant(item))
    None => ()
  }
  match value.status_code {
    Some(item) => push_variant_u32(out, item)
    None => ()
  }
  match value.source_timestamp {
    Some(item) => push_variant_i64(out, item)
    None => ()
  }
  match value.server_timestamp {
    Some(item) => push_variant_i64(out, item)
    None => ()
  }
  match value.source_picoseconds {
    Some(item) => push_variant_u16(out, item.to_int())
    None => ()
  }
  match value.server_picoseconds {
    Some(item) => push_variant_u16(out, item.to_int())
    None => ()
  }
  out
}

///|
/// Decode a DataValue, including both timestamps and their picosecond
/// fractions. Every encoded field is returned to the caller; nothing is
/// decoded only to advance the wire position.
pub fn decode_data_value(
  data : Array[Int32],
  start : Int32,
) -> Result[(DataValue, Int32), String] {
  if start < 0 || start >= data.length() {
    return Err("uabinary: truncated DataValue encoding mask")
  }
  let mask = data[start]
  if (mask & 0xC0) != 0 {
    return Err("uabinary: reserved DataValue encoding bits are set")
  }
  let mut pos = start + 1
  let value = if (mask & 0x01) != 0 {
    let (item, next) = match decode_variant(data, pos) {
      Ok(item) => item
      Err(error) => return Err(error)
    }
    pos = next
    Some(item)
  } else {
    None
  }
  let status_code = if (mask & 0x02) != 0 {
    let (item, next) = match read_variant_u32(data, pos) {
      Ok(item) => item
      Err(_) => return Err("uabinary: malformed DataValue")
    }
    pos = next
    Some(item)
  } else {
    None
  }
  let source_timestamp = if (mask & 0x04) != 0 {
    let (item, next) = match read_variant_i64(data, pos) {
      Ok(item) => item
      Err(_) => return Err("uabinary: malformed DataValue")
    }
    pos = next
    Some(item)
  } else {
    None
  }
  let server_timestamp = if (mask & 0x08) != 0 {
    let (item, next) = match read_variant_i64(data, pos) {
      Ok(item) => item
      Err(_) => return Err("uabinary: malformed DataValue")
    }
    pos = next
    Some(item)
  } else {
    None
  }
  let source_picoseconds = if (mask & 0x10) != 0 {
    let (item, next) = match read_variant_u16(data, pos) {
      Ok(item) => item
      Err(_) => return Err("uabinary: malformed DataValue")
    }
    pos = next
    Some(item)
  } else {
    None
  }
  let server_picoseconds = if (mask & 0x20) != 0 {
    let (item, next) = match read_variant_u16(data, pos) {
      Ok(item) => item
      Err(_) => return Err("uabinary: malformed DataValue")
    }
    pos = next
    Some(item)
  } else {
    None
  }
  match (source_picoseconds, source_timestamp) {
    (Some(_), None) => return Err("uabinary: malformed DataValue")
    _ => ()
  }
  match (server_picoseconds, server_timestamp) {
    (Some(_), None) => return Err("uabinary: malformed DataValue")
    _ => ()
  }
  Ok(
    (
      {
        value,
        status_code,
        source_timestamp,
        server_timestamp,
        source_picoseconds,
        server_picoseconds,
      },
      pos,
    ),
  )
}

///|
/// Build a DataValue carrying only a value and an optional StatusCode, which
/// is the encoding most write paths need. All four timestamp fields stay unset
/// so the wire mask matches.
pub fn data_value(value : Variant?, status_code : Int64?) -> DataValue {
  {
    value,
    status_code,
    source_timestamp: None,
    server_timestamp: None,
    source_picoseconds: None,
    server_picoseconds: None,
  }
}

///|
/// A picosecond fraction is only meaningful with its own timestamp and must
/// stay in 0..9999 per Part 6.
fn validate_data_value_picoseconds(value : DataValue) -> Result[Unit, String] {
  match value.source_picoseconds {
    Some(ps) => {
      if ps < 0 || ps > 9999 {
        return Err("uabinary: source picoseconds must be in 0..9999")
      }
      match value.source_timestamp {
        None =>
          return Err("uabinary: source picoseconds require a source timestamp")
        Some(_) => ()
      }
    }
    None => ()
  }
  match value.server_picoseconds {
    Some(ps) => {
      if ps < 0 || ps > 9999 {
        return Err("uabinary: server picoseconds must be in 0..9999")
      }
      match value.server_timestamp {
        None =>
          return Err("uabinary: server picoseconds require a server timestamp")
        Some(_) => ()
      }
    }
    None => ()
  }
  Ok(())
}

///|
/// Convert the focused public Variant into MoonUA's shared data model.
fn to_moonua_variant(value : Variant) -> @moonua.VariantValue {
  match value {
    Variant::Null => @moonua.VariantValue::Null
    Variant::Boolean(value) => @moonua.VariantValue::BoolValue(value)
    Variant::SByte(value) => @moonua.VariantValue::SByteValue(value)
    Variant::Byte(value) => @moonua.VariantValue::ByteValue(value)
    Variant::Int16(value) => @moonua.VariantValue::Int16Value(value)
    Variant::UInt16(value) => @moonua.VariantValue::UInt16Value(value)
    Variant::Int32(value) => @moonua.VariantValue::Int32Value(value)
    Variant::UInt32(value) => {
      if value < 0L || value > 0xFFFF_FFFFL {
        abort("uabinary: UInt32 Variant is outside its wire range")
      }
      @moonua.VariantValue::UInt32Value(value.to_uint())
    }
    Variant::Int64(value) => @moonua.VariantValue::Int64Value(value)
    Variant::UInt64(value) => @moonua.VariantValue::UInt64Value(value)
    Variant::Float(value) => @moonua.VariantValue::FloatValue(value)
    Variant::Double(value) => @moonua.VariantValue::DoubleValue(value)
    Variant::String(value) => @moonua.VariantValue::StringValue(Some(value))
    Variant::NullString => @moonua.VariantValue::StringValue(None)
    Variant::DateTime(value) =>
      @moonua.VariantValue::DateTimeValue(@moonua.UaDateTime::from_ticks(value))
    Variant::Guid(value) =>
      @moonua.VariantValue::GuidValue(
        Bytes::from_array(value.map(item => item.to_byte())),
      )
    Variant::ByteString(value) =>
      @moonua.VariantValue::ByteStringValue(
        value.map(items => Bytes::from_array(items.map(item => item.to_byte()))),
      )
    Variant::XmlElement(value) => @moonua.VariantValue::XmlElementValue(value)
    Variant::NodeId(value) =>
      @moonua.VariantValue::NodeIdValue(to_moonua_node_id(value))
    Variant::ExpandedNodeId(value) =>
      @moonua.VariantValue::ExpandedNodeIdValue({
        node_id: to_moonua_node_id(value.node_id),
        namespace_uri: value.namespace_uri,
        server_index: value.server_index.map(item => item.to_uint()),
      })
    Variant::StatusCode(value) =>
      @moonua.VariantValue::StatusCodeValue(
        @moonua.StatusCode::new(value.to_uint()),
      )
    Variant::QualifiedName(value) =>
      @moonua.VariantValue::QualifiedNameValue({
        namespace_index: value.namespace_index.to_uint16(),
        name: value.name,
      })
    Variant::LocalizedText(value) =>
      @moonua.VariantValue::LocalizedTextValue({
        locale: value.locale,
        text: value.text,
      })
    Variant::ExtensionObject(value) => {
      let body = match value.body {
        NoBody => @moonua.ExtensionObjectBody::NoBody
        ByteString(items) =>
          @moonua.ExtensionObjectBody::ByteString(
            Bytes::from_array(items.map(item => item.to_byte())),
          )
        XmlElement(text) => @moonua.ExtensionObjectBody::XmlElement(text)
      }
      @moonua.VariantValue::ExtensionObjectValue({
        type_id: to_moonua_node_id(value.type_id),
        body,
      })
    }
    Variant::Array(value) => {
      let upstream : @moonua.VariantArray = {
        element_type: value.element_type.reinterpret_as_uint(),
        values: value.values.map(to_moonua_variant),
        dimensions: value.dimensions,
      }
      @moonua.VariantValue::ArrayValue(upstream)
    }
    DataValue(_) | DiagnosticInfo(_) | Nested(_) =>
      abort("uabinary: nested values are written by the local encoder")
  }
}

///|
/// Narrow MoonUA's complete Variant model to the client milestone subset.
fn from_moonua_variant(value : @moonua.VariantValue) -> Variant? {
  match value {
    @moonua.VariantValue::Null => Some(Variant::Null)
    @moonua.VariantValue::BoolValue(value) => Some(Variant::Boolean(value))
    @moonua.VariantValue::SByteValue(value) => Some(Variant::SByte(value))
    @moonua.VariantValue::ByteValue(value) => Some(Variant::Byte(value))
    @moonua.VariantValue::Int16Value(value) => Some(Variant::Int16(value))
    @moonua.VariantValue::UInt16Value(value) => Some(Variant::UInt16(value))
    @moonua.VariantValue::Int32Value(value) => Some(Variant::Int32(value))
    @moonua.VariantValue::UInt32Value(value) =>
      Some(Variant::UInt32(value.to_int64()))
    @moonua.VariantValue::Int64Value(value) => Some(Variant::Int64(value))
    @moonua.VariantValue::UInt64Value(value) => Some(Variant::UInt64(value))
    @moonua.VariantValue::FloatValue(value) => Some(Variant::Float(value))
    @moonua.VariantValue::DoubleValue(value) => Some(Variant::Double(value))
    @moonua.VariantValue::StringValue(Some(value)) =>
      Some(Variant::String(value))
    @moonua.VariantValue::StringValue(None) => Some(Variant::NullString)
    @moonua.VariantValue::DateTimeValue(value) =>
      Some(Variant::DateTime(value.ticks))
    @moonua.VariantValue::GuidValue(value) =>
      Some(Variant::Guid(bytes_to_wire(value)))
    @moonua.VariantValue::ByteStringValue(value) =>
      Some(Variant::ByteString(value.map(bytes_to_wire)))
    @moonua.VariantValue::XmlElementValue(value) =>
      Some(Variant::XmlElement(value))
    @moonua.VariantValue::NodeIdValue(value) =>
      from_moonua_node_id(value).map(item => Variant::NodeId(item))
    @moonua.VariantValue::ExpandedNodeIdValue(value) =>
      match from_moonua_node_id(value.node_id) {
        Some(node_id) =>
          Some(
            Variant::ExpandedNodeId({
              node_id,
              namespace_uri: value.namespace_uri,
              server_index: value.server_index.map(item => item.to_int64()),
            }),
          )
        None => None
      }
    @moonua.VariantValue::StatusCodeValue(value) =>
      Some(Variant::StatusCode(value.raw().to_int64()))
    @moonua.VariantValue::QualifiedNameValue(value) =>
      Some(
        Variant::QualifiedName({
          namespace_index: value.namespace_index.to_int(),
          name: value.name,
        }),
      )
    @moonua.VariantValue::LocalizedTextValue(value) =>
      Some(Variant::LocalizedText({ locale: value.locale, text: value.text, }))
    @moonua.VariantValue::ExtensionObjectValue(value) => {
      let type_id = match from_moonua_node_id(value.type_id) {
        Some(value) => value
        None => return None
      }
      let body = match value.body {
        @moonua.ExtensionObjectBody::NoBody => VariantExtensionBody::NoBody
        @moonua.ExtensionObjectBody::ByteString(items) =>
          VariantExtensionBody::ByteString(bytes_to_wire(items))
        @moonua.ExtensionObjectBody::XmlElement(text) =>
          VariantExtensionBody::XmlElement(text)
      }
      Some(Variant::ExtensionObject({ type_id, body, }))
    }
    @moonua.VariantValue::ArrayValue(value) => {
      let values : Array[Variant] = []
      for item in value.values {
        match from_moonua_variant(item) {
          Some(converted) => values.push(converted)
          None => return None
        }
      }
      Some(
        Variant::Array({
          element_type: value.element_type.reinterpret_as_int(),
          values,
          dimensions: value.dimensions,
        }),
      )
    }
  }
}

///|
fn is_supported_variant_type(type_id : Int32) -> Bool {
  type_id >= 0 && type_id <= 25
}

///|
fn variant_is_container_type(type_id : Int32) -> Bool {
  type_id == 23 || type_id == 24 || type_id == 25
}

///|
fn variant_type_id(value : Variant) -> Int32 {
  match value {
    Null => 0
    Boolean(_) => 1
    SByte(_) => 2
    Byte(_) => 3
    Int16(_) => 4
    UInt16(_) => 5
    Int32(_) => 6
    UInt32(_) => 7
    Int64(_) => 8
    UInt64(_) => 9
    Float(_) => 10
    Double(_) => 11
    String(_) | NullString => 12
    DateTime(_) => 13
    Guid(_) => 14
    ByteString(_) => 15
    XmlElement(_) => 16
    NodeId(_) => 17
    ExpandedNodeId(_) => 18
    StatusCode(_) => 19
    QualifiedName(_) => 20
    LocalizedText(_) => 21
    ExtensionObject(_) => 22
    DataValue(_) => 23
    Nested(_) => 24
    DiagnosticInfo(_) => 25
    Array(value) => value.element_type
  }
}

///|
fn validate_variant(value : Variant) -> Result[Unit, String] {
  validate_variant_depth(value, 0)
}

///|
/// Depth-aware validation: nesting past `MAX_VARIANT_NESTING` is rejected
/// instead of recursing, matching the decoder's bound.
fn validate_variant_depth(
  value : Variant,
  depth : Int32,
) -> Result[Unit, String] {
  if depth > MAX_VARIANT_NESTING {
    return Err(
      "uabinary: Variant nesting exceeds " +
      MAX_VARIANT_NESTING.to_string() +
      " levels",
    )
  }
  match value {
    SByte(item) if item < -128 || item > 127 =>
      Err("uabinary: SByte Variant is outside its wire range")
    Byte(item) if item > 255 =>
      Err("uabinary: Byte Variant is outside its wire range")
    Int16(item) if item < -32768 || item > 32767 =>
      Err("uabinary: Int16 Variant is outside its wire range")
    UInt32(item) if item < 0L || item > 0xFFFF_FFFFL =>
      Err("uabinary: UInt32 Variant is outside its wire range")
    Guid(items) if items.length() != 16 =>
      Err("uabinary: Guid Variant must contain exactly 16 bytes")
    Guid(items) | ByteString(Some(items)) => validate_wire_bytes(items)
    StatusCode(item) if item < 0L || item > 0xFFFF_FFFFL =>
      Err("uabinary: StatusCode Variant is outside its wire range")
    QualifiedName(item) if item.namespace_index < 0 ||
      item.namespace_index > 0xFFFF =>
      Err("uabinary: QualifiedName namespace index is outside UInt16")
    ExtensionObject({ body: ByteString(items), .. }) =>
      validate_wire_bytes(items)
    DataValue(inner) => validate_data_value_picoseconds(inner)
    Nested(inner) => validate_variant_depth(inner.value, depth + 1)
    Array(array) => validate_variant_array_depth(array, depth)
    _ => Ok(())
  }
}

///|
fn to_moonua_node_id(value : NodeId) -> @moonua.NodeId {
  match value {
    Numeric(namespace_index~, identifier~) =>
      @moonua.NodeId::numeric(namespace_index.to_uint16(), identifier.to_uint())
    String(namespace_index~, identifier~) =>
      @moonua.NodeId::string(namespace_index.to_uint16(), identifier)
    Guid(namespace_index~, identifier~) =>
      @moonua.NodeId::guid(namespace_index.to_uint16(), identifier)
    ByteString(namespace_index~, identifier~) =>
      @moonua.NodeId::bytes(namespace_index.to_uint16(), identifier)
  }
}

///|
fn from_moonua_node_id(value : @moonua.NodeId) -> NodeId? {
  let namespace_index = value.namespace_index.to_int()
  match value.identifier {
    @moonua.NodeIdIdentifier::Numeric(identifier) =>
      Some(NodeId::Numeric(namespace_index~, identifier=identifier.to_int64()))
    @moonua.NodeIdIdentifier::String(identifier) =>
      Some(NodeId::String(namespace_index~, identifier~))
    @moonua.NodeIdIdentifier::Guid(identifier) =>
      Some(NodeId::Guid(namespace_index~, identifier~))
    @moonua.NodeIdIdentifier::Opaque(identifier) =>
      Some(NodeId::ByteString(namespace_index~, identifier~))
  }
}

///|
fn validate_wire_bytes(items : Array[Int32]) -> Result[Unit, String] {
  for item in items {
    if item < 0 || item > 255 {
      return Err("uabinary: byte value is outside 0..255")
    }
  }
  Ok(())
}

///|
fn validate_variant_array(array : VariantArrayValue) -> Result[Unit, String] {
  validate_variant_array_depth(array, 0)
}

///|
/// Validate an array or matrix. Arrays whose element type is 23/24/25 carry
/// complete nested values, so they are heterogeneous by definition and each
/// element is validated recursively under the same depth bound.
fn validate_variant_array_depth(
  array : VariantArrayValue,
  depth : Int32,
) -> Result[Unit, String] {
  if array.element_type == 0 || !is_supported_variant_type(array.element_type) {
    return Err(
      "uabinary: unsupported Variant array element type " +
      array.element_type.to_string(),
    )
  }
  let nested_elements = variant_is_container_type(array.element_type)
  for item in array.values {
    if !nested_elements {
      match item {
        Null | Array(_) =>
          return Err(
            "uabinary: Variant arrays require non-null scalar elements",
          )
        _ => ()
      }
      if variant_type_id(item) != array.element_type {
        return Err("uabinary: Variant array elements must be homogeneous")
      }
    }
    match validate_variant_depth(item, depth + 1) {
      Err(error) => return Err(error)
      Ok(_) => ()
    }
  }
  match array.dimensions {
    None => Ok(())
    Some(dimensions) => {
      if dimensions.length() < 2 {
        return Err("uabinary: Variant matrix requires at least two dimensions")
      }
      let mut product = 1L
      for dimension in dimensions {
        if dimension <= 0 {
          return Err("uabinary: Variant matrix dimensions must be positive")
        }
        product = product * dimension.to_int64()
        if product > array.values.length().to_int64() {
          return Err("uabinary: Variant matrix dimensions exceed value count")
        }
      }
      if product != array.values.length().to_int64() {
        return Err("uabinary: Variant matrix dimensions do not match values")
      }
      Ok(())
    }
  }
}

///|
/// Construct a Variant array whose elements are themselves Variants
/// (BuiltInType 24). Elements may have different types; this is the OPC UA
/// "Variant[]" form, not a homogeneous array.
pub fn variant_array_variant(
  values : Array[Variant],
) -> Result[Variant, String] {
  let array : VariantArrayValue = {
    element_type: 24,
    values,
    dimensions: None,
  }
  match validate_variant_array(array) {
    Ok(_) => Ok(Variant::Array(array))
    Err(error) => Err(error)
  }
}

///|
/// Whether this value needs the local writer: it is itself BuiltInType 23/24/25
/// or an array of one of them.
fn variant_needs_local_codec(value : Variant) -> Bool {
  match value {
    DataValue(_) | DiagnosticInfo(_) | Nested(_) => true
    Array(array) => {
      if variant_is_container_type(array.element_type) {
        return true
      }
      for item in array.values {
        if variant_needs_local_codec(item) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
fn push_variant_i32(out : Array[Int32], value : Int32) -> Unit {
  out.push(value & 0xFF)
  out.push((value >> 8) & 0xFF)
  out.push((value >> 16) & 0xFF)
  out.push((value >> 24) & 0xFF)
}

///|
fn push_variant_u32(out : Array[Int32], value : Int64) -> Unit {
  push_variant_i32(out, (value & 0xFFFF_FFFFL).to_int())
}

///|
fn push_variant_u16(out : Array[Int32], value : Int32) -> Unit {
  out.push(value & 0xFF)
  out.push((value >> 8) & 0xFF)
}

///|
fn push_variant_i64(out : Array[Int32], value : Int64) -> Unit {
  push_variant_i32(out, (value & 0xFFFF_FFFFL).to_int())
  push_variant_i32(out, (value >> 32).to_int())
}

///|
fn read_variant_i32(
  data : Array[Int32],
  pos : Int32,
) -> Result[(Int32, Int32), String] {
  if pos < 0 || pos + 4 > data.length() {
    return Err("uabinary: malformed Variant")
  }
  let value = data[pos] |
    (data[pos + 1] << 8) |
    (data[pos + 2] << 16) |
    (data[pos + 3] << 24)
  Ok((value, pos + 4))
}

///|
fn read_variant_u32(
  data : Array[Int32],
  pos : Int32,
) -> Result[(Int64, Int32), String] {
  match read_variant_i32(data, pos) {
    Ok(pair) => {
      let (value, next) = pair
      Ok((value.to_int64() & 0xFFFF_FFFFL, next))
    }
    Err(error) => Err(error)
  }
}

///|
fn read_variant_u16(
  data : Array[Int32],
  pos : Int32,
) -> Result[(Int32, Int32), String] {
  if pos < 0 || pos + 2 > data.length() {
    return Err("uabinary: malformed Variant")
  }
  Ok((data[pos] | (data[pos + 1] << 8), pos + 2))
}

///|
fn read_variant_i64(
  data : Array[Int32],
  pos : Int32,
) -> Result[(Int64, Int32), String] {
  match read_variant_i32(data, pos) {
    Ok(pair) => {
      let (low, next) = pair
      match read_variant_i32(data, next) {
        Ok(second) => {
          let (high, after) = second
          Ok(((low.to_int64() & 0xFFFF_FFFFL) | (high.to_int64() << 32), after))
        }
        Err(error) => Err(error)
      }
    }
    Err(error) => Err(error)
  }
}
