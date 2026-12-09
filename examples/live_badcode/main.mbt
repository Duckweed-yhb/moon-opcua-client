///|
/// Real-link bad StatusCode acceptance example against the controlled asyncua
/// server. Three rejected paths are exercised over the real UA-TCP transport:
///
///   1. Read a NodeId that does not exist; the result must carry a bad
///      StatusCode (BadNodeIdUnknown class) and the session must remain usable
///      for a subsequent Good Read.
///   2. Write a read-only variable; the per-node Write result must carry a bad
///      StatusCode (BadNotWritable or BadUserAccessDenied class), paired in
///      request order.
///   3. DeleteSubscriptions for an unknown subscription id; the result must
///      retain the bad StatusCode instead of being dropped by the client.
///
/// Success paths are not re-asserted here; this example only records the bad
/// StatusCode returned on each rejected path.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let connection = match
    @transport.connect_with_timeout("127.0.0.1", 4840, 5_000) {
    Err(e) => return Err("badcode: TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]

  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("badcode: establish failed: " + e)
    Ok(_) => ()
  }

  // 1. Read an unknown NodeId. The response result must be bad; the session
  //    is then reused for a Good Read to prove the client did not break.
  let unknown = @uabinary.string_node_id(2, "Does.Not.Exist").unwrap()
  let read_header = match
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
  let read_request = @services.ReadRequest::new(
    read_header,
    0.0,
    @services.TimestampsToReturn::Neither,
    [@services.read_value(unknown)],
  ).unwrap()
  let read_body = match
    exchange(connection, channel, @services.encode_read_request(read_request)) {
    Err(e) => return Err("badcode: Read transport: " + e)
    Ok(value) => value
  }
  let (read_response, read_end) = match
    @services.decode_read_response(read_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if read_end != read_body.length() {
    return Err("badcode: trailing ReadResponse bytes")
  }
  let read_paired = match read_request.pair_response(read_response) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let unknown_status = read_paired[0].data_value.status_code.unwrap_or(0L)
  if !is_bad(unknown_status) {
    return Err("badcode: expected a bad StatusCode for unknown node, got Good")
  }
  println("BadCode read unknown node: status=0x" + hex32(unknown_status))

  // Session reuse: a normal Good Read on Temperature after the bad Read.
  let temperature = @uabinary.string_node_id(2, "Demo.Temperature").unwrap()
  let reuse_header = match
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
  let reuse_request = @services.ReadRequest::new(
    reuse_header,
    0.0,
    @services.TimestampsToReturn::Neither,
    [@services.read_value(temperature)],
  ).unwrap()
  let reuse_body = match
    exchange(connection, channel, @services.encode_read_request(reuse_request)) {
    Err(e) => return Err("badcode: reuse Read transport: " + e)
    Ok(value) => value
  }
  let (reuse_response, reuse_end) = match
    @services.decode_read_response(reuse_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if reuse_end != reuse_body.length() {
    return Err("badcode: trailing reuse ReadResponse bytes")
  }
  let reuse_paired = match reuse_request.pair_response(reuse_response) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let reuse_status = reuse_paired[0].data_value.status_code.unwrap_or(0L)
  if reuse_status != 0L {
    return Err(
      "badcode: session reuse Read failed with StatusCode 0x" +
      hex32(reuse_status),
    )
  }
  println("Session reuse after bad read: Good")

  // 2. Write a read-only variable (Pressure). The per-node Write result must
  //    be bad; the result array keeps request order.
  let pressure = @uabinary.string_node_id(2, "Demo.Pressure").unwrap()
  let write_header = match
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
  let write_payload : @uabinary.DataValue = {
    value: Some(@uabinary.double_variant(99.9)),
    status_code: None,
  }
  let write_request = @services.WriteRequest::new(write_header, [
    @services.write_value(pressure, write_payload),
  ]).unwrap()
  let write_body = match
    exchange(connection, channel, @services.encode_write_request(write_request)) {
    Err(e) => return Err("badcode: Write transport: " + e)
    Ok(value) => value
  }
  let (write_response, write_end) = match
    @services.decode_write_response(write_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if write_end != write_body.length() {
    return Err("badcode: trailing WriteResponse bytes")
  }
  let write_statuses = match write_request.pair_response(write_response) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let write_status = write_statuses[0]
  if !is_bad(write_status) {
    return Err("badcode: expected a bad StatusCode for readonly node, got Good")
  }
  println("BadCode write readonly node: status=0x" + hex32(write_status))

  // 3. DeleteSubscriptions for an unknown subscription id. The bad result
  //    must be retained in the response array, not dropped.
  let delete_header = match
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
  let delete_request = @services.DeleteSubscriptionsRequest::new(
    delete_header,
    [999_999L],
  ).unwrap()
  let delete_body = match
    exchange(
      connection,
      channel,
      @services.encode_delete_subscriptions_request(delete_request),
    ) {
    Err(e) => return Err("badcode: DeleteSubscriptions transport: " + e)
    Ok(value) => value
  }
  let (delete_response, delete_end) = match
    @services.decode_delete_subscriptions_response(delete_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if delete_end != delete_body.length() {
    return Err("badcode: trailing DeleteSubscriptionsResponse bytes")
  }
  if delete_response.results.length() != 1 {
    return Err("badcode: expected one DeleteSubscriptions result")
  }
  let delete_status = delete_response.results[0]
  if !is_bad(delete_status) {
    return Err(
      "badcode: expected a bad StatusCode for unknown subscription, got Good",
    )
  }
  println(
    "BadCode delete unknown subscription: status=0x" + hex32(delete_status),
  )

  close_session(connection, channel, session, handle)
  connection.close()
  Ok(())
}

///|
/// A StatusCode is bad when the severity bit (0x80000000) is set.
fn is_bad(status : Int64) -> Bool {
  (status & 0x8000_0000L) != 0L
}

///|
/// Render the low 32 bits of a StatusCode as an 8-digit uppercase hex string.
fn hex32(code : Int64) -> String {
  let digits : Array[String] = [
    "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E", "F",
  ]
  let mut out = ""
  let value = code & 0xFFFF_FFFFL
  for i = 0; i < 8; i = i + 1 {
    let shift = (7 - i) * 4
    let nibble = ((value >> shift) & 0xF).to_int()
    out = out + digits[nibble]
  }
  out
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
    "moon-opcua-client", endpoint, "moonbit-live-badcode", 60_000.0, 16_777_216L,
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
    return Err("badcode: trailing CreateSessionResponse bytes")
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
    return Err("badcode: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(())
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
      println("live badcode failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
