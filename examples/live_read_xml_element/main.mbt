///|
/// Read the one BuiltInType family no other stack in this repository can
/// publish — `XmlElement` (16) — from the node-opcua oracle on 4841.
///
/// asyncua 1.1.8 has no XmlElement variant encoder (`scripts/preflight_asyncua_xmlelement.py`
/// records the `TypeError`), so this family's live evidence has to come from the
/// node-opcua stack, which carries the value as a UTF-8 String on the wire. The
/// decoded text is compared with the exact string the oracle serves; a PASS line
/// therefore means the local decoder reproduced it byte for byte.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4841"
  let connection = match @transport.connect("127.0.0.1", 4841) {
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
    "moon-opcua-client", endpoint, "moonbit-xml-element", 60_000.0, 16_777_216L,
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
    return Err("xml-element: trailing CreateSessionResponse bytes")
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
    return Err("xml-element: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session activated")

  let published = "<Demo><v>7</v></Demo>"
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
  let node = @uabinary.string_node_id(1, "Demo.XmlElement").unwrap()
  let read = @services.ReadRequest::new(
    header,
    0.0,
    @services.TimestampsToReturn::Neither,
    [@services.read_value(node)],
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
  if read_end != body.length() || response.results.length() != 1 {
    return Err("xml-element: unexpected ReadResponse shape")
  }
  let status = response.results[0].status_code.unwrap_or(0L)
  if status != 0L {
    return Err(
      "xml-element: node StatusCode is not Good (" + hex_fixed(status) + ")",
    )
  }
  let decoded = match response.results[0].value {
    Some(@uabinary.Variant::XmlElement(Some(text))) => text
    Some(@uabinary.Variant::XmlElement(None)) => "<null xml>"
    Some(other) =>
      return Err(
        "xml-element: decoded a non-XmlElement " + describe_kind(other),
      )
    None => return Err("xml-element: no decoded value")
  }
  if decoded != published {
    return Err(
      "xml-element: mismatch, decoded=" + decoded + " published=" + published,
    )
  }
  println(
    "BuiltInType XmlElement: decoded=" +
    decoded +
    " published=" +
    published +
    " PASS",
  )
  println("BuiltInType rows: 1 PASS")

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
    return Err("xml-element: trailing CloseSessionResponse bytes")
  }
  match session.accept_close(closed) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session closed")
  Ok(())
}

///|
/// Name the Variant shape a mismatched decode produced, so a failure log says
/// what the server actually sent instead of only that it was wrong.
fn describe_kind(value : @uabinary.Variant) -> String {
  match value {
    @uabinary.Variant::Null => "Null"
    @uabinary.Variant::Boolean(_) => "Boolean"
    @uabinary.Variant::SByte(_) => "SByte"
    @uabinary.Variant::Byte(_) => "Byte"
    @uabinary.Variant::Int16(_) => "Int16"
    @uabinary.Variant::UInt16(_) => "UInt16"
    @uabinary.Variant::Int32(_) => "Int32"
    @uabinary.Variant::UInt32(_) => "UInt32"
    @uabinary.Variant::Int64(_) => "Int64"
    @uabinary.Variant::UInt64(_) => "UInt64"
    @uabinary.Variant::Float(_) => "Float"
    @uabinary.Variant::Double(_) => "Double"
    @uabinary.Variant::String(_) => "String"
    @uabinary.Variant::NullString => "NullString"
    @uabinary.Variant::DateTime(_) => "DateTime"
    @uabinary.Variant::Guid(_) => "Guid"
    @uabinary.Variant::ByteString(_) => "ByteString"
    @uabinary.Variant::XmlElement(_) => "XmlElement"
    @uabinary.Variant::NodeId(_) => "NodeId"
    @uabinary.Variant::ExpandedNodeId(_) => "ExpandedNodeId"
    @uabinary.Variant::StatusCode(_) => "StatusCode"
    @uabinary.Variant::QualifiedName(_) => "QualifiedName"
    @uabinary.Variant::LocalizedText(_) => "LocalizedText"
    @uabinary.Variant::ExtensionObject(_) => "ExtensionObject"
    @uabinary.Variant::Array(_) => "Array"
    @uabinary.Variant::Nested(_) => "Nested"
    @uabinary.Variant::DataValue(_) => "DataValue"
    @uabinary.Variant::DiagnosticInfo(_) => "DiagnosticInfo"
  }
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
      println("xml element read failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
