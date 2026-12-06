///|
/// Run the fixed acceptance scenario documented in README.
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
  let open_header = @services.RequestHeader::anonymous(0L, 1L, 10_000L).unwrap()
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
  session.begin_create().unwrap()
  let create_header = @services.RequestHeader::anonymous(0L, 2L, 10_000L).unwrap()
  let create = @services.CreateSessionRequest::anonymous_none(
    create_header, "urn:moonbit:moon-opcua-client", "https://github.com/Duckweed-yhb/moon-opcua-client",
    "moon-opcua-client", endpoint, "moonbit-live-read", 60_000.0, 16_777_216L,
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
    return Err("live-read: trailing CreateSessionResponse bytes")
  }
  match session.accept_create_response(created) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session created")

  let activate = match session.begin_activation(3L, 10_000L, "anonymous") {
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
    return Err("live-read: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session activated")

  let read_header = match session.active_request_header(4L, 10_000L) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let node = @uabinary.string_node_id(2, "Demo.Temperature").unwrap()
  let read = @services.ReadRequest::new(
    read_header,
    0.0,
    @services.TimestampsToReturn::Neither,
    [@services.read_value(node)],
  ).unwrap()
  let read_body = match
    exchange(connection, channel, @services.encode_read_request(read)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (response, read_end) = match
    @services.decode_read_response(read_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if read_end != read_body.length() {
    return Err("live-read: trailing ReadResponse bytes")
  }
  if response.response_header.service_result != 0L ||
    response.results.length() != 1 {
    return Err("live-read: server did not return one successful result")
  }
  let value = match response.results[0].value {
    Some(@uabinary.Variant::Double(value)) => value
    _ => return Err("live-read: expected a Double value")
  }
  let status = response.results[0].status_code.unwrap_or(0L)
  if status != 0L {
    return Err("live-read: bad node StatusCode " + status.to_string())
  }
  println("Node: ns=2;s=Demo.Temperature")
  println("Status: Good")
  println("Value: " + value.to_string())

  let close = match session.begin_close(5L, 10_000L, true) {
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
    return Err("live-read: trailing CloseSessionResponse bytes")
  }
  match session.accept_close(closed) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session closed")
  Ok(())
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
      println("live read failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
