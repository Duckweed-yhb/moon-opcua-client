///|
/// Real-link inbound multi-chunk SecureConversation acceptance against the
/// controlled asyncua server.
///
/// The client declares a small ``ReceiveBufferSize`` in its HELLO, so the peer
/// splits its outbound chunks at that negotiated receive capacity. A Read of
/// the long read-only ``Demo.LargeText`` node produces a response that exceeds
/// one chunk; the client accumulates the continuation (`C`) chunks and the
/// final (`F`) chunk in arrival order, validates the consecutive SequenceNumbers
/// and shared RequestId through the reassembler, and asserts the decoded value
/// matches the stored payload byte for byte.
///
/// This example only exercises the local controlled-server link. It does not
/// claim OPC Foundation certification or a CTT result.
fn run(recv_buffer : Int64) -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let connection = match
    @transport.connect_with_timeout("127.0.0.1", 4840, 5_000) {
    Err(e) => return Err("inbound chunk: TCP connect failed: " + e)
    Ok(value) => value
  }
  // Declared receive capacity: the peer splits outbound chunks at this limit.
  // The send buffer stays at the default so our small outbound frames are not
  // constrained.
  let channel = match
    @clientcore.ClientHandshake::new_with_buffers(
      endpoint, recv_buffer, 65_535L,
    ) {
    Err(e) => return Err("inbound chunk: handshake limits: " + e)
    Ok(value) => value
  }
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]

  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("inbound chunk: establish failed: " + e)
    Ok(_) => ()
  }

  let negotiated = match channel.negotiated_payload_limit() {
    Err(e) => return Err("inbound chunk: negotiated limit: " + e)
    Ok(value) => value
  }
  println("Negotiated limit: payload_bytes=" + negotiated.to_string())

  let pattern = "abcdefghij"
  let mut expected = ""
  for _ in 0..<250 {
    expected = expected + pattern
  }

  let node = @uabinary.string_node_id(2, "Demo.LargeText").unwrap()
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
    [@services.read_value(node)],
  ).unwrap()
  let (read_body, frames) = match
    exchange_inbound(
      connection,
      channel,
      @services.encode_read_request(read_request),
    ) {
    Err(e) => return Err("inbound chunk: Read transport: " + e)
    Ok(value) => value
  }

  let c_count = count_chunk_type(frames, 0x43)
  let f_count = count_chunk_type(frames, 0x46)
  if frames.length() <= 1 || c_count < 1 {
    return Err(
      "inbound chunk: server response was not split into multiple chunks",
    )
  }
  let sizes : Array[String] = []
  let sequences : Array[String] = []
  for frame in frames {
    sizes.push(frame.length().to_string())
    let (sequence, _) = match @uatcp.read_u32_le(frame, 16) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    sequences.push(sequence.to_string())
  }
  println(
    "Inbound chunks: recv_buffer=" +
    recv_buffer.to_string() +
    " total=" +
    frames.length().to_string() +
    " c=" +
    c_count.to_string() +
    " f=" +
    f_count.to_string() +
    " bytes=" +
    join_csv(sizes) +
    " sequences=" +
    join_csv(sequences),
  )

  let (read_response, read_end) = match
    @services.decode_read_response(read_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if read_end != read_body.length() {
    return Err("inbound chunk: trailing ReadResponse bytes")
  }
  let read_paired = match read_request.pair_response(read_response) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let read_status = read_paired[0].data_value.status_code.unwrap_or(0L)
  if read_status != 0L {
    return Err("inbound chunk: read StatusCode 0x" + read_status.to_string())
  }
  let actual = match read_paired[0].data_value.value {
    Some(@uabinary.Variant::String(text)) => text
    _ => return Err("inbound chunk: expected a String value")
  }
  if actual != expected {
    return Err(
      "inbound chunk: reassembled value mismatch, expected " +
      @uatcp.utf8_encode(expected).length().to_string() +
      " bytes, got " +
      @uatcp.utf8_encode(actual).length().to_string() +
      " bytes",
    )
  }
  println(
    "LargeText: " + @uatcp.utf8_encode(actual).length().to_string() + " bytes",
  )

  close_session(connection, channel, session, handle)
  connection.close()
  Ok(())
}

///|
/// Count chunks of one UA-TCP chunk type in an assembled response.
fn count_chunk_type(frames : Array[Array[Int32]], want : Int32) -> Int32 {
  let mut count = 0
  for frame in frames {
    let header = match @uatcp.decode_header(frame) {
      Err(_) => return count
      Ok(value) => value
    }
    if header.chunk_type == want {
      count = count + 1
    }
  }
  count
}

///|
/// Join a list of small strings with commas for the evidence marker line.
fn join_csv(values : Array[String]) -> String {
  let mut out = ""
  for index, value in values {
    if index > 0 {
      out = out + ","
    }
    out = out + value
  }
  out
}

///|
/// Send one single-frame request, then collect every chunk of the matching
/// response until its final (`F`) chunk. The reassembler validates chunk
/// headers, consecutive SequenceNumbers and the shared RequestId before the
/// body is correlated against the outstanding request.
fn exchange_inbound(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  body : Array[Int32],
) -> Result[(Array[Int32], Array[Array[Int32]]), String] {
  let frame = match channel.send_service(body) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let frames : Array[Array[Int32]] = []
  while true {
    let chunk = match connection.read_frame() {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let header = match @uatcp.decode_header(chunk) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if header.chunk_type == 0x41 {
      return Err("inbound chunk: peer sent an abort (`A`) chunk")
    }
    frames.push(chunk)
    if header.chunk_type == 0x46 {
      break
    }
    if header.chunk_type != 0x43 {
      return Err("inbound chunk: unsupported chunk type")
    }
  }
  let assembled = match channel.accept_service_frames(frames) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok((assembled, frames))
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
    "moon-opcua-client", endpoint, "moonbit-live-inbound-chunk", 60_000.0, 16_777_216L,
  ).unwrap()
  let (create_body, _) = match
    exchange_inbound(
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
    return Err("inbound chunk: trailing CreateSessionResponse bytes")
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
  let (activate_body, _) = match
    exchange_inbound(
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
    return Err("inbound chunk: trailing ActivateSessionResponse bytes")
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
  let (body, _) = match
    exchange_inbound(
      connection,
      channel,
      @services.encode_close_session_request(close),
    ) {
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
  let args = @env.args()
  let recv_buffer = if args.length() >= 2 {
    @string.parse_int(args[1]) catch {
      _ => {
        println("inbound chunk: invalid receive buffer size")
        @env.exit(1)
      }
    }
  } else {
    300
  }
  match run(recv_buffer.to_int64()) {
    Err(reason) => {
      println("live inbound chunk failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
