///|
/// Read one scalar node per server-producible OPC UA BuiltInType family in a
/// single Read request and compare every decoded value with the value the
/// controlled server published. A mismatch returns before that family's PASS
/// line, so a PASS line in the log means the decoder produced exactly the
/// published value.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let connection = match @transport.connect("127.0.0.1", 4840) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let result = run_connected(connection, endpoint)
  connection.close()
  result
}

///|
fn run_connected(
  connection : @transport.TcpConnection,
  endpoint : String,
) -> Result[Unit, String] {
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let hello = match channel.start() {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match connection.write_frame(hello) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let ack = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match channel.accept_transport_response(ack) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Connected: " + endpoint)
  let open_header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    1L,
    10_000L,
  ).unwrap()
  let open_request = @services.OpenSecureChannelRequest::issue_none(
    open_header, 600_000L,
  ).unwrap()
  let open_frame = match channel.open_channel(open_request) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match connection.write_frame(open_frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let open_response = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  ignore(
    match channel.accept_open_response(open_response) {
      Err(e) => return Err(e)
      Ok(v) => v
    },
  )
  println("Secure channel opened")

  let session = @clientcore.ClientSession::new()
  session.begin_create_with_handle(2L).unwrap()
  let create_header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    2L,
    10_000L,
  ).unwrap()
  let create = @services.CreateSessionRequest::anonymous_none(
    create_header, "urn:moonbit:moon-opcua-client", "https://github.com/Duckweed-yhb/moon-opcua-client",
    "moon-opcua-client", endpoint, "moonbit-builtin-types", 60_000.0, 16_777_216L,
  ).unwrap()
  let create_body = match
    exchange(
      connection,
      channel,
      @services.encode_create_session_request(create),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (created, create_end) = match
    @services.decode_create_session_response(create_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if create_end != create_body.length() {
    return Err("builtin-types: trailing CreateSessionResponse bytes")
  }
  match session.accept_create_response(created) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session created")

  let activate = match
    session.begin_activation(
      3L,
      10_000L,
      session.anonymous_policy_or("anonymous"),
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let activate_body = match
    exchange(
      connection,
      channel,
      @services.encode_activate_session_request(activate),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (activated, activate_end) = match
    @services.decode_activate_session_response(activate_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if activate_end != activate_body.length() {
    return Err("builtin-types: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session activated")

  // One row per family: the node suffix the controlled server uses and the
  // value the server published. `describe` renders the decoded Variant in the
  // same canonical text form, so equality here is an equality of the decoded
  // value with the published one.
  let families : Array[(String, String)] = [
    // BuiltInType 0 is a Variant with no body: one 0x00 type byte, nothing after
    // it in the stream, so decoding it also proves the reader stayed aligned.
    ("Null", "null"),
    ("Boolean", "true"),
    ("SByte", "-42"),
    ("Byte", "200"),
    ("Int16", "-12345"),
    ("UInt16", "54321"),
    ("Int32", "-1234567890"),
    ("UInt32", "3210987654"),
    ("Int64", "-1234567890123456"),
    ("UInt64", "12345678901234567890"),
    ("Float", "1.5"),
    ("Double", "2.718281828459045"),
    ("String", "\"moonbit-builtin-probe\""),
    ("DateTime", "134416910456780000"),
    // OPC UA carries a Guid in the .NET GUID byte layout, so the 16 wire bytes
    // of canonical 00112233-4455-6677-8899-aabbccddeeff are what a decoder
    // hands back; comparing them proves all 16 bytes survived unchanged.
    ("Guid", "33221100554477668899aabbccddeeff"),
    ("ByteString", "00017f80ff"),
    ("NodeId", "ns=2;s=Demo.Temperature"),
    // Part 6 requires namespace index 0 whenever a NamespaceUri is present.
    // asyncua publishes both, and the decoder keeps the URI while normalising
    // the index to 0; the index-only row below shows the plain form.
    (
      "ExpandedNodeId", "ns=0;s=Demo.Temperature nsu=urn:moonbit:moon-opcua-client:test",
    ),
    ("ExpandedNodeIdIndexOnly", "ns=2;s=Demo.Temperature"),
    ("StatusCode", "0x80340000"),
    ("QualifiedName", "ns=2;Temperature"),
    ("LocalizedText", "Text=\"温度\" Locale=\"zh-CN\""),
    ("ExtensionObject", "type=ns=0;i=864 body=01020304"),
    // BuiltInType 24: an array whose element type is Variant keeps each
    // element's own type, and a Variant holding one Variant shows a single
    // wrapper. Both are decoded by uabinary/variant.mbt, not by MoonUA.
    ("VariantArray", "array[7,\"hi\",true] element_type=24"),
    ("VariantNested", "array[array[7,8] element_type=24] element_type=24"),
  ]

  let header = match
    session.active_request_header(
      4L,
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let nodes = families.map(row => {
    @uabinary.string_node_id(2, "Demo.Builtin" + row.0).unwrap()
  })
  let read = @services.ReadRequest::new(
    header,
    0.0,
    @services.TimestampsToReturn::Neither,
    nodes.map(node => @services.read_value(node)),
  ).unwrap()
  let body = match
    exchange(connection, channel, @services.encode_read_request(read)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (response, read_end) = match @services.decode_read_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if read_end != body.length() || response.results.length() != families.length() {
    return Err(
      "builtin-types: expected " +
      families.length().to_string() +
      " results, got " +
      response.results.length().to_string(),
    )
  }
  for index in 0..<response.results.length() {
    if response.results[index].status_code.unwrap_or(0L) != 0L {
      return Err(
        "builtin-types: node StatusCode is not Good for " +
        families[index].0 +
        " (" +
        hex_fixed(response.results[index].status_code.unwrap_or(0L)) +
        ")",
      )
    }
  }
  for index in 0..<families.length() {
    let (family, published) = families[index]
    let decoded = match response.results[index].value {
      None => return Err("builtin-types: " + family + " has no decoded value")
      Some(value) => describe(value)
    }
    if decoded != published {
      return Err(
        "builtin-types: " +
        family +
        " mismatch, decoded=" +
        decoded +
        " published=" +
        published,
      )
    }
    println(
      "BuiltInType " +
      family +
      ": decoded=" +
      decoded +
      " published=" +
      published +
      " PASS",
    )
  }
  println("BuiltInType rows: " + families.length().to_string() + " PASS")

  let close = match
    session.begin_close(
      5L,
      10_000L,
      true,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let close_body = match
    exchange(connection, channel, @services.encode_close_session_request(close)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (closed, close_end) = match
    @services.decode_close_session_response(close_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if close_end != close_body.length() {
    return Err("builtin-types: trailing CloseSessionResponse bytes")
  }
  match session.accept_close(closed) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session closed")
  Ok(())
}

///|
/// Render a decoded Variant as the same canonical text the fixture table uses.
fn describe(value : @uabinary.Variant) -> String {
  match value {
    @uabinary.Variant::Null => "null"
    @uabinary.Variant::Boolean(item) => if item { "true" } else { "false" }
    @uabinary.Variant::SByte(item) => item.to_string()
    @uabinary.Variant::Byte(item) => item.to_string()
    @uabinary.Variant::Int16(item) => item.to_string()
    @uabinary.Variant::UInt16(item) => item.to_string()
    @uabinary.Variant::Int32(item) => item.to_string()
    @uabinary.Variant::UInt32(item) => item.to_string()
    @uabinary.Variant::Int64(item) => item.to_string()
    @uabinary.Variant::UInt64(item) => item.to_string()
    @uabinary.Variant::Float(item) => item.to_string()
    @uabinary.Variant::Double(item) => item.to_string()
    @uabinary.Variant::String(item) => "\"" + item + "\""
    @uabinary.Variant::NullString => "<null string>"
    @uabinary.Variant::DateTime(item) => item.to_string()
    @uabinary.Variant::Guid(item) => hex_of_wire(item)
    @uabinary.Variant::ByteString(Some(item)) => hex_of_wire(item)
    @uabinary.Variant::ByteString(None) => "<null bytes>"
    @uabinary.Variant::XmlElement(Some(item)) => item
    @uabinary.Variant::XmlElement(None) => "<null xml>"
    @uabinary.Variant::NodeId(item) => describe_node_id(item)
    @uabinary.Variant::ExpandedNodeId(item) => {
      let mut text = describe_node_id(item.node_id)
      match item.namespace_uri {
        Some(uri) => text = text + " nsu=" + uri
        None => ()
      }
      match item.server_index {
        Some(index) => text = text + " srv=" + index.to_string()
        None => ()
      }
      text
    }
    @uabinary.Variant::StatusCode(item) => "0x" + hex_fixed(item)
    @uabinary.Variant::QualifiedName(item) =>
      "ns=" + item.namespace_index.to_string() + ";" + item.name
    @uabinary.Variant::LocalizedText(item) =>
      "Text=\"" +
      item.text.unwrap_or("") +
      "\" Locale=\"" +
      item.locale.unwrap_or("") +
      "\""
    @uabinary.Variant::ExtensionObject(item) => {
      let body = match item.body {
        @uabinary.VariantExtensionBody::NoBody => "<no body>"
        @uabinary.VariantExtensionBody::ByteString(items) => hex_of_wire(items)
        @uabinary.VariantExtensionBody::XmlElement(text) => text
      }
      "type=" + describe_node_id(item.type_id) + " body=" + body
    }
    @uabinary.Variant::Array(item) =>
      "array[" +
      item.values.map(describe).join(",") +
      "] element_type=" +
      item.element_type.to_string()
    @uabinary.Variant::Nested(item) => "variant(" + describe(item.value) + ")"
    @uabinary.Variant::DataValue(item) =>
      "datavalue(status=" + item.status_code.unwrap_or(0L).to_string() + ")"
    @uabinary.Variant::DiagnosticInfo(_) => "diagnosticinfo"
  }
}

///|
fn describe_node_id(value : @uabinary.NodeId) -> String {
  match value {
    @uabinary.NodeId::Numeric(namespace_index~, identifier~) =>
      "ns=" + namespace_index.to_string() + ";i=" + identifier.to_string()
    @uabinary.NodeId::String(namespace_index~, identifier~) =>
      "ns=" + namespace_index.to_string() + ";s=" + identifier
    @uabinary.NodeId::Guid(namespace_index~, identifier~) =>
      "ns=" + namespace_index.to_string() + ";g=" + hex_of_bytes(identifier)
    @uabinary.NodeId::ByteString(namespace_index~, identifier~) =>
      "ns=" + namespace_index.to_string() + ";b=" + hex_of_bytes(identifier)
  }
}

///|
/// Lowercase hex of a wire byte array, which is how Guid and ByteString values
/// are rendered in the comparison table.
fn hex_of_wire(value : Array[Int32]) -> String {
  hex_of_bytes(Bytes::from_array(value.map(item => item.to_byte())))
}

///|
fn hex_of_bytes(value : Bytes) -> String {
  let digits = "0123456789abcdef"
  let text = StringBuilder()
  for index in 0..<value.length() {
    let item = value[index].to_int()
    text.write_char(digits.get_char(item / 16).unwrap())
    text.write_char(digits.get_char(item % 16).unwrap())
  }
  text.to_string()
}

///|
/// Fixed-width 8 digit hex for StatusCode values.
fn hex_fixed(value : Int64) -> String {
  let digits = "0123456789abcdef"
  let text = StringBuilder()
  for shift in [28, 24, 20, 16, 12, 8, 4, 0] {
    let nibble = ((value >> shift) & 0xFL).to_int()
    text.write_char(digits.get_char(nibble).unwrap())
  }
  text.to_string()
}

///|
fn exchange(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  body : Array[Int32],
) -> Result[Array[Int32], String] {
  let frame = match channel.send_service(body) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match connection.write_frame(frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let response = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  channel.accept_service_response(response)
}

///|
fn main {
  match run() {
    Err(reason) => {
      println("builtin type read failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
