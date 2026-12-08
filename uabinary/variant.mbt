///|
/// Scalar Variant values required by the initial Read client.
#derive(Eq, Debug)
pub enum Variant {
  Null
  Boolean(Bool)
  Int32(Int32)
  UInt32(Int64)
  Double(Double)
  String(String)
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
/// Construct a String scalar Variant across package boundaries.
pub fn string_variant(value : String) -> Variant {
  Variant::String(value)
}

///|
/// Encode one scalar OPC UA Variant, including its type encoding byte.
pub fn encode_variant(value : Variant) -> Array[Int32] {
  let writer = @moonua.UaWriter::new()
  writer.write_variant(to_moonua_variant(value)) catch {
    _ => abort("uabinary: MoonUA rejected a validated Variant")
  }
  bytes_to_wire(writer.to_bytes())
}

///|
/// Decode one scalar Variant and return the next position.
pub fn decode_variant(
  data : Array[Int32],
  start : Int32,
) -> Result[(Variant, Int32), String] {
  if start < 0 || start >= data.length() {
    return Err("uabinary: truncated Variant encoding byte")
  }
  let encoding = data[start]
  // Array and dimensions flags are deliberately outside the first milestone.
  if (encoding & 0xC0) != 0 {
    return Err("uabinary: array or matrix Variant is not implemented")
  }
  let type_id = encoding & 0x3F
  if type_id != 0 &&
    type_id != 1 &&
    type_id != 6 &&
    type_id != 7 &&
    type_id != 11 &&
    type_id != 12 {
    return Err(
      "uabinary: unsupported scalar Variant type " + type_id.to_string(),
    )
  }
  let reader = @moonua.UaReader::from_bytes(wire_to_bytes(data, start))
  let decoded = reader.read_variant() catch {
    _ => return Err("uabinary: malformed scalar Variant")
  }
  match from_moonua_variant(decoded) {
    Some(value) => Ok((value, start + reader.position()))
    None =>
      Err("uabinary: unsupported scalar Variant type " + type_id.to_string())
  }
}

///|
/// A focused DataValue representation for Read responses.
#derive(Eq, Debug)
pub(all) struct DataValue {
  value : Variant?
  status_code : Int64?
}

///|
/// Encode Value and StatusCode fields. Timestamp and picosecond fields are
/// rejected by design until DateTime support is added.
pub fn encode_data_value(value : DataValue) -> Array[Int32] {
  let upstream : @moonua.DataValue = {
    value: value.value.map(to_moonua_variant),
    status: value.status_code.map(code => {
      @moonua.StatusCode::new(code.to_uint())
    }),
    source_timestamp: None,
    server_timestamp: None,
    source_picoseconds: None,
    server_picoseconds: None,
  }
  let writer = @moonua.UaWriter::new()
  writer.write_data_value(upstream) catch {
    _ => abort("uabinary: MoonUA rejected a validated DataValue")
  }
  bytes_to_wire(writer.to_bytes())
}

///|
/// Decode a DataValue containing Value and optional StatusCode. Timestamp and
/// picosecond metadata are consumed by MoonUA to preserve the correct wire
/// position; the focused public model does not expose them yet.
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
  Ok(({ value, status_code, }, start + reader.position()))
}

///|
/// Convert the focused public Variant into MoonUA's shared data model.
fn to_moonua_variant(value : Variant) -> @moonua.VariantValue {
  match value {
    Variant::Null => @moonua.VariantValue::Null
    Variant::Boolean(value) => @moonua.VariantValue::BoolValue(value)
    Variant::Int32(value) => @moonua.VariantValue::Int32Value(value)
    Variant::UInt32(value) => {
      if value < 0L || value > 0xFFFF_FFFFL {
        abort("uabinary: UInt32 Variant is outside its wire range")
      }
      @moonua.VariantValue::UInt32Value(value.to_uint())
    }
    Variant::Double(value) => @moonua.VariantValue::DoubleValue(value)
    Variant::String(value) => @moonua.VariantValue::StringValue(Some(value))
  }
}

///|
/// Narrow MoonUA's complete Variant model to the client milestone subset.
fn from_moonua_variant(value : @moonua.VariantValue) -> Variant? {
  match value {
    @moonua.VariantValue::Null => Some(Variant::Null)
    @moonua.VariantValue::BoolValue(value) => Some(Variant::Boolean(value))
    @moonua.VariantValue::Int32Value(value) => Some(Variant::Int32(value))
    @moonua.VariantValue::UInt32Value(value) =>
      Some(Variant::UInt32(value.to_int64()))
    @moonua.VariantValue::DoubleValue(value) => Some(Variant::Double(value))
    @moonua.VariantValue::StringValue(Some(value)) =>
      Some(Variant::String(value))
    _ => None
  }
}

///|
test "scalar Variant forms roundtrip" {
  let values = [
    Variant::Null,
    Variant::Boolean(true),
    Variant::Int32(-42),
    Variant::UInt32(4_000_000_000L),
    Variant::Double(230.5),
    Variant::String("设备温度"),
  ]
  for value in values {
    let encoded = encode_variant(value)
    assert_eq(decode_variant(encoded, 0), Ok((value, encoded.length())))
  }
}

///|
test "DataValue preserves value and bad status code" {
  let value : DataValue = {
    value: Some(Variant::Double(12.75)),
    status_code: Some(0x8034_0000L),
  }
  let encoded = encode_data_value(value)
  assert_eq(encoded[0], 0x03)
  assert_eq(decode_data_value(encoded, 0), Ok((value, encoded.length())))
}

///|
test "unsupported Variant and reserved DataValue flags fail explicitly" {
  assert_eq(
    decode_variant([0x8B], 0),
    Err("uabinary: array or matrix Variant is not implemented"),
  )
  assert_eq(
    decode_data_value([0x40], 0),
    Err("uabinary: reserved DataValue encoding bits are set"),
  )
}
