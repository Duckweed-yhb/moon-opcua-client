///|
/// Pure-silent Publish acceptance example.
///
/// The controlled asyncua server runs with `OPCUA_SILENT_PUBLISH=1`: it answers
/// HEL/OPN/CreateSession/ActivateSession/CreateSubscription/CreateMonitoredItems
/// normally, then consumes every Publish request without replying while the TCP
/// connection stays open. Over that live socket the client drives its real
/// Publish deadline and KeepAlive supervisor through:
///   * a socket receive timeout on an unanswered Publish,
///   * the idle-window expiry and exponential backoff retries,
///   * the retry-budget exhaustion terminal state,
///   * the application cancellation terminal state.
/// The server is a real asyncua 1.1.8 stack with a fault-injection switch, not
/// a UA-TCP stub; the silence is deliberate and not normal asyncua behavior.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let host = "127.0.0.1"
  let port = 4840
  let connection = match @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("silent publish: initial TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]
  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("silent publish: establish failed: " + e)
    Ok(_) => ()
  }
  let subscription_id = match
    create_subscription(connection, channel, session, handle) {
    Err(e) => return Err("silent publish: CreateSubscription failed: " + e)
    Ok(value) => value
  }
  match
    create_monitored(connection, channel, session, handle, subscription_id) {
    Err(e) => return Err("silent publish: monitored item failed: " + e)
    Ok(_) => ()
  }
  let tracker = match
    @clientcore.NotificationTracker::new(subscription_id, 600L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let policy = match @clientcore.ReconnectPolicy::new(2, 100L, 400L, 2.0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let planner = @clientcore.ReconnectPlanner::new(policy)
  let liveness = @clientcore.SubscriptionLiveness::new(tracker, planner)
  let established_at = @transport.now_ms()
  liveness.recovered(established_at)
  println("Subscription created: id=" + subscription_id.to_string())

  let pub_header = match
    session.active_request_header(
      handle[0],
      300L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  let armed_at = @transport.now_ms()
  match tracker.arm_publish(armed_at, pub_header.timeout_hint) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match connection.set_receive_timeout(pub_header.timeout_hint.to_int()) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let pub_request : @services.PublishRequest = {
    request_header: pub_header,
    acknowledgements: [],
  }
  let frame = match
    channel.send_service(@services.encode_publish_request(pub_request)) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(frame) {
    Err(e) => return Err("silent publish: Publish write failed: " + e)
    Ok(_) => ()
  }
  let timed_out = match connection.read_frame() {
    Err(e) => e
    Ok(_) => return Err("silent publish: server unexpectedly answered Publish")
  }
  println("Silent Publish: socket receive timed out: " + timed_out + " PASS")
  // The OS socket timeout can wake a few milliseconds early; wait out the
  // real deadline itself within a bounded margin.
  let mut after_timeout = @transport.now_ms()
  while !tracker.publish_timed_out(after_timeout) &&
        after_timeout - armed_at < 1_000L {
    @transport.sleep_ms(10)
    after_timeout = @transport.now_ms()
  }
  if !tracker.publish_timed_out(after_timeout) {
    return Err(
      "silent publish: Publish deadline did not fire after the timeout",
    )
  }
  println("Silent Publish: publish deadline fired PASS")

  // Poll while the socket stays open and the server stays silent.
  let mut exhausted = false
  let mut polls = 0
  while polls < 20 && !exhausted {
    polls = polls + 1
    match liveness.poll(@transport.now_ms()) {
      @clientcore.LivenessOutcome::Healthy => @transport.sleep_ms(100)
      @clientcore.LivenessOutcome::ReconnectScheduled(backoff) => {
        println(
          "Liveness poll: ReconnectScheduled(" + backoff.to_string() + ") PASS",
        )
        @transport.sleep_ms(backoff.to_int())
      }
      @clientcore.LivenessOutcome::ReconnectExhausted(reason) => {
        if reason != "clientcore: keepalive idle timeout" {
          return Err("silent publish: unexpected exhaustion reason: " + reason)
        }
        println("Liveness poll: ReconnectExhausted(" + reason + ") PASS")
        exhausted = true
      }
      @clientcore.LivenessOutcome::ReconnectCancelled(reason) =>
        return Err("silent publish: unexpected cancellation: " + reason)
    }
  }
  if !exhausted {
    return Err("silent publish: retry budget never exhausted")
  }
  if liveness.can_issue_request() {
    return Err("silent publish: exhausted supervisor still admits requests")
  }
  if liveness.error() != Some("clientcore: keepalive idle timeout") {
    return Err("silent publish: exhausted supervisor lost its reason")
  }
  println("Liveness exhausted terminal: requests admitted=false PASS")

  // Cancellation terminal state on the same still-open connection.
  let cancel_tracker = match
    @clientcore.NotificationTracker::new(subscription_id, 300L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let cancel_policy = match
    @clientcore.ReconnectPolicy::new(3, 100L, 400L, 2.0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let cancel_planner = @clientcore.ReconnectPlanner::new(cancel_policy)
  let cancelled = @clientcore.SubscriptionLiveness::new(
    cancel_tracker, cancel_planner,
  )
  cancelled.recovered(@transport.now_ms())
  cancelled.cancel("application shutting down")
  println("Liveness cancel: application shutting down")
  @transport.sleep_ms(350)
  match cancelled.poll(@transport.now_ms()) {
    @clientcore.LivenessOutcome::ReconnectCancelled(reason) => {
      if reason != "clientcore: keepalive idle timeout" {
        return Err("silent publish: unexpected cancel reason: " + reason)
      }
      println("Liveness cancel poll: ReconnectCancelled(" + reason + ") PASS")
    }
    _ => return Err("silent publish: cancel did not produce a terminal outcome")
  }
  if cancelled.can_issue_request() {
    return Err("silent publish: cancelled supervisor still admits requests")
  }
  println("Liveness cancelled terminal: requests admitted=false PASS")
  connection.close()
  println("Silent publish liveness PASS")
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
    "moon-opcua-client", endpoint, "moonbit-live-silent-publish", 60_000.0, 16_777_216L,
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
    return Err("silent publish: trailing CreateSessionResponse bytes")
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
    return Err("silent publish: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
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
    Err(e) => return Err("silent publish: CreateSubscription transport: " + e)
    Ok(value) => value
  }
  let (sub_response, sub_end) = match
    @services.decode_create_subscription_response(sub_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if sub_end != sub_body.length() {
    return Err("silent publish: trailing CreateSubscriptionResponse bytes")
  }
  if sub_response.response_header.service_result != 0L {
    return Err("silent publish: CreateSubscription rejected")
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
    Err(e) => return Err("silent publish: monitored items transport: " + e)
    Ok(value) => value
  }
  let (items_response, items_end) = match
    @services.decode_create_monitored_items_response(items_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if items_end != items_body.length() {
    return Err("silent publish: trailing CreateMonitoredItemsResponse bytes")
  }
  if items_response.results.length() != 1 ||
    items_response.results[0].status_code != 0L {
    return Err("silent publish: monitored item creation rejected")
  }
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
      println("live silent publish failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
