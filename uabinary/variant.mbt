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
/// A homogeneous one-dimensional array or flattened matrix.
#derive(Eq, Debug)
pub(all) struct VariantArrayValue {
  element_type : Int32
  values : Array[Variant]
  dimensions : Array[Int32]?
}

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
/// Encode one scalar, array, or matrix OPC UA Variant.
pub fn encode_variant(value : Variant) -> Array[Int32] {
  match validate_variant(value) {
    Err(error) => abort(error)
    Ok(_) => ()
  }
  let writer = @moonua.UaWriter::new()
  writer.write_variant(to_moonua_variant(value)) catch {
    _ => abort("uabinary: MoonUA rejected a validated Variant")
  }
  bytes_to_wire(writer.to_bytes())
}

///|
/// Decode one scalar, array, or matrix Variant and return the next position.
pub fn decode_variant(
  data : Array[Int32],
  start : Int32,
) -> Result[(Variant, Int32), String] {
  if start < 0 || start >= data.length() {
    return Err("uabinary: truncated Variant encoding byte")
  }
  let encoding = data[start]
  let type_id = encoding & 0x3F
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
/// caller precondition violation and aborts instead of being truncated.
pub fn encode_data_value(value : DataValue) -> Array[Int32] {
  match validate_data_value_picoseconds(value) {
    Err(error) => abort(error)
    Ok(_) => ()
  }
  let upstream : @moonua.DataValue = {
    value: value.value.map(to_moonua_variant),
    status: value.status_code.map(code => {
      @moonua.StatusCode::new(code.to_uint())
    }),
    source_timestamp: value.source_timestamp.map(ticks => {
      @moonua.UaDateTime::from_ticks(ticks)
    }),
    server_timestamp: value.server_timestamp.map(ticks => {
      @moonua.UaDateTime::from_ticks(ticks)
    }),
    source_picoseconds: value.source_picoseconds.map(ps => ps.to_uint16()),
    server_picoseconds: value.server_picoseconds.map(ps => ps.to_uint16()),
  }
  let writer = @moonua.UaWriter::new()
  writer.write_data_value(upstream) catch {
    _ => abort("uabinary: MoonUA rejected a validated DataValue")
  }
  bytes_to_wire(writer.to_bytes())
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
  let reader = @moonua.UaReader::from_bytes(wire_to_bytes(data, start))
  let decoded = reader.read_data_value() catch {
    _ => return Err("uabinary: malformed DataValue")
  }
  let value = match decoded.value {
    Some(item) =>
      match from_moonua_variant(item) {
        Some(value) => Some(value)
        None => return Err("uabinary: unsupported Variant in DataValue")
      }
    None => None
  }
  let status_code = decoded.status.map(status => status.raw().to_int64())
  Ok(
    (
      {
        value,
        status_code,
        source_timestamp: decoded.source_timestamp.map(item => item.ticks),
        server_timestamp: decoded.server_timestamp.map(item => item.ticks),
        source_picoseconds: decoded.source_picoseconds.map(item => item.to_int()),
        server_picoseconds: decoded.server_picoseconds.map(item => item.to_int()),
      },
      start + reader.position(),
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
  type_id >= 0 && type_id <= 22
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
    Array(value) => value.element_type
  }
}

///|
fn validate_variant(value : Variant) -> Result[Unit, String] {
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
    Array(array) => validate_variant_array(array)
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
  if array.element_type == 0 || !is_supported_variant_type(array.element_type) {
    return Err(
      "uabinary: unsupported Variant array element type " +
      array.element_type.to_string(),
    )
  }
  for item in array.values {
    match item {
      Null | Array(_) =>
        return Err("uabinary: Variant arrays require non-null scalar elements")
      _ => ()
    }
    if variant_type_id(item) != array.element_type {
      return Err("uabinary: Variant array elements must be homogeneous")
    }
    match validate_variant(item) {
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
