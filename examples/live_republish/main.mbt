///|
/// Republish probe: re-fetch one already-sent NotificationMessage by its
/// sequence number and compare it field by field with the Publish that
/// delivered it (OPC 10000-4 §5.14.6).
///
/// The probe runs against the controlled asyncua 1.1.8 server:
///
/// 1. subscribe to a writable variable and write a value, so the subscription
///    really produces one DataChange;
/// 2. Publish once without acknowledgements - that notification stays in the
///    server's unacknowledged retransmission queue;
/// 3. Republish that sequence number: the answer must carry the same sequence
///    number, the same PublishTime and the same item count;
/// 4. Republish the same sequence number a second time and one sequence number
///    that was never sent: the controlled server fixture
///    `OPCUA_REPUBLISH_ERRORS=1` answers both with Bad_MessageNotAvailable
///    (0x807B0000); step 8 repeats it with an unknown subscription id, which
///    must return Bad_SubscriptionIdInvalid (0x80280000), proving the two
///    Republish error codes are distinct and not conflated.
///
/// Stock asyncua 1.1.8 `republish` pops the stored result and has a TODO for
/// both error cases (empty NotificationMessage with ServiceResult Good), so the
/// controlled server fixture sets the Part 4 ServiceResult on the real TypeId
/// 835 response while keeping asyncua's real subscription/PublishResult state.
/// The client keeps whatever ServiceResult the server returns on the
/// ResponseHeader, so the probe prints and asserts the exact codes.
fn run() -> Result[Unit, String] {
  let args = @env.args()
  let host = if args.length() > 1 && !args[1].is_blank() {
    args[1]
  } else {
    "127.0.0.1"
  }
  let port : Int32 = if args.length() > 2 {
    @string.from_str(args[2]) catch {
      _ => 4840
    }
  } else {
    4840
  }
  let namespace_index : Int32 = if args.length() > 3 {
    @string.from_str(args[3]) catch {
      _ => 1
    }
  } else {
    1
  }
  let endpoint = "opc.tcp://" + host + ":" + port.to_string()
  println("Target: " + endpoint + " namespace=" + namespace_index.to_string())
  let connection = match @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("republish: TCP connect failed: " + e)
    Ok(value) => value
  }
  let result = run_connected(connection, endpoint, namespace_index)
  connection.close()
  result
}

///|
fn run_connected(
  connection : @transport.TcpConnection,
  endpoint : String,
  namespace_index : Int32,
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
  let open_header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    1L,
    10_000L,
  ).unwrap()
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
  session.begin_create_with_handle(2L).unwrap()
  let create_header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    2L,
    10_000L,
  ).unwrap()
  let create = @services.CreateSessionRequest::anonymous_none(
    create_header, "urn:moonbit:moon-opcua-client", "https://github.com/Duckweed-yhb/moon-opcua-client",
    "moon-opcua-client", endpoint, "moonbit-republish", 60_000.0, 16_777_216L,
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
    return Err("republish: trailing CreateSessionResponse bytes")
  }
  match session.accept_create_response(created) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session created")

  let activate = match
    session.begin_activation(
      3L,
      10_000L,
      session.anonymous_policy_or("anonymous"),
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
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
    return Err("republish: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session activated")

  let handle : Array[Int64] = [4L]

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
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let sub_request = match
    @services.CreateSubscriptionRequest::new(
      sub_header, 500.0, 10, 3, 0, true, 0,
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let sub_body = match
    exchange(
      connection,
      channel,
      @services.encode_create_subscription_request(sub_request),
    ) {
    Err(e) => return Err("republish: CreateSubscription transport: " + e)
    Ok(v) => v
  }
  let (sub_response, sub_end) = match
    @services.decode_create_subscription_response(sub_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if sub_end != sub_body.length() {
    return Err("republish: trailing CreateSubscriptionResponse bytes")
  }
  if sub_response.response_header.service_result != 0L {
    return Err("republish: CreateSubscription rejected")
  }
  let subscription_id = sub_response.subscription_id
  println("Subscription created: id=" + subscription_id.to_string())

  // 2. CreateMonitoredItems (TypeId 751 -> 754) on a writable variable.
  let item_header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let node = @uabinary.string_node_id(namespace_index, "Demo.Temperature").unwrap()
  let monitored : @services.MonitoredItem = {
    client_handle: 1L,
    node_id: node,
    sampling_interval: 100.0,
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
    Ok(v) => v
  }
  let items_body = match
    exchange(
      connection,
      channel,
      @services.encode_create_monitored_items_request(items_request),
    ) {
    Err(e) => return Err("republish: CreateMonitoredItems transport: " + e)
    Ok(v) => v
  }
  let (items_response, items_end) = match
    @services.decode_create_monitored_items_response(items_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if items_end != items_body.length() {
    return Err("republish: trailing CreateMonitoredItemsResponse bytes")
  }
  if items_response.results.length() != 1 {
    return Err("republish: expected one monitored item result")
  }
  if items_response.results[0].status_code != 0L {
    return Err(
      "republish: monitored item rejected (" +
      hex_fixed(items_response.results[0].status_code) +
      ")",
    )
  }
  println(
    "Monitored item created: id=" +
    items_response.results[0].monitored_item_id.to_string(),
  )

  // 3. Write a fresh value so the subscription really produces a DataChange.
  let write_header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let write_request = @services.WriteRequest::new(write_header, [
    @services.write_value(
      node,
      @uabinary.data_value(Some(@uabinary.double_variant(77.5)), None),
    ),
  ]).unwrap()
  let write_body = match
    exchange(connection, channel, @services.encode_write_request(write_request)) {
    Err(e) => return Err("republish: write transport: " + e)
    Ok(v) => v
  }
  let (write_response, _) = match
    @services.decode_write_response(write_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if write_response.results.length() != 1 || write_response.results[0] != 0L {
    return Err("republish: probe write was rejected")
  }
  println("Probe write: Demo.Temperature=77.5")

  // 4. Publish once: this notification stays unacknowledged on the server.
  let first = match publish(connection, channel, session, handle) {
    Err(e) => return Err("republish: first Publish: " + e)
    Ok(v) => v
  }
  let sequence = first.notification.sequence_number
  if sequence == 0L {
    return Err("republish: first Publish carried no DataChange")
  }
  let expected_items = first.notification.items.length()
  println(
    "Publish 1: sequence=" +
    sequence.to_string() +
    " publish_time=" +
    first.publish_time.to_string() +
    " items=" +
    expected_items.to_string(),
  )

  // 5. Republish that sequence: same sequence number, same PublishTime, same
  //    item count.
  let (first_status, message) = match
    republish(connection, channel, session, handle, subscription_id, sequence) {
    Err(e) => return Err("republish: first Republish: " + e)
    Ok(v) => v
  }
  if first_status != 0L {
    return Err(
      "republish: Republish of a held sequence was rejected (" +
      hex_fixed(first_status) +
      ")",
    )
  }
  if message.sequence_number != sequence {
    return Err(
      "republish: Republish answered sequence=" +
      message.sequence_number.to_string() +
      " expected=" +
      sequence.to_string(),
    )
  }
  if message.publish_time != first.publish_time {
    return Err("republish: Republish changed the PublishTime")
  }
  if message.notification.items.length() != expected_items {
    return Err(
      "republish: Republish carried " +
      message.notification.items.length().to_string() +
      " items, the Publish carried " +
      expected_items.to_string(),
    )
  }
  println(
    "Republish match: sequence=" +
    message.sequence_number.to_string() +
    " publish_time=" +
    message.publish_time.to_string() +
    " items=" +
    message.notification.items.length().to_string() +
    " status=" +
    hex_fixed(first_status) +
    " PASS",
  )

  // 6. Republish the same sequence twice: asyncua 1.1.8 pops the stored
  //    result, so this answer is recorded rather than asserted.
  let (second_status, second_message) = match
    republish(connection, channel, session, handle, subscription_id, sequence) {
    Err(e) => return Err("republish: repeat Republish: " + e)
    Ok(v) => v
  }
  println(
    "REPUBLISH_REPEAT sequence=" +
    sequence.to_string() +
    " status=" +
    hex_fixed(second_status) +
    " answered_sequence=" +
    second_message.sequence_number.to_string() +
    " items=" +
    second_message.notification.items.length().to_string(),
  )
  if second_status != 0x807B_0000L {
    return Err(
      "republish: repeat of a delivered sequence did not return Bad_MessageNotAvailable (0x807b0000): " +
      hex_fixed(second_status),
    )
  }
  if second_message.sequence_number != 0L ||
    second_message.notification.items.length() != 0 {
    return Err("republish: repeat error message was not empty")
  }
  println(
    "Republish errors: repeat of delivered sequence also Bad_MessageNotAvailable (0x807b0000) PASS",
  )

  // 7. Republish a sequence number the server never sent.
  let missing = sequence + 900L
  let (missing_status, missing_message) = match
    republish(connection, channel, session, handle, subscription_id, missing) {
    Err(e) => return Err("republish: missing Republish: " + e)
    Ok(v) => v
  }
  println(
    "REPUBLISH_MISSING sequence=" +
    missing.to_string() +
    " status=" +
    hex_fixed(missing_status) +
    " answered_sequence=" +
    missing_message.sequence_number.to_string() +
    " items=" +
    missing_message.notification.items.length().to_string(),
  )
  if missing_status != 0x807B_0000L {
    return Err(
      "republish: missing sequence did not return Bad_MessageNotAvailable (0x807b0000): " +
      hex_fixed(missing_status),
    )
  }
  if missing_message.sequence_number != 0L ||
    missing_message.notification.items.length() != 0 {
    return Err("republish: missing-sequence error message was not empty")
  }
  println(
    "Republish errors: Bad_MessageNotAvailable (0x807b0000) for missing sequence PASS",
  )

  // 8. Republish on an unknown subscription id: this is a different error
  //    code, Bad_SubscriptionIdInvalid (0x80280000), not Bad_MessageNotAvailable.
  let bad_subscription = subscription_id + 999L
  let (bad_sub_status, bad_sub_message) = match
    republish(connection, channel, session, handle, bad_subscription, sequence) {
    Err(e) => return Err("republish: bad-subscription Republish: " + e)
    Ok(v) => v
  }
  println(
    "REPUBLISH_BAD_SUBSCRIPTION subscription=" +
    bad_subscription.to_string() +
    " sequence=" +
    sequence.to_string() +
    " status=" +
    hex_fixed(bad_sub_status) +
    " answered_sequence=" +
    bad_sub_message.sequence_number.to_string() +
    " items=" +
    bad_sub_message.notification.items.length().to_string(),
  )
  if bad_sub_status != 0x8028_0000L {
    return Err(
      "republish: unknown subscription did not return Bad_SubscriptionIdInvalid (0x80280000): " +
      hex_fixed(bad_sub_status),
    )
  }
  if bad_sub_status == missing_status {
    return Err("republish: Republish error status codes were conflated")
  }
  if bad_sub_message.sequence_number != 0L ||
    bad_sub_message.notification.items.length() != 0 {
    return Err("republish: bad-subscription error message was not empty")
  }
  println(
    "Republish errors: Bad_SubscriptionIdInvalid (0x80280000) distinct from Bad_MessageNotAvailable (0x807b0000) PASS",
  )

  // 9. DeleteSubscriptions (847 -> 850), then close the session.
  let delete_header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let delete_request = match
    @services.DeleteSubscriptionsRequest::new(delete_header, [subscription_id]) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let delete_body = match
    exchange(
      connection,
      channel,
      @services.encode_delete_subscriptions_request(delete_request),
    ) {
    Err(e) => return Err("republish: DeleteSubscriptions transport: " + e)
    Ok(v) => v
  }
  let (deleted, delete_end) = match
    @services.decode_delete_subscriptions_response(delete_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if delete_end != delete_body.length() {
    return Err("republish: trailing DeleteSubscriptionsResponse bytes")
  }
  if deleted.results.length() != 1 || deleted.results[0] != 0L {
    return Err("republish: DeleteSubscriptions was not Good")
  }
  println("Subscription deleted")

  let close = match
    session.begin_close(
      handle[0],
      10_000L,
      true,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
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
    return Err("republish: trailing CloseSessionResponse bytes")
  }
  match session.accept_close(closed) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session closed")
  println("republish probe: PASS")
  Ok(())
}

///|
/// One Publish round without acknowledgements: the notification stays in the
/// server's retransmission queue, which is what Republish later fetches.
fn publish(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Result[@services.PublishResponse, String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  match connection.set_receive_timeout(header.timeout_hint.to_int()) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let request : @services.PublishRequest = {
    request_header: header,
    acknowledgements: [],
  }
  let body = match
    exchange(connection, channel, @services.encode_publish_request(request)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (response, end) = match @services.decode_publish_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if end != body.length() {
    return Err("republish: trailing PublishResponse bytes")
  }
  Ok(response)
}

///|
/// One Republish round: build the request (TypeId 832), decode the response
/// (TypeId 835) and hand back the ServiceResult plus the NotificationMessage.
fn republish(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
  sequence : Int64,
) -> Result[(Int64, @services.NotificationMessage), String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let request = match
    @services.RepublishRequest::new(header, subscription_id, sequence) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let body = match
    exchange(connection, channel, @services.encode_republish_request(request)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (response, end) = match @services.decode_republish_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if end != body.length() {
    return Err("republish: trailing RepublishResponse bytes")
  }
  Ok((response.response_header.service_result, response.notification_message))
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
fn hex_fixed(value : Int64) -> String {
  let digits = "0123456789abcdef"
  let text = StringBuilder()
  for shift in [28, 24, 20, 16, 12, 8, 4, 0] {
    let nibble = ((value >> shift) & 0xFL).to_int()
    text.write_char(digits.get_char(nibble).unwrap())
  }
  text.to_string()
}

///|
fn main {
  match run() {
    Err(reason) => {
      println("republish probe failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
