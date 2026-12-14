///|
/// Close the Publish acknowledgement loop against a peer that answers each
/// acknowledgement with its own StatusCode.
///
/// asyncua 1.1.8 applies an acknowledgement but answers the Publish with an
/// empty `results` array, so the ledger could never observe what the server
/// confirmed. The node-opcua oracle does return one result per acknowledgement
/// (`acknowledgeNotification` answers Good for a sequence number it still holds
/// and Bad_SequenceNumberUnknown otherwise), which is what this probe uses:
///
/// 1. Publish once without acknowledgements and take the DataChange sequence
///    number the notification carries;
/// 2. acknowledge that sequence number: the server answers Good and the ledger
///    must advance its confirmed high-water mark;
/// 3. acknowledge a sequence number the server never sent (900): the server
///    answers Bad and the ledger must not advance, keeping the entry pending.
///
/// Step 3 records 900 in the client ledger on purpose - the notification was
/// "lost" on the way to the client, which is exactly the case a ledger has to
/// handle. Only the client-side bookkeeping is synthetic; the server answer to
/// that acknowledgement is a real response over the real link.
fn run() -> Result[Unit, String] {
  let args = @env.args()
  let host = if args.length() > 1 && !args[1].is_blank() {
    args[1]
  } else {
    "127.0.0.1"
  }
  let port : Int32 = if args.length() > 2 {
    @string.from_str(args[2]) catch {
      _ => 4841
    }
  } else {
    4841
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
    Err(e) => return Err("publish-results: TCP connect failed: " + e)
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
    "moon-opcua-client", endpoint, "moonbit-publish-results", 60_000.0, 16_777_216L,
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
    return Err("publish-results: trailing CreateSessionResponse bytes")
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
    return Err("publish-results: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session activated")

  // 1. CreateSubscription (TypeId 787 -> 790).
  let handle : Array[Int64] = [4L]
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
    Err(e) => return Err("publish-results: CreateSubscription transport: " + e)
    Ok(v) => v
  }
  let (sub_response, sub_end) = match
    @services.decode_create_subscription_response(sub_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if sub_end != sub_body.length() {
    return Err("publish-results: trailing CreateSubscriptionResponse bytes")
  }
  if sub_response.response_header.service_result != 0L {
    return Err("publish-results: CreateSubscription rejected")
  }
  let subscription_id = sub_response.subscription_id
  println("Subscription created: id=" + subscription_id.to_string())
  let ledger = match
    @clientcore.AcknowledgementLedger::new(subscription_id, 16) {
    Err(e) => return Err(e)
    Ok(v) => v
  }

  // 2. CreateMonitoredItems (TypeId 751 -> 754) on the oracle's fixed NodeId.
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
  let node = @uabinary.string_node_id(namespace_index, "Demo.AckProbe").unwrap()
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
    Ok(v) => v
  }
  let items_body = match
    exchange(
      connection,
      channel,
      @services.encode_create_monitored_items_request(items_request),
    ) {
    Err(e) =>
      return Err("publish-results: CreateMonitoredItems transport: " + e)
    Ok(v) => v
  }
  let (items_response, items_end) = match
    @services.decode_create_monitored_items_response(items_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if items_end != items_body.length() {
    return Err("publish-results: trailing CreateMonitoredItemsResponse bytes")
  }
  if items_response.results.length() != 1 {
    return Err("publish-results: expected one monitored item result")
  }
  if items_response.results[0].status_code != 0L {
    return Err(
      "publish-results: monitored item rejected (" +
      hex_fixed(items_response.results[0].status_code) +
      ")",
    )
  }
  println(
    "Monitored item created: id=" +
    items_response.results[0].monitored_item_id.to_string(),
  )

  // 3. First Publish: no acknowledgements, wait for the initial DataChange.
  let first = match publish(connection, channel, session, handle, ledger) {
    Err(e) => return Err("publish-results: first Publish: " + e)
    Ok(v) => v
  }
  let sequence = first.notification.sequence_number
  if sequence == 0L {
    return Err("publish-results: first Publish carried no DataChange")
  }
  println(
    "Publish 1: sequence=" +
    sequence.to_string() +
    " results=" +
    first.results.length().to_string() +
    " (no acknowledgements carried)",
  )
  match ledger.record_received(sequence) {
    Err(e) => return Err(e)
    Ok(@clientcore.AcknowledgementOutcome::Recorded) => ()
    Ok(_) => return Err("publish-results: the first sequence was not recorded")
  }

  // 4. Acknowledge a sequence the server still holds: expect Good.
  let good = match publish(connection, channel, session, handle, ledger) {
    Err(e) => return Err("publish-results: acknowledgement Publish: " + e)
    Ok(v) => v
  }
  if good.results.length() != 1 {
    return Err(
      "publish-results: expected one per-acknowledgement result, got " +
      good.results.length().to_string(),
    )
  }
  let good_status = good.results[0]
  if good_status != 0L {
    return Err(
      "publish-results: server did not confirm a held sequence (" +
      hex_fixed(good_status) +
      ")",
    )
  }
  let confirmed = match ledger.acknowledged_through() {
    None =>
      return Err("publish-results: Good did not advance the high-water mark")
    Some(value) => value
  }
  if confirmed != sequence || ledger.pending_count() != 0 {
    return Err(
      "publish-results: after Good, acknowledged_through=" +
      confirmed.to_string() +
      " pending=" +
      ledger.pending_count().to_string(),
    )
  }
  println(
    "Good acknowledgement: sequence=" +
    sequence.to_string() +
    " result=" +
    hex_fixed(good_status) +
    " -> acknowledged_through=" +
    confirmed.to_string() +
    " pending=" +
    ledger.pending_count().to_string() +
    " PASS",
  )

  // 5. Acknowledge a sequence the server never sent: expect Bad, no advance.
  let lost_sequence = 900L
  match ledger.record_received(lost_sequence) {
    Err(e) => return Err(e)
    Ok(@clientcore.AcknowledgementOutcome::Recorded) => ()
    Ok(_) => return Err("publish-results: the lost sequence was not recorded")
  }
  println(
    "Client-side bookkeeping: sequence=" +
    lost_sequence.to_string() +
    " recorded as received but never seen (its notification was lost)",
  )
  let bad = match publish(connection, channel, session, handle, ledger) {
    Err(e) => return Err("publish-results: unknown-sequence Publish: " + e)
    Ok(v) => v
  }
  if bad.results.length() != 1 {
    return Err(
      "publish-results: expected one result for the unknown acknowledgement, got " +
      bad.results.length().to_string(),
    )
  }
  let bad_status = bad.results[0]
  if bad_status == 0L {
    return Err("publish-results: the server confirmed a sequence it never sent")
  }
  let after_bad = match ledger.acknowledged_through() {
    None => return Err("publish-results: the high-water mark was lost")
    Some(value) => value
  }
  if after_bad != sequence {
    return Err(
      "publish-results: Bad advanced the high-water mark to " +
      after_bad.to_string(),
    )
  }
  if ledger.pending_count() != 1 {
    return Err(
      "publish-results: Bad dropped the pending entry, pending=" +
      ledger.pending_count().to_string(),
    )
  }
  println(
    "Bad acknowledgement: sequence=" +
    lost_sequence.to_string() +
    " result=" +
    hex_fixed(bad_status) +
    " -> acknowledged_through=" +
    after_bad.to_string() +
    " pending=" +
    ledger.pending_count().to_string() +
    " PASS",
  )

  // 6. DeleteSubscriptions (847 -> 850), then close the session.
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
    Err(e) => return Err("publish-results: DeleteSubscriptions transport: " + e)
    Ok(v) => v
  }
  let (deleted, delete_end) = match
    @services.decode_delete_subscriptions_response(delete_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if delete_end != delete_body.length() {
    return Err("publish-results: trailing DeleteSubscriptionsResponse bytes")
  }
  if deleted.results.length() != 1 || deleted.results[0] != 0L {
    return Err("publish-results: DeleteSubscriptions was not Good")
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
    return Err("publish-results: trailing CloseSessionResponse bytes")
  }
  match session.accept_close(closed) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session closed")
  println("publish acknowledgement interval probe: PASS")
  Ok(())
}

///|
/// One Publish round: build the request from the ledger's pending
/// acknowledgements, send it, decode the response, and apply the
/// per-acknowledgement results the server returned.
fn publish(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  ledger : @clientcore.AcknowledgementLedger,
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
    acknowledgements: ledger.take_acknowledgements(),
  }
  let sent = request.acknowledgements.length()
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
    return Err("publish-results: trailing PublishResponse bytes")
  }
  match response.matches_subscription(ledger.subscription_id()) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  if sent > 0 {
    match ledger.apply_results(response.results) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  Ok(response)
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
      println("publish results probe failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
