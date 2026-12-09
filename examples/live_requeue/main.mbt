///|
/// Publish requeue -> reconnect -> ordered replay acceptance example.
///
/// Establishes a SecureChannel and Session against the controlled asyncua
/// server and probes the Temperature variable on a loop. Each probe is
/// recorded in a `PendingPublishRegistry` under the `Requeue` policy with its
/// encoded body and an attribution tag. When the controlled harness drops the
/// first server, the in-flight probe fails; the registry moves it into the
/// ordered replay queue instead of failing back. The example closes TCP,
/// resets the channel and session, reconnects and rebuilds the SecureChannel
/// and Session, then drains the replay queue: each entry gets a fresh request
/// handle and a fresh RequestHeader, is re-encoded and sent with a freshly
/// armed deadline, and its response is attributed back through the tag.
///
/// Difference from a live-but-silent server: stopping the server drops the TCP
/// link, so the probe fails on a transport/peer-close error rather than on an
/// open-but-unanswered socket. The open-but-silent idle-timeout scheduling and
/// exhaustion paths are covered by the controlled-clock tests in
/// `clientcore/notification_queue.mbt` and `clientcore/liveness.mbt`.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let host = "127.0.0.1"
  let port = 4840

  let mut connection = match
    @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("requeue: initial TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]

  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("requeue: initial establish failed: " + e)
    Ok(_) => ()
  }

  let node = @uabinary.string_node_id(2, "Demo.Temperature").unwrap()
  let tag = "read-temperature"
  let registry = match @clientcore.PendingPublishRegistry::new_requeue(5) {
    Err(e) => return Err(e)
    Ok(value) => value
  }

  let mut replayed = false
  let mut probes = 0
  while probes < 20 && !replayed {
    probes = probes + 1

    let old_handle = handle[0]
    let header = match
      session.active_request_header(
        old_handle,
        10_000L,
        timestamp=@services.ua_datetime_from_unix_millis(
          @transport.wall_clock_ms(),
        ),
      ) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    handle[0] = handle[0] + 1L
    let request = match
      @services.ReadRequest::new(
        header,
        0.0,
        @services.TimestampsToReturn::Neither,
        [@services.read_value(node)],
      ) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let body = @services.encode_read_request(request)
    match registry.mark_outstanding(old_handle, body, tag) {
      Err(e) => return Err("requeue: " + e)
      Ok(_) => ()
    }
    let old_deadline_at = @transport.now_ms() + 10_000L
    match connection.set_receive_timeout(10_000) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }

    match exchange(connection, channel, body) {
      Ok(response_body) => {
        registry.complete(old_handle)
        let value = match decode_temperature(response_body) {
          Err(e) => return Err(e)
          Ok(value) => value
        }
        if replayed {
          return Err("requeue: replay already completed")
        } else if probes == 1 {
          println("Baseline read: " + value.to_string())
        } else {
          println("Probe read: " + value.to_string())
        }
      }
      Err(reason) => {
        let disposition = match registry.on_timeout(old_handle) {
          Err(e) => return Err("requeue: " + e)
          Ok(value) => value
        }
        match disposition {
          @clientcore.TimeoutDisposition::Requeued(h) =>
            println(
              "Requeued handle=" +
              h.to_string() +
              " tag=" +
              tag +
              " body=" +
              body.length().to_string() +
              " bytes reason=" +
              reason,
            )
          @clientcore.TimeoutDisposition::FailedBack(h) =>
            return Err("requeue: request " + h.to_string() + " failed back")
        }

        @transport.sleep_ms(500)
        connection.close()
        let mut connected = false
        let mut attempt = 0
        let mut last_connect_error = "transport: TCP connect failed"
        while attempt < 6 && !connected {
          attempt = attempt + 1
          match @transport.connect_with_timeout(host, port, 2_000) {
            Ok(next) => {
              connection = next
              connected = true
            }
            Err(e) => {
              last_connect_error = e
              @transport.sleep_ms(500)
            }
          }
        }
        if !connected {
          return Err("requeue: reconnect TCP: " + last_connect_error)
        }
        channel.reset()
        session.reset()
        match establish(connection, channel, session, endpoint, handle) {
          Err(e) => return Err("requeue: rebuild: " + e)
          Ok(_) => ()
        }

        match
          replay_tracked(
            connection, channel, session, handle, registry, node, old_handle, tag,
            old_deadline_at,
          ) {
          Err(e) => return Err(e)
          Ok(_) => ()
        }
        replayed = true
      }
    }
    @transport.sleep_ms(300)
  }

  if !replayed {
    return Err("requeue: no request was requeued and replayed after reconnect")
  }
  close_session(connection, channel, session, handle)
  connection.close()
  Ok(())
}

///|
/// Drain the ordered replay queue, assign a fresh handle and RequestHeader,
/// re-encode the retained request, arm a fresh deadline, send it, and
/// attribute the response back through the entry tag.
fn replay_tracked(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  registry : @clientcore.PendingPublishRegistry,
  node : @uabinary.NodeId,
  old_handle : Int64,
  tag : String,
  old_deadline_at : Int64,
) -> Result[Double, String] {
  let replay = registry.take_requeue()
  if replay.length() != 1 {
    return Err("requeue: expected one replayed entry")
  }
  let entry = replay[0]
  if entry.handle != old_handle || entry.tag != tag {
    return Err("requeue: replay entry does not match the timed-out request")
  }

  let new_handle = handle[0]
  let new_header = match
    session.active_request_header(
      new_handle,
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  let new_request = match
    @services.ReadRequest::new(
      new_header,
      0.0,
      @services.TimestampsToReturn::Neither,
      [@services.read_value(node)],
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let new_body = @services.encode_read_request(new_request)
  match registry.mark_outstanding(new_handle, new_body, entry.tag) {
    Err(e) => return Err("requeue: " + e)
    Ok(_) => ()
  }

  let arm_now = @transport.now_ms()
  let fresh_deadline_at = arm_now + 10_000L
  match connection.set_receive_timeout(10_000) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  if entry.handle == new_handle {
    return Err("requeue: replay reused the old request handle")
  }
  println(
    "Replaying handle " +
    entry.handle.to_string() +
    " -> " +
    new_handle.to_string() +
    " tag=" +
    entry.tag,
  )
  match registry.entry_tag(new_handle) {
    Some(bound_tag) if bound_tag == entry.tag =>
      println("Attributed response by tag=" + bound_tag)
    _ => return Err("requeue: tag is not bound to the new handle")
  }
  println(
    "Replay deadline re-armed at now=" +
    arm_now.to_string() +
    " fresh deadline=" +
    fresh_deadline_at.to_string() +
    " fresh timeout=10000 ms (old deadline was " +
    old_deadline_at.to_string() +
    ")",
  )

  let replay_body = match exchange(connection, channel, new_body) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  registry.complete(new_handle)
  let value = match decode_temperature(replay_body) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  println(
    "Replayed handle " +
    entry.handle.to_string() +
    " -> " +
    new_handle.to_string() +
    " value=" +
    value.to_string(),
  )
  Ok(value)
}

///|
/// Decode one Temperature Double from a ReadResponse body.
fn decode_temperature(body : Array[Int32]) -> Result[Double, String] {
  let (response, end) = match @services.decode_read_response(body, 0) {
    Err(e) => return Err("requeue: decode ReadResponse: " + e)
    Ok(value) => value
  }
  if end != body.length() {
    return Err("requeue: trailing ReadResponse bytes")
  }
  if response.response_header.service_result != 0L ||
    response.results.length() != 1 {
    return Err("requeue: server did not return one successful result")
  }
  match response.results[0].value {
    Some(@uabinary.Variant::Double(value)) => Ok(value)
    _ => Err("requeue: expected a Double value")
  }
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
    "moon-opcua-client", endpoint, "moonbit-live-requeue", 60_000.0, 16_777_216L,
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
    return Err("requeue: trailing CreateSessionResponse bytes")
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
    return Err("requeue: trailing ActivateSessionResponse bytes")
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
      println("live requeue failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
