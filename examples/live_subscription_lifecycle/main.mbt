///|
/// Subscription lifecycle acceptance example against the controlled asyncua
/// server.
///
/// Establishes a SecureChannel and Session, creates a Subscription, creates a
/// monitored item on the Temperature variable, waits for one DataChange
/// notification over Publish, deletes the Subscription, and then observes a
/// short post-delete silence window for any further notification.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let host = "127.0.0.1"
  let port = 4840

  let connection = match @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("lifecycle: TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]

  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("lifecycle: establish failed: " + e)
    Ok(_) => ()
  }

  // 1. CreateSubscription (TypeId 787 -> 790).
  let sub_header = match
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
  let sub_request = match
    @services.CreateSubscriptionRequest::new(
      sub_header, 500.0, 10, 3, 0, true, 0,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let sub_body = match
    exchange(
      connection,
      channel,
      @services.encode_create_subscription_request(sub_request),
    ) {
    Err(e) => return Err("lifecycle: CreateSubscription transport: " + e)
    Ok(value) => value
  }
  let (sub_response, sub_end) = match
    @services.decode_create_subscription_response(sub_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if sub_end != sub_body.length() {
    return Err("lifecycle: trailing CreateSubscriptionResponse bytes")
  }
  if sub_response.response_header.service_result != 0L {
    return Err("lifecycle: CreateSubscription rejected")
  }
  let subscription_id = sub_response.subscription_id
  let tracker = match
    @clientcore.NotificationTracker::new(subscription_id, 3_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  println("Subscription created: id=" + subscription_id.to_string())

  // 2. CreateMonitoredItems (TypeId 751 -> 754).
  let item_header = match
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
  let monitored : @services.MonitoredItem = {
    client_handle: 1L,
    node_id: node,
    sampling_interval: 250.0,
    queue_size: 1,
    discard_oldest: true,
    attribute_id: 13L,
    event_filter: None,
  }
  let items_request = match
    @services.CreateMonitoredItemsRequest::new(
      item_header,
      subscription_id,
      @services.TimestampsToReturn::Neither,
      [monitored],
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let items_body = match
    exchange(
      connection,
      channel,
      @services.encode_create_monitored_items_request(items_request),
    ) {
    Err(e) => return Err("lifecycle: CreateMonitoredItems transport: " + e)
    Ok(value) => value
  }
  let (items_response, items_end) = match
    @services.decode_create_monitored_items_response(items_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if items_end != items_body.length() {
    return Err("lifecycle: trailing CreateMonitoredItemsResponse bytes")
  }
  if items_response.results.length() != 1 {
    return Err("lifecycle: expected one monitored item result")
  }
  let item_result = items_response.results[0]
  if item_result.status_code != 0L {
    return Err("lifecycle: monitored item creation rejected")
  }
  println(
    "Monitored item created: id=" + item_result.monitored_item_id.to_string(),
  )

  // 3. Publish until a DataChange notification arrives (TypeId 826 -> 829).
  let mut notified = false
  let mut publish_round = 0
  while publish_round < 5 && !notified {
    publish_round = publish_round + 1
    let pub_header = match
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
    let pub_request : @services.PublishRequest = {
      request_header: pub_header,
      acknowledgements: [],
    }
    let now = @transport.now_ms()
    match tracker.arm_publish(now, pub_header.timeout_hint) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
    match connection.set_receive_timeout(pub_header.timeout_hint.to_int()) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
    let pub_body = match
      exchange(
        connection,
        channel,
        @services.encode_publish_request(pub_request),
      ) {
      Err(e) => {
        let reason = if tracker.publish_timed_out(@transport.now_ms()) {
          "lifecycle: Publish timed out: " + e
        } else {
          "lifecycle: Publish transport: " + e
        }
        return Err(reason)
      }
      Ok(value) => value
    }
    let (pub_response, pub_end) = match
      @services.decode_publish_response(pub_body, 0) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if pub_end != pub_body.length() {
      return Err("lifecycle: trailing PublishResponse bytes")
    }
    match pub_response.matches_subscription(subscription_id) {
      Err(e) => return Err(e)
      Ok(matched) => ignore(matched)
    }
    tracker.clear_publish_deadline()
    match
      tracker.record(
        pub_response.notification.sequence_number,
        @transport.now_ms(),
      ) {
      Err(e) => return Err(e)
      Ok(@clientcore.NotifyOutcome::Duplicate) => continue
      Ok(@clientcore.NotifyOutcome::Stale(_)) =>
        return Err("lifecycle: received a stale notification")
      Ok(@clientcore.NotifyOutcome::SkippedAhead(missed)) =>
        println("Publish skipped ahead: " + missed.to_string() + " missed")
      Ok(@clientcore.NotifyOutcome::Accepted) => ()
    }
    if pub_response.notification.items.length() > 0 {
      notified = true
      for item in pub_response.notification.items {
        match item.value.value {
          Some(@uabinary.Variant::Double(value)) =>
            println(
              "DataChange: client_handle=" +
              item.client_handle.to_string() +
              " value=" +
              value.to_string(),
            )
          _ => return Err("lifecycle: expected a Double notification value")
        }
      }
    }
  }
  if !notified {
    return Err("lifecycle: no DataChange notification within Publish rounds")
  }

  // 4. DeleteSubscriptions (TypeId 847 -> 850); the per-subscription result
  //    must be Good (0).
  let del_header = match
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
  let del_request = match
    @services.DeleteSubscriptionsRequest::new(del_header, [subscription_id]) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let del_body = match
    exchange(
      connection,
      channel,
      @services.encode_delete_subscriptions_request(del_request),
    ) {
    Err(e) => return Err("lifecycle: DeleteSubscriptions transport: " + e)
    Ok(value) => value
  }
  let (del_response, del_end) = match
    @services.decode_delete_subscriptions_response(del_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if del_end != del_body.length() {
    return Err("lifecycle: trailing DeleteSubscriptionsResponse bytes")
  }
  if del_response.results.length() != 1 || del_response.results[0] != 0L {
    return Err("lifecycle: DeleteSubscriptions reported a failure")
  }
  println("Subscription deleted: status=Good")

  // 5. Post-delete silence observation. After a Good delete we issue at most
  //    two short Publish rounds inside a 2000 ms budget. Any surviving
  //    DataChange item would be a regression; a transport/decode error here
  //    only ends the observation early and is logged, not treated as a deleted
  //    subscription still pushing events. This is a bounded observation, not a
  //    protocol proof that the server purged every queued notification.
  let mut silence_rounds = 0
  let mut silence_notifications = 0
  let mut silence_broken = false
  while silence_rounds < 2 && !silence_broken {
    silence_rounds = silence_rounds + 1
    let silence_header = match
      session.active_request_header(
        handle[0],
        1_000L,
        timestamp=@services.ua_datetime_from_unix_millis(
          @transport.wall_clock_ms(),
        ),
      ) {
      Err(e) => {
        println("Post-delete silence: header failed: " + e)
        break
      }
      Ok(value) => value
    }
    handle[0] = handle[0] + 1L
    let silence_request : @services.PublishRequest = {
      request_header: silence_header,
      acknowledgements: [],
    }
    match connection.set_receive_timeout(1_000) {
      Err(e) => {
        println("Post-delete silence: timeout set failed: " + e)
        break
      }
      Ok(_) => ()
    }
    let silence_body = match
      exchange(
        connection,
        channel,
        @services.encode_publish_request(silence_request),
      ) {
      Err(e) => {
        println(
          "Post-delete silence: round " +
          silence_rounds.to_string() +
          " ended early: " +
          e,
        )
        break
      }
      Ok(value) => value
    }
    let (silence_response, silence_end) = match
      @services.decode_publish_response(silence_body, 0) {
      Err(e) => {
        println(
          "Post-delete silence: round " +
          silence_rounds.to_string() +
          " decode ended early: " +
          e,
        )
        break
      }
      Ok(value) => value
    }
    if silence_end != silence_body.length() {
      println("Post-delete silence: trailing bytes, ending observation")
      break
    }
    silence_notifications = silence_notifications +
      silence_response.notification.items.length()
    if silence_response.notification.items.length() > 0 {
      silence_broken = true
    }
  }
  if silence_broken {
    return Err(
      "lifecycle: received a DataChange after the subscription was deleted",
    )
  }
  println(
    "Post-delete silence: observed " +
    silence_rounds.to_string() +
    " of up to 2 rounds, " +
    silence_notifications.to_string() +
    " notifications after delete (2000 ms budget)",
  )

  close_session(connection, channel, session, handle)
  connection.close()
  Ok(())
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
    "moon-opcua-client", endpoint, "moonbit-live-subscription-lifecycle", 60_000.0,
    16_777_216L,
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
    return Err("lifecycle: trailing CreateSessionResponse bytes")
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
    return Err("lifecycle: trailing ActivateSessionResponse bytes")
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
      println("live subscription lifecycle failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
