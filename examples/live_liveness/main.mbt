///|
/// KeepAlive idle timeout -> reconnect -> subscription rebuild acceptance example.
///
/// Establishes a SecureChannel and Session against the controlled asyncua
/// server, creates a Subscription and monitors the Temperature variable. The
/// Publish loop feeds activity into a `SubscriptionLiveness` supervisor. When
/// the server goes silent (the controlled harness stops the first instance),
/// the idle window expires, the supervisor records a failure and schedules a
/// reconnect; after a fresh TCP/SecureChannel/Session is rebuilt the
/// subscription and monitored item are re-created, the supervisor recovers,
/// and a resumed DataChange confirms the link is healthy again.
///
/// The pure live-but-silent Publish behavior is covered by the controlled-clock
/// liveness tests in `clientcore/liveness.mbt`; this example reproduces the
/// reconnect and rebuild over the real UA-TCP transport against asyncua.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let host = "127.0.0.1"
  let port = 4840

  let mut connection = match
    @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("liveness: initial TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]

  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("liveness: initial establish failed: " + e)
    Ok(_) => ()
  }

  let mut subscription_id = match
    create_subscription(connection, channel, session, handle) {
    Err(e) => return Err("liveness: initial CreateSubscription failed: " + e)
    Ok(value) => value
  }
  match
    create_monitored(connection, channel, session, handle, subscription_id) {
    Err(e) => return Err("liveness: initial monitored item failed: " + e)
    Ok(_) => ()
  }

  let mut tracker = match
    @clientcore.NotificationTracker::new(subscription_id, 3_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut policy = match
    @clientcore.ReconnectPolicy::new(5, 500L, 2_000L, 2.0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut planner = @clientcore.ReconnectPlanner::new(policy)
  let mut liveness = @clientcore.SubscriptionLiveness::new(tracker, planner)
  liveness.recovered(@transport.now_ms())
  println("Subscription created: id=" + subscription_id.to_string())

  let mut reconnected = false
  let mut resumed = false
  let mut rounds = 0
  while rounds < 40 && !resumed {
    rounds = rounds + 1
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
    let outcome = exchange(
      connection,
      channel,
      @services.encode_publish_request(pub_request),
    )
    match outcome {
      Ok(pub_body) => {
        let (pub_response, pub_end) = match
          @services.decode_publish_response(pub_body, 0) {
          Err(e) => return Err("liveness: decode Publish: " + e)
          Ok(value) => value
        }
        if pub_end != pub_body.length() {
          return Err("liveness: trailing PublishResponse bytes")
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
            return Err("liveness: received a stale notification")
          Ok(@clientcore.NotifyOutcome::SkippedAhead(missed)) =>
            println("Publish skipped ahead: " + missed.to_string() + " missed")
          Ok(@clientcore.NotifyOutcome::Accepted) => ()
        }
        if pub_response.notification.items.length() > 0 {
          for item in pub_response.notification.items {
            match item.value.value {
              Some(@uabinary.Variant::Double(value)) =>
                if reconnected {
                  resumed = true
                  println("Resumed after reconnect: value=" + value.to_string())
                } else {
                  println("DataChange: value=" + value.to_string())
                }
              _ => return Err("liveness: expected a Double notification value")
            }
          }
        } else {
          liveness.note_activity(@transport.now_ms())
        }
      }
      Err(reason) => {
        let outcome = liveness.poll(@transport.now_ms())
        match outcome {
          @clientcore.LivenessOutcome::Healthy => {
            @transport.sleep_ms(300)
            continue
          }
          @clientcore.LivenessOutcome::ReconnectScheduled(backoff) => {
            println(
              "KeepAlive idle timeout, reconnecting after " +
              backoff.to_string() +
              " ms: " +
              reason,
            )
            @transport.sleep_ms(backoff.to_int())
            connection.close()
            let next = match
              @transport.connect_with_timeout(host, port, 5_000) {
              Err(e) => {
                ignore(liveness.cancel("reconnect TCP: " + e))
                continue
              }
              Ok(value) => value
            }
            connection = next
            channel.reset()
            session.reset()
            match establish(connection, channel, session, endpoint, handle) {
              Err(e) => {
                ignore(liveness.cancel("rebuild: " + e))
                continue
              }
              Ok(_) => ()
            }
            subscription_id = match
              create_subscription(connection, channel, session, handle) {
              Err(e) => {
                ignore(liveness.cancel("rebuild subscription: " + e))
                continue
              }
              Ok(value) => value
            }
            match
              create_monitored(
                connection, channel, session, handle, subscription_id,
              ) {
              Err(e) => {
                ignore(liveness.cancel("rebuild monitored item: " + e))
                continue
              }
              Ok(_) => ()
            }
            tracker = match
              @clientcore.NotificationTracker::new(subscription_id, 3_000L) {
              Err(e) => {
                ignore(liveness.cancel(e))
                continue
              }
              Ok(value) => value
            }
            policy = match
              @clientcore.ReconnectPolicy::new(5, 500L, 2_000L, 2.0) {
              Err(e) => {
                ignore(liveness.cancel(e))
                continue
              }
              Ok(value) => value
            }
            planner = @clientcore.ReconnectPlanner::new(policy)
            liveness = @clientcore.SubscriptionLiveness::new(tracker, planner)
            liveness.recovered(@transport.now_ms())
            reconnected = true
            println("Reconnected and subscription rebuilt")
          }
          @clientcore.LivenessOutcome::ReconnectExhausted(reason) =>
            return Err("liveness: reconnect budget exhausted: " + reason)
          @clientcore.LivenessOutcome::ReconnectCancelled(reason) =>
            return Err("liveness: reconnect cancelled: " + reason)
        }
      }
    }
    @transport.sleep_ms(300)
  }

  if !resumed {
    return Err("liveness: no resumed DataChange after reconnect")
  }
  delete_subscription(connection, channel, session, handle, subscription_id)
  close_session(connection, channel, session, handle)
  connection.close()
  Ok(())
}

///|
/// CreateSubscription (TypeId 787 -> 790) against the active Session.
fn create_subscription(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Result[Int64, String] {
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
    Err(e) => return Err("liveness: CreateSubscription transport: " + e)
    Ok(value) => value
  }
  let (sub_response, sub_end) = match
    @services.decode_create_subscription_response(sub_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if sub_end != sub_body.length() {
    return Err("liveness: trailing CreateSubscriptionResponse bytes")
  }
  if sub_response.response_header.service_result != 0L {
    return Err("liveness: CreateSubscription rejected")
  }
  Ok(sub_response.subscription_id)
}

///|
/// CreateMonitoredItems (TypeId 751 -> 754) for the Temperature variable.
fn create_monitored(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
) -> Result[Unit, String] {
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
    Err(e) => return Err("liveness: CreateMonitoredItems transport: " + e)
    Ok(value) => value
  }
  let (items_response, items_end) = match
    @services.decode_create_monitored_items_response(items_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if items_end != items_body.length() {
    return Err("liveness: trailing CreateMonitoredItemsResponse bytes")
  }
  if items_response.results.length() != 1 {
    return Err("liveness: expected one monitored item result")
  }
  if items_response.results[0].status_code != 0L {
    return Err("liveness: monitored item creation rejected")
  }
  Ok(())
}

///|
/// DeleteSubscriptions (TypeId 847 -> 850), best-effort on the live Session.
fn delete_subscription(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
) -> Unit {
  let del_header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(_) => return
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  let del_request = match
    @services.DeleteSubscriptionsRequest::new(del_header, [subscription_id]) {
    Err(_) => return
    Ok(value) => value
  }
  let del_body = match
    exchange(
      connection,
      channel,
      @services.encode_delete_subscriptions_request(del_request),
    ) {
    Err(_) => return
    Ok(value) => value
  }
  match @services.decode_delete_subscriptions_response(del_body, 0) {
    Err(_) => ()
    Ok((del_response, _)) =>
      ignore(
        del_response.results.length() == 1 && del_response.results[0] == 0L,
      )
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
    "moon-opcua-client", endpoint, "moonbit-live-liveness", 60_000.0, 16_777_216L,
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
    return Err("liveness: trailing CreateSessionResponse bytes")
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
    return Err("liveness: trailing ActivateSessionResponse bytes")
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
      println("live liveness failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
