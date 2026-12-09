///|
/// Reconnect supervisor acceptance example.
///
/// Establishes a SecureChannel and Session against the controlled asyncua
/// server, reads the Temperature variable once, then probes on a loop. A
/// dropped link is recorded against the retry planner; on Retry the example
/// opens a fresh TCP connection, resets the channel and session state, and
/// rebuilds the SecureChannel and Session before the next probe.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let host = "127.0.0.1"
  let port = 4840
  let policy = match @clientcore.ReconnectPolicy::new(5, 500L, 2_000L, 2.0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let planner = @clientcore.ReconnectPlanner::new(policy)

  let mut connection = match
    @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("reconnect: initial TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]

  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("reconnect: initial establish failed: " + e)
    Ok(_) => ()
  }
  planner.record_success()

  let first = match read_temperature(connection, channel, session, handle) {
    Err(e) => return Err("reconnect: first read failed: " + e)
    Ok(value) => value
  }
  println("First read: " + first.to_string())

  // Keep probing on a loop. A dropped link is recorded against the planner;
  // after a successful rebuild the next healthy read confirms a steady link.
  // The interval keeps the process alive long enough for the harness to drop
  // the server mid-probe; it is an acceptance example, not a service daemon.
  let mut reconnect_seen = false
  let mut probes = 0
  while probes < 20 {
    probes = probes + 1
    match read_temperature(connection, channel, session, handle) {
      Ok(value) => {
        planner.record_success()
        if reconnect_seen {
          println("Steady read: " + value.to_string())
          close_session(connection, channel, session, handle)
          connection.close()
          return Ok(())
        }
      }
      Err(reason) =>
        match planner.record_failure(reason) {
          @clientcore.RetryDecision::Retry(backoff) => {
            println(
              "Reconnecting after " + backoff.to_string() + " ms: " + reason,
            )
            @transport.sleep_ms(backoff.to_int())
            connection.close()
            let next = match
              @transport.connect_with_timeout(host, port, 5_000) {
              Err(e) => {
                ignore(planner.record_failure("reconnect TCP: " + e))
                continue
              }
              Ok(value) => value
            }
            connection = next
            channel.reset()
            session.reset()
            match establish(connection, channel, session, endpoint, handle) {
              Err(e) => {
                ignore(planner.record_failure("rebuild: " + e))
                continue
              }
              Ok(_) => ()
            }
            planner.record_success()
            reconnect_seen = true
            println("Reconnected and session rebuilt")
          }
          @clientcore.RetryDecision::Exhausted(_) =>
            return Err("reconnect: retry budget exhausted")
          @clientcore.RetryDecision::Cancelled(_) =>
            return Err("reconnect: reconnect cancelled")
        }
    }
    @transport.sleep_ms(400)
  }
  return Err("reconnect: no confirmed steady read after reconnect")
}

///|
/// Run HEL/ACK -> OPN -> CreateSession -> ActivateSession on one connection.
fn establish(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  endpoint : String,
  handle : Array[Int64],
) -> Result[Unit, String] {
  let hello = match channel.start() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(hello) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let ack = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match channel.accept_transport_response(ack) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }

  let open_header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    handle[0],
    10_000L,
  ).unwrap()
  handle[0] = handle[0] + 1L
  let open_request = @services.OpenSecureChannelRequest::issue_none(
    open_header, 600_000L,
  ).unwrap()
  let open_frame = match channel.open_channel(open_request) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(open_frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let open_response = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match channel.accept_open_response(open_response) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }

  match session.begin_create_with_handle(handle[0]) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let create_header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    handle[0],
    10_000L,
  ).unwrap()
  handle[0] = handle[0] + 1L
  let create = @services.CreateSessionRequest::anonymous_none(
    create_header, "urn:moonbit:moon-opcua-client", "https://github.com/Duckweed-yhb/moon-opcua-client",
    "moon-opcua-client", endpoint, "moonbit-live-reconnect", 60_000.0, 16_777_216L,
  ).unwrap()
  let create_body = match
    exchange(
      connection,
      channel,
      @services.encode_create_session_request(create),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (created, create_end) = match
    @services.decode_create_session_response(create_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if create_end != create_body.length() {
    return Err("reconnect: trailing CreateSessionResponse bytes")
  }
  match session.accept_create_response(created) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }

  let activate = match
    session.begin_activation(
      handle[0],
      10_000L,
      session.anonymous_policy_or("anonymous"),
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  let activate_body = match
    exchange(
      connection,
      channel,
      @services.encode_activate_session_request(activate),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (activated, activate_end) = match
    @services.decode_activate_session_response(activate_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if activate_end != activate_body.length() {
    return Err("reconnect: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(())
}

///|
/// Read the fixed Temperature Double node through the active Session.
fn read_temperature(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Result[Double, String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  let node = @uabinary.string_node_id(2, "Demo.Temperature").unwrap()
  let read = @services.ReadRequest::new(
    header,
    0.0,
    @services.TimestampsToReturn::Neither,
    [@services.read_value(node)],
  ).unwrap()
  let body = match
    exchange(connection, channel, @services.encode_read_request(read)) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_read_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() {
    return Err("reconnect: trailing ReadResponse bytes")
  }
  if response.response_header.service_result != 0L ||
    response.results.length() != 1 {
    return Err("reconnect: server did not return one successful result")
  }
  match response.results[0].value {
    Some(@uabinary.Variant::Double(value)) => Ok(value)
    _ => Err("reconnect: expected a Double value")
  }
}

///|
/// Best-effort clean Session close; transport close is owned by the caller.
fn close_session(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Unit {
  let close = match
    session.begin_close(
      handle[0],
      10_000L,
      true,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(_) => return
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  let body = match
    exchange(connection, channel, @services.encode_close_session_request(close)) {
    Err(_) => return
    Ok(value) => value
  }
  match @services.decode_close_session_response(body, 0) {
    Err(_) => ()
    Ok((closed, _)) => ignore(session.accept_close(closed))
  }
}

///|
fn exchange(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  body : Array[Int32],
) -> Result[Array[Int32], String] {
  let frame = match channel.send_service(body) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let response = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  channel.accept_service_response(response)
}

///|
fn main {
  match run() {
    Err(reason) => {
      println("live reconnect failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
