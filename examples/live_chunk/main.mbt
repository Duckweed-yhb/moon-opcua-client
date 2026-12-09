///|
/// Real-link multi-chunk SecureConversation acceptance against the controlled
/// asyncua server.
///
/// A long ASCII String is written to the writable ``Demo.Greeting`` node. The
/// send side splits the Write body into continuation (`C`) chunks plus one
/// final (`F`) chunk, each with a consecutive SequenceNumber and the same
/// RequestId. The controlled server reassembles the chunks, stores the value,
/// and the client reads it back over the real UA-TCP transport. The read-back
/// string must match the written payload byte for byte.
///
/// The forced-split write below passes an explicit small per-chunk limit to
/// `send_service_frames`; that entry stays available for harnesses and tests
/// that need a fixed chunk size. The negotiated default path
/// (`send_service_frames_negotiated`) derives the ceiling from the UA-TCP
/// buffers, and its resulting limit is printed for the record.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let connection = match
    @transport.connect_with_timeout("127.0.0.1", 4840, 5_000) {
    Err(e) => return Err("chunk: TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]

  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("chunk: establish failed: " + e)
    Ok(_) => ()
  }

  let negotiated = match channel.negotiated_payload_limit() {
    Err(e) => return Err("chunk: negotiated limit: " + e)
    Ok(value) => value
  }
  println("Negotiated limit: payload_bytes=" + negotiated.to_string())

  // Build a 400-byte ASCII payload. ASCII keeps UTF-8 byte count equal to the
  // character count, so the read-back comparison is exact.
  let pattern = "abcdefghij"
  let mut expected = ""
  for _ in 0..<40 {
    expected = expected + pattern
  }

  let greeting = @uabinary.string_node_id(2, "Demo.Greeting").unwrap()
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
    value: Some(@uabinary.string_variant(expected)),
    status_code: None,
  }
  let write_request = @services.WriteRequest::new(write_header, [
    @services.write_value(greeting, write_payload),
  ]).unwrap()
  let (write_body, chunk_count) = match
    exchange_frames(
      connection,
      channel,
      @services.encode_write_request(write_request),
      MAX_PAYLOAD,
    ) {
    Err(e) => return Err("chunk: chunked Write transport: " + e)
    Ok(value) => value
  }
  if chunk_count <= 1 {
    return Err("chunk: Write was not split into multiple chunks")
  }
  let (write_response, write_end) = match
    @services.decode_write_response(write_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if write_end != write_body.length() {
    return Err("chunk: trailing WriteResponse bytes")
  }
  let write_statuses = match write_request.pair_response(write_response) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if write_response.response_header.service_result != 0L ||
    write_statuses[0] != 0L {
    return Err(
      "chunk: Write rejected with StatusCode " + write_statuses[0].to_string(),
    )
  }
  println(
    "Chunked write: frames=" +
    chunk_count.to_string() +
    " payload_bytes=" +
    @uatcp.utf8_encode(expected).length().to_string(),
  )

  // Read the value back over the same session; the reassembled Write must have
  // reached the server intact.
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
    [@services.read_value(greeting)],
  ).unwrap()
  let read_body = match
    exchange(connection, channel, @services.encode_read_request(read_request)) {
    Err(e) => return Err("chunk: Read transport: " + e)
    Ok(value) => value
  }
  let (read_response, read_end) = match
    @services.decode_read_response(read_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if read_end != read_body.length() {
    return Err("chunk: trailing ReadResponse bytes")
  }
  let read_paired = match read_request.pair_response(read_response) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let read_status = read_paired[0].data_value.status_code.unwrap_or(0L)
  if read_status != 0L {
    return Err("chunk: read-back StatusCode 0x" + read_status.to_string())
  }
  let actual = match read_paired[0].data_value.value {
    Some(@uabinary.Variant::String(text)) => text
    _ => return Err("chunk: read-back expected a String value")
  }
  if actual != expected {
    return Err(
      "chunk: read-back mismatch, expected " +
      @uatcp.utf8_encode(expected).length().to_string() +
      " bytes, got " +
      @uatcp.utf8_encode(actual).length().to_string() +
      " bytes",
    )
  }
  println(
    "Read back: " + @uatcp.utf8_encode(actual).length().to_string() + " bytes",
  )

  close_session(connection, channel, session, handle)
  connection.close()
  Ok(())
}

///|
/// Per-chunk service-byte ceiling used to force continuation chunks.
const MAX_PAYLOAD : Int32 = 24

///|
/// Split one service body into chunks, write every frame in order, then read
/// the single-chunk response. Returns the response body and the outbound
/// chunk count.
fn exchange_frames(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  body : Array[Int32],
  max_payload : Int32,
) -> Result[(Array[Int32], Int32), String] {
  let frames = match channel.send_service_frames(body, max_payload) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  for frame in frames {
    match connection.write_frame(frame) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  let response = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match channel.accept_service_response(response) {
    Err(e) => return Err(e)
    Ok(value) => Ok((value, frames.length()))
  }
}

///|
/// Single-chunk exchange used for the read-back request.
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
    "moon-opcua-client", endpoint, "moonbit-live-chunk", 60_000.0, 16_777_216L,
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
    return Err("chunk: trailing CreateSessionResponse bytes")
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
    return Err("chunk: trailing ActivateSessionResponse bytes")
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
fn main {
  match run() {
    Err(reason) => {
      println("live chunk failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
