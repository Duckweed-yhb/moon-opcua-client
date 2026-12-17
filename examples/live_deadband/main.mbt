///|
/// DataChangeFilter absolute deadband acceptance example.
///
/// Against the controlled asyncua 1.1.8 server, this example creates a
/// subscription and one monitored item on `ns=2;s=Demo.Temperature` carrying a
/// DataChangeFilter: Trigger=StatusValue, DeadbandType=Absolute, DeadbandValue=2.0.
/// It then writes values inside and outside the 2.0 deadband and verifies that
/// writes within the deadband produce no DataChange notification while a write
/// more than 2.0 away from the previous sample recovers delivery. The server's
/// OPCUA_DEADBAND_TRACE=1 fixture logs the evaluated old/new pair and decision.
/// This is a controlled asyncua fixture, not a UA-TCP stub.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let host = "127.0.0.1"
  let port = 4840
  let connection = match @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("deadband: TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]
  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("deadband: establish failed: " + e)
    Ok(_) => ()
  }
  let subscription_id = match
    create_subscription(connection, channel, session, handle) {
    Err(e) => return Err("deadband: CreateSubscription failed: " + e)
    Ok(value) => value
  }
  let monitored_item_id = match
    create_monitored_with_deadband(
      connection, channel, session, handle, subscription_id,
    ) {
    Err(e) => return Err("deadband: CreateMonitoredItems failed: " + e)
    Ok(value) => value
  }
  println(
    "DataChangeFilter item created: id=" +
    monitored_item_id.to_string() +
    " deadband=2.0 absolute PASS",
  )

  // Initial value notification establishes the baseline 23.5.
  match
    wait_for_value(
      connection, channel, session, handle, subscription_id, 23.5, 10,
    ) {
    Err(e) => return Err("deadband: initial baseline: " + e)
    Ok(_) => println("Initial DataChange: value=23.5 PASS")
  }

  // 25.0 - 23.5 = 1.5 <= 2.0: suppressed.
  match write_temperature(connection, channel, session, handle, 25.0) {
    Err(e) => return Err("deadband: write 25.0: " + e)
    Ok(_) => ()
  }
  match
    expect_suppressed(connection, channel, session, handle, subscription_id) {
    Err(e) => return Err("deadband: after 25.0: " + e)
    Ok(_) => println("Deadband suppression: value 25.0 suppressed PASS")
  }

  // 25.8 - 25.0 = 0.8 <= 2.0: still suppressed.
  match write_temperature(connection, channel, session, handle, 25.8) {
    Err(e) => return Err("deadband: write 25.8: " + e)
    Ok(_) => ()
  }
  match
    expect_suppressed(connection, channel, session, handle, subscription_id) {
    Err(e) => return Err("deadband: after 25.8: " + e)
    Ok(_) => println("Deadband suppression: value 25.8 suppressed PASS")
  }

  // 28.0 - 25.8 = 2.2 > 2.0: delivery recovers.
  match write_temperature(connection, channel, session, handle, 28.0) {
    Err(e) => return Err("deadband: write 28.0: " + e)
    Ok(_) => ()
  }
  match
    wait_for_value(
      connection, channel, session, handle, subscription_id, 28.0, 10,
    ) {
    Err(e) => return Err("deadband: after 28.0: " + e)
    Ok(_) => println("Deadband recovery: value 28.0 PASS")
  }

  // 26.5 - 28.0 = -1.5, |delta| <= 2.0: suppressed again.
  match write_temperature(connection, channel, session, handle, 26.5) {
    Err(e) => return Err("deadband: write 26.5: " + e)
    Ok(_) => ()
  }
  match
    expect_suppressed(connection, channel, session, handle, subscription_id) {
    Err(e) => return Err("deadband: after 26.5: " + e)
    Ok(_) => println("Deadband suppression: value 26.5 suppressed PASS")
  }

  // |24.0 - 26.5| = 2.5 > 2.0: delivery recovers again.
  match write_temperature(connection, channel, session, handle, 24.0) {
    Err(e) => return Err("deadband: write 24.0: " + e)
    Ok(_) => ()
  }
  match
    wait_for_value(
      connection, channel, session, handle, subscription_id, 24.0, 10,
    ) {
    Err(e) => return Err("deadband: after 24.0: " + e)
    Ok(_) => println("Deadband recovery: value 24.0 PASS")
  }

  // ---------- DataChangeFilter PercentDeadband (OPC 10000-8 §7.2) ----------
  // ns=2;s=Analog.PercentTemperature carries EURange 0.0..100.0. Part 4
  // §7.22.2 delegates DeadbandType=Percent to OPC 10000-8 §7.2, where the
  // threshold is (deadbandValue / 100.0) * (EURange.high - EURange.low):
  // (10.0 / 100.0) * (100.0 - 0.0) = 10.0. A DataChange is reported only when
  // |last cached value - current value| > threshold (strictly greater).
  let percent_item_id = match
    create_monitored_percent(
      connection, channel, session, handle, subscription_id,
    ) {
    Err(e) => return Err("deadband: percent CreateMonitoredItems failed: " + e)
    Ok(value) => value
  }
  ignore(percent_item_id)
  println(
    "[deadband] percent item created: deadband=10.0 percent eurange=0.0..100.0 threshold=10.0 PASS",
  )

  // Initial value notification establishes the baseline 50.0.
  match
    wait_for_value(
      connection, channel, session, handle, subscription_id, 50.0, 10,
    ) {
    Err(e) => return Err("deadband: percent initial baseline: " + e)
    Ok(_) => println("[deadband] percent initial DataChange: value=50.0 PASS")
  }

  // |55.0 - 50.0| = 5.0 <= 10.0: suppressed.
  match
    percent_suppressed(
      connection, channel, session, handle, subscription_id, 55.0, "[deadband] percent suppression: value=55.0 delta=5.0 threshold=10.0 PASS",
    ) {
    Err(e) => return Err("deadband: percent 55.0: " + e)
    Ok(_) => ()
  }

  // |59.0 - 50.0| = 9.0 <= 10.0: suppressed (last cached value stays 50.0).
  match
    percent_suppressed(
      connection, channel, session, handle, subscription_id, 59.0, "[deadband] percent suppression: value=59.0 delta=9.0 threshold=10.0 PASS",
    ) {
    Err(e) => return Err("deadband: percent 59.0: " + e)
    Ok(_) => ()
  }

  // |60.0 - 50.0| = 10.0 == threshold: strict `>` in OPC 10000-8 §7.2, so suppressed.
  match
    percent_suppressed(
      connection, channel, session, handle, subscription_id, 60.0, "[deadband] percent boundary delta==threshold: value=60.0 delta=10.0 threshold=10.0 suppressed PASS",
    ) {
    Err(e) => return Err("deadband: percent 60.0: " + e)
    Ok(_) => ()
  }

  // |61.0 - 50.0| = 11.0 > 10.0: delivered.
  match
    percent_delivered(
      connection, channel, session, handle, subscription_id, 61.0, "[deadband] percent recovery: value=61.0 delta=11.0 threshold=10.0 PASS",
    ) {
    Err(e) => return Err("deadband: percent 61.0: " + e)
    Ok(_) => ()
  }

  // |66.0 - 61.0| = 5.0 <= 10.0: suppressed.
  match
    percent_suppressed(
      connection, channel, session, handle, subscription_id, 66.0, "[deadband] percent suppression: value=66.0 delta=5.0 threshold=10.0 PASS",
    ) {
    Err(e) => return Err("deadband: percent 66.0: " + e)
    Ok(_) => ()
  }

  // |52.0 - 61.0| = 9.0 <= 10.0: suppressed. The cached value is the last value
  // pushed to the queue (61.0), not the last sampled value (66.0).
  match
    percent_suppressed(
      connection, channel, session, handle, subscription_id, 52.0, "[deadband] percent cached-baseline suppression: value=52.0 delta=9.0 threshold=10.0 PASS",
    ) {
    Err(e) => return Err("deadband: percent 52.0: " + e)
    Ok(_) => ()
  }

  // |51.0 - 61.0| = 10.0 == threshold: strict `>` again suppresses.
  match
    percent_suppressed(
      connection, channel, session, handle, subscription_id, 51.0, "[deadband] percent boundary delta==threshold: value=51.0 delta=10.0 threshold=10.0 suppressed PASS",
    ) {
    Err(e) => return Err("deadband: percent 51.0: " + e)
    Ok(_) => ()
  }

  // |48.0 - 61.0| = 13.0 > 10.0: delivered downwards.
  match
    percent_delivered(
      connection, channel, session, handle, subscription_id, 48.0, "[deadband] percent recovery: value=48.0 delta=13.0 threshold=10.0 PASS",
    ) {
    Err(e) => return Err("deadband: percent 48.0: " + e)
    Ok(_) => ()
  }

  // |95.0 - 48.0| = 47.0 > 10.0: delivered upwards again.
  match
    percent_delivered(
      connection, channel, session, handle, subscription_id, 95.0, "[deadband] percent recovery: value=95.0 delta=47.0 threshold=10.0 PASS",
    ) {
    Err(e) => return Err("deadband: percent 95.0: " + e)
    Ok(_) => ()
  }
  println("[deadband] percent deadband PASS")

  delete_subscription(connection, channel, session, handle, subscription_id)
  close_session(connection, channel, session, handle)
  connection.close()
  println("Deadband liveness PASS")
  Ok(())
}

///|
/// Run HEL/ACK -> OPN -> CreateSession -> ActivateSession.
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
    "moon-opcua-client", endpoint, "moonbit-live-deadband", 60_000.0, 16_777_216L,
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
    return Err("deadband: trailing CreateSessionResponse bytes")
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
    return Err("deadband: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(())
}

///|
/// CreateSubscription with a short publishing interval and keepalive count 1 so
/// an empty KeepAlive PublishResponse arrives promptly while inside deadband.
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
      sub_header, 200.0, 100, 1, 0, true, 0,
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
    Err(e) => return Err("deadband: CreateSubscription transport: " + e)
    Ok(value) => value
  }
  let (sub_response, sub_end) = match
    @services.decode_create_subscription_response(sub_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if sub_end != sub_body.length() {
    return Err("deadband: trailing CreateSubscriptionResponse bytes")
  }
  if sub_response.response_header.service_result != 0L {
    return Err("deadband: CreateSubscription rejected")
  }
  println(
    "Subscription created: id=" +
    sub_response.subscription_id.to_string() +
    " publishing_interval=" +
    sub_response.revised_publishing_interval.to_string() +
    " keepalive=" +
    sub_response.revised_max_keep_alive_count.to_string(),
  )
  Ok(sub_response.subscription_id)
}

///|
/// CreateMonitoredItems carrying a DataChangeFilter absolute deadband of 2.0.
fn create_monitored_with_deadband(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
) -> Result[Int64, String] {
  let filter = match
    @services.DataChangeFilter::new(
      @services.DataChangeTrigger::StatusValue,
      @services.DeadbandType::Absolute,
      2.0,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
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
  let monitored : @services.MonitoredItem = {
    client_handle: 1L,
    node_id: @uabinary.string_node_id(2, "Demo.Temperature").unwrap(),
    sampling_interval: 100.0,
    queue_size: 10,
    discard_oldest: true,
    attribute_id: 13L,
    event_filter: None,
  }
  let request = match
    @services.CreateMonitoredItemsRequest::new(
      item_header,
      subscription_id,
      @services.TimestampsToReturn::Neither,
      [monitored],
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let body = match
    @services.encode_create_monitored_items_request_with_data_change_filters(
      request,
      [Some(filter)],
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let response_body = match exchange(connection, channel, body) {
    Err(e) => return Err("deadband: CreateMonitoredItems transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match
    @services.decode_create_monitored_items_response(response_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != response_body.length() ||
    response.results.length() != 1 ||
    response.results[0].status_code != 0L {
    return Err("deadband: monitored item creation rejected")
  }
  Ok(response.results[0].monitored_item_id)
}

///|
/// Write one Double to the Value attribute of a Double variable node.
fn write_double_node(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  node : @uabinary.NodeId,
  value : Double,
) -> Result[Unit, String] {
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
  let data_value = @uabinary.data_value(
    Some(@uabinary.double_variant(value)),
    None,
  )
  let request = match
    @services.WriteRequest::new(header, [
      @services.write_value(node, data_value),
    ]) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let body = match
    exchange(connection, channel, @services.encode_write_request(request)) {
    Err(e) => return Err("deadband: Write transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_write_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() ||
    response.results.length() != 1 ||
    response.results[0] != 0L {
    return Err("deadband: Write rejected")
  }
  @transport.sleep_ms(100)
  Ok(())
}

///|
/// The PercentDeadband fixture variable (Double 50.0, EURange 0.0..100.0).
fn percent_node() -> @uabinary.NodeId {
  @uabinary.string_node_id(2, "Analog.PercentTemperature").unwrap()
}

///|
/// Write one Double to the Temperature Value attribute.
fn write_temperature(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  value : Double,
) -> Result[Unit, String] {
  write_double_node(
    connection,
    channel,
    session,
    handle,
    @uabinary.string_node_id(2, "Demo.Temperature").unwrap(),
    value,
  )
}

///|
/// Write a PercentDeadband fixture value and assert it is suppressed.
fn percent_suppressed(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
  value : Double,
  line : String,
) -> Result[Unit, String] {
  match
    write_double_node(
      connection,
      channel,
      session,
      handle,
      percent_node(),
      value,
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match
    expect_suppressed(connection, channel, session, handle, subscription_id) {
    Err(e) => return Err(e)
    Ok(_) => println(line)
  }
  Ok(())
}

///|
/// Write a PercentDeadband fixture value and assert it is delivered.
fn percent_delivered(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
  value : Double,
  line : String,
) -> Result[Unit, String] {
  match
    write_double_node(
      connection,
      channel,
      session,
      handle,
      percent_node(),
      value,
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match
    wait_for_value(
      connection, channel, session, handle, subscription_id, value, 10,
    ) {
    Err(e) => return Err(e)
    Ok(_) => println(line)
  }
  Ok(())
}

///|
/// Send one Publish request and return the Double values it carried.
fn publish_once(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
) -> Result[Array[Double], String] {
  let header = match
    session.active_request_header(
      handle[0],
      3_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  match connection.set_receive_timeout(3_000) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let request : @services.PublishRequest = {
    request_header: header,
    acknowledgements: [],
  }
  let body = match
    exchange(connection, channel, @services.encode_publish_request(request)) {
    Err(e) => return Err("deadband: Publish transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_publish_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() {
    return Err("deadband: trailing PublishResponse bytes")
  }
  match response.matches_subscription(subscription_id) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let values : Array[Double] = []
  for item in response.notification.items {
    match item.value.value {
      Some(@uabinary.Variant::Double(value)) => values.push(value)
      _ => return Err("deadband: expected a Double notification value")
    }
  }
  Ok(values)
}

///|
/// Wait until one PublishResponse carries the expected value.
fn wait_for_value(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
  expected : Double,
  rounds : Int32,
) -> Result[Unit, String] {
  let mut i = 0
  while i < rounds {
    i = i + 1
    let values = match
      publish_once(connection, channel, session, handle, subscription_id) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    for value in values {
      if value != expected {
        return Err(
          "deadband: received " +
          value.to_string() +
          " while waiting for " +
          expected.to_string(),
        )
      }
    }
    if values.length() > 0 {
      return Ok(())
    }
    @transport.sleep_ms(50)
  }
  Err("deadband: no DataChange for value " + expected.to_string())
}

///|
/// Assert that no DataChange notification arrives across three Publish rounds
/// (each a KeepAlive cycle because the publishing interval is 200 ms and the
/// keepalive count is 1).
fn expect_suppressed(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
) -> Result[Unit, String] {
  let mut i = 0
  while i < 3 {
    i = i + 1
    let values = match
      publish_once(connection, channel, session, handle, subscription_id) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if values.length() > 0 {
      return Err(
        "deadband: unexpected DataChange while inside deadband: value=" +
        values[0].to_string(),
      )
    }
    @transport.sleep_ms(50)
  }
  Ok(())
}

///|
/// DeleteSubscriptions (best-effort).
fn delete_subscription(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
) -> Unit {
  let header = match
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
  let request = match
    @services.DeleteSubscriptionsRequest::new(header, [subscription_id]) {
    Err(_) => return
    Ok(value) => value
  }
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_delete_subscriptions_request(request),
    ) {
    Err(_) => return
    Ok(value) => value
  }
  match @services.decode_delete_subscriptions_response(body, 0) {
    Err(_) => ()
    Ok((response, _)) =>
      ignore(response.results.length() == 1 && response.results[0] == 0L)
  }
}

///|
/// CloseSession (best-effort).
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
      println("live deadband failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}

///|
/// CreateMonitoredItems carrying a DataChangeFilter percent deadband of 10.0
/// on ns=2;s=Analog.PercentTemperature (EURange 0.0..100.0).
fn create_monitored_percent(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
) -> Result[Int64, String] {
  let filter = match
    @services.DataChangeFilter::new(
      @services.DataChangeTrigger::StatusValue,
      @services.DeadbandType::Percent,
      10.0,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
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
  let monitored : @services.MonitoredItem = {
    client_handle: 2L,
    node_id: percent_node(),
    sampling_interval: 100.0,
    queue_size: 10,
    discard_oldest: true,
    attribute_id: 13L,
    event_filter: None,
  }
  let request = match
    @services.CreateMonitoredItemsRequest::new(
      item_header,
      subscription_id,
      @services.TimestampsToReturn::Neither,
      [monitored],
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let body = match
    @services.encode_create_monitored_items_request_with_data_change_filters(
      request,
      [Some(filter)],
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let response_body = match exchange(connection, channel, body) {
    Err(e) =>
      return Err("deadband: percent CreateMonitoredItems transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match
    @services.decode_create_monitored_items_response(response_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != response_body.length() ||
    response.results.length() != 1 ||
    response.results[0].status_code != 0L {
    return Err("deadband: percent monitored item creation rejected")
  }
  Ok(response.results[0].monitored_item_id)
}
