///|
/// Cross-check acceptance example against a second independent OPC UA stack.
///
/// The default target is the local node-opcua oracle server on
/// ``127.0.0.1:4841``; an alternate host/port can be passed as argv. The
/// example establishes a SecureChannel and Session, browses Objects -> Demo ->
/// Temperature, reads the baseline value, writes a new value, reads it back,
/// and closes the Session. It exercises the same Browse -> Read -> Write ->
/// Read-back -> CloseSession loop as ``live_read``, but against a server
/// implementation that is not asyncua.
fn run(host : String, port : Int32) -> Result[Unit, String] {
  let endpoint = "opc.tcp://" + host + ":" + port.to_string()
  let connection = match @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("crosscheck: TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]

  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("crosscheck: establish failed: " + e)
    Ok(_) => ()
  }
  println("Cross-check connected: " + endpoint)

  // Browse Objects to locate the Demo object.
  let objects_header = match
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
  let objects_browse = @services.BrowseRequest::default_view(
    objects_header,
    0L,
    [@services.forward_browse(@uabinary.numeric_node_id(0, 85L).unwrap())],
  ).unwrap()
  let objects_body = match
    exchange(
      connection,
      channel,
      @services.encode_browse_request(objects_browse),
    ) {
    Err(e) => return Err("crosscheck: Objects Browse transport: " + e)
    Ok(value) => value
  }
  let (objects_response, objects_end) = match
    @services.decode_browse_response(objects_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if objects_end != objects_body.length() ||
    objects_response.response_header.service_result != 0L ||
    objects_response.results.length() != 1 ||
    objects_response.results[0].status_code != 0L {
    return Err("crosscheck: Objects Browse failed")
  }
  let mut demo_node : @uabinary.NodeId? = None
  for reference in objects_response.results[0].references {
    if reference.browse_name.name == "Demo" {
      demo_node = Some(reference.node_id.node_id)
    }
  }
  let demo = match demo_node {
    None => return Err("crosscheck: Demo object was not discovered")
    Some(value) => value
  }

  // Browse Demo to locate the Temperature variable.
  let demo_header = match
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
  let demo_browse = @services.BrowseRequest::default_view(demo_header, 0L, [
    @services.forward_browse(demo),
  ]).unwrap()
  let demo_body = match
    exchange(connection, channel, @services.encode_browse_request(demo_browse)) {
    Err(e) => return Err("crosscheck: Demo Browse transport: " + e)
    Ok(value) => value
  }
  let (demo_response, demo_end) = match
    @services.decode_browse_response(demo_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if demo_end != demo_body.length() ||
    demo_response.response_header.service_result != 0L ||
    demo_response.results.length() != 1 ||
    demo_response.results[0].status_code != 0L {
    return Err("crosscheck: Demo Browse failed")
  }
  let mut temperature_node : @uabinary.NodeId? = None
  let mut pressure_node : @uabinary.NodeId? = None
  let mut humidity_node : @uabinary.NodeId? = None
  for reference in demo_response.results[0].references {
    if reference.browse_name.name == "Temperature" {
      temperature_node = Some(reference.node_id.node_id)
    } else if reference.browse_name.name == "Pressure" {
      pressure_node = Some(reference.node_id.node_id)
    } else if reference.browse_name.name == "Humidity" {
      humidity_node = Some(reference.node_id.node_id)
    }
  }
  let node = match temperature_node {
    None => return Err("crosscheck: Temperature variable was not discovered")
    Some(value) => value
  }
  let pressure = match pressure_node {
    None => return Err("crosscheck: Pressure variable was not discovered")
    Some(value) => value
  }
  let humidity = match humidity_node {
    None => return Err("crosscheck: Humidity variable was not discovered")
    Some(value) => value
  }
  println("Browsed: Objects/Demo/Temperature")
  println("Node: " + format_node_id(node))

  // Read the baseline value.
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
  let read = @services.ReadRequest::new(
    read_header,
    0.0,
    @services.TimestampsToReturn::Neither,
    [@services.read_value(node)],
  ).unwrap()
  let read_body = match
    exchange(connection, channel, @services.encode_read_request(read)) {
    Err(e) => return Err("crosscheck: Read transport: " + e)
    Ok(value) => value
  }
  let (response, read_end) = match
    @services.decode_read_response(read_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if read_end != read_body.length() {
    return Err("crosscheck: trailing ReadResponse bytes")
  }
  if response.response_header.service_result != 0L ||
    response.results.length() != 1 {
    return Err("crosscheck: server did not return one successful result")
  }
  let value = match response.results[0].value {
    Some(@uabinary.Variant::Double(value)) => value
    _ => return Err("crosscheck: expected a Double value")
  }
  let status = response.results[0].status_code.unwrap_or(0L)
  if status != 0L {
    return Err("crosscheck: bad node StatusCode " + status.to_string())
  }
  println("Status: Good")
  println("Value: " + value.to_string())

  // Write a new value back, then read it again to close the Write loop.
  let written : Double = 25.75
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
  let write_payload : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(written)),
    None,
  )
  let write = @services.WriteRequest::new(write_header, [
    @services.write_value(node, write_payload),
  ]).unwrap()
  let write_body = match
    exchange(connection, channel, @services.encode_write_request(write)) {
    Err(e) => return Err("crosscheck: Write transport: " + e)
    Ok(value) => value
  }
  let (write_response, write_end) = match
    @services.decode_write_response(write_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if write_end != write_body.length() {
    return Err("crosscheck: trailing WriteResponse bytes")
  }
  let write_statuses = match write.pair_response(write_response) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if write_response.response_header.service_result != 0L ||
    write_statuses[0] != 0L {
    return Err(
      "crosscheck: Write rejected with StatusCode " +
      write_statuses[0].to_string(),
    )
  }
  println("Wrote: " + written.to_string())

  let reread_header = match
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
  let reread = @services.ReadRequest::new(
    reread_header,
    0.0,
    @services.TimestampsToReturn::Neither,
    [@services.read_value(node)],
  ).unwrap()
  let reread_body = match
    exchange(connection, channel, @services.encode_read_request(reread)) {
    Err(e) => return Err("crosscheck: reread transport: " + e)
    Ok(value) => value
  }
  let (reread_response, reread_end) = match
    @services.decode_read_response(reread_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if reread_end != reread_body.length() {
    return Err("crosscheck: trailing reread ReadResponse bytes")
  }
  if reread_response.response_header.service_result != 0L ||
    reread_response.results.length() != 1 {
    return Err("crosscheck: server did not return one reread result")
  }
  let reread_value = match reread_response.results[0].value {
    Some(@uabinary.Variant::Double(value)) => value
    _ => return Err("crosscheck: reread expected a Double value")
  }
  if reread_value != written {
    return Err(
      "crosscheck: read-back mismatch, expected " +
      written.to_string() +
      " got " +
      reread_value.to_string(),
    )
  }
  println("Read back: " + reread_value.to_string())

  match
    batch_read_three(
      connection, channel, session, handle, node, pressure, humidity,
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match run_subscription_chain(connection, channel, session, handle, node) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }

  close_session(connection, channel, session, handle)
  connection.close()
  println("Session closed")
  println("Cross-check PASS")
  Ok(())
}

///|
/// Format a NodeId in the standard ``ns=N;i=ID`` / ``ns=N;s=ID`` notation.
fn format_node_id(node : @uabinary.NodeId) -> String {
  match node {
    @uabinary.NodeId::Numeric(namespace_index~, identifier~) =>
      "ns=" + namespace_index.to_string() + ";i=" + identifier.to_string()
    @uabinary.NodeId::String(namespace_index~, identifier~) =>
      "ns=" + namespace_index.to_string() + ";s=" + identifier
    @uabinary.NodeId::Guid(namespace_index~, identifier~) => {
      ignore(identifier)
      "ns=" + namespace_index.to_string() + ";g=<16-byte-guid>"
    }
    @uabinary.NodeId::ByteString(namespace_index~, identifier~) => {
      ignore(identifier)
      "ns=" + namespace_index.to_string() + ";b=<opaque-bytes>"
    }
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
    "moon-opcua-client", endpoint, "moonbit-live-crosscheck", 60_000.0, 16_777_216L,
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
    return Err("crosscheck: trailing CreateSessionResponse bytes")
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
    return Err("crosscheck: trailing ActivateSessionResponse bytes")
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
  let args = @env.args()
  let host = if args.length() >= 2 { args[1] } else { "127.0.0.1" }
  let port = if args.length() >= 3 {
    @string.parse_int(args[2]) catch {
      _ => {
        println("crosscheck: invalid port")
        @env.exit(1)
      }
    }
  } else {
    4841
  }
  match run(host, port) {
    Err(reason) => {
      println("live crosscheck failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}

///|
/// Allocate the next active-session request header and advance the handle.
fn next_header(
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  timeout_hint : Int64,
) -> Result[@services.RequestHeader, String] {
  let header = match
    session.active_request_header(
      handle[0],
      timeout_hint,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  Ok(header)
}

///|
/// One Read request carrying three NodeIds and positional value checks.
fn batch_read_three(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  temperature : @uabinary.NodeId,
  pressure : @uabinary.NodeId,
  humidity : @uabinary.NodeId,
) -> Result[Unit, String] {
  let header = match next_header(session, handle, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let request = @services.ReadRequest::new(
    header,
    0.0,
    @services.TimestampsToReturn::Neither,
    [
      @services.read_value(temperature),
      @services.read_value(pressure),
      @services.read_value(humidity),
    ],
  ).unwrap()
  let body = match
    exchange(connection, channel, @services.encode_read_request(request)) {
    Err(e) => return Err("crosscheck-sub: batch Read transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_read_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() ||
    response.response_header.service_result != 0L ||
    response.results.length() != 3 {
    return Err("crosscheck-sub: batch Read response shape mismatch")
  }
  let expected : Array[Double] = [25.75, 101.3, 45.0]
  for i in 0..<3 {
    let status = response.results[i].status_code.unwrap_or(0L)
    if status != 0L {
      return Err(
        "crosscheck-sub: batch Read result " +
        i.to_string() +
        " status " +
        status.to_string(),
      )
    }
    match response.results[i].value {
      Some(@uabinary.Variant::Double(value)) =>
        if value != expected[i] {
          return Err(
            "crosscheck-sub: batch Read result " +
            i.to_string() +
            " value mismatch",
          )
        }
      _ =>
        return Err(
          "crosscheck-sub: batch Read result " +
          i.to_string() +
          " is not Double",
        )
    }
  }
  println(
    "[crosscheck-sub] batch Read 3 nodes: Temperature=25.75 Pressure=101.3 Humidity=45.0 PASS",
  )
  Ok(())
}

///|
/// CreateSubscription -> CreateMonitoredItems -> Write-triggered DataChange ->
/// DeleteMonitoredItems -> DeleteSubscriptions on the live link.
fn run_subscription_chain(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  node : @uabinary.NodeId,
) -> Result[Unit, String] {
  let sub_header = match next_header(session, handle, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let sub_request = match
    @services.CreateSubscriptionRequest::new(
      sub_header, 100.0, 100, 5, 0, true, 0,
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
    Err(e) => return Err("crosscheck-sub: CreateSubscription transport: " + e)
    Ok(value) => value
  }
  let (sub_response, sub_end) = match
    @services.decode_create_subscription_response(sub_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if sub_end != sub_body.length() ||
    sub_response.response_header.service_result != 0L ||
    sub_response.subscription_id < 0L ||
    sub_response.revised_publishing_interval <= 0.0 {
    return Err("crosscheck-sub: CreateSubscription rejected")
  }
  let subscription_id = sub_response.subscription_id
  println("[crosscheck-sub] CreateSubscription: status=Good PASS")

  let item_header = match next_header(session, handle, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let monitored : @services.MonitoredItem = {
    client_handle: 1L,
    node_id: node,
    sampling_interval: 50.0,
    queue_size: 1L,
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
    Err(e) => return Err("crosscheck-sub: CreateMonitoredItems transport: " + e)
    Ok(value) => value
  }
  let (items_response, items_end) = match
    @services.decode_create_monitored_items_response(items_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if items_end != items_body.length() ||
    items_response.results.length() != 1 ||
    items_response.results[0].status_code != 0L ||
    items_response.results[0].monitored_item_id < 0L {
    return Err("crosscheck-sub: CreateMonitoredItems rejected")
  }
  let monitored_item_id = items_response.results[0].monitored_item_id
  println(
    "[crosscheck-sub] CreateMonitoredItems: client_handle=1 status=Good PASS",
  )

  let triggered_value : Double = 26.25
  let write_header = match next_header(session, handle, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let write_payload : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(triggered_value)),
    None,
  )
  let write = @services.WriteRequest::new(write_header, [
    @services.write_value(node, write_payload),
  ]).unwrap()
  let write_body = match
    exchange(connection, channel, @services.encode_write_request(write)) {
    Err(e) => return Err("crosscheck-sub: Write transport: " + e)
    Ok(value) => value
  }
  let (write_response, write_end) = match
    @services.decode_write_response(write_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let write_statuses = match write.pair_response(write_response) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if write_end != write_body.length() ||
    write_response.response_header.service_result != 0L ||
    write_statuses[0] != 0L {
    return Err("crosscheck-sub: Write rejected")
  }
  println("[crosscheck-sub] Write triggered DataChange: value=26.25 PASS")

  let mut seen = false
  let mut round = 0
  while round < 6 && !seen {
    round += 1
    let pub_header = match next_header(session, handle, 10_000L) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    match connection.set_receive_timeout(pub_header.timeout_hint.to_int()) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
    let pub_request : @services.PublishRequest = {
      request_header: pub_header,
      acknowledgements: [],
    }
    let pub_body = match
      exchange(
        connection,
        channel,
        @services.encode_publish_request(pub_request),
      ) {
      Err(e) => return Err("crosscheck-sub: Publish transport: " + e)
      Ok(value) => value
    }
    let (pub_response, pub_end) = match
      @services.decode_publish_response(pub_body, 0) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if pub_end != pub_body.length() ||
      pub_response.response_header.service_result != 0L {
      return Err("crosscheck-sub: Publish response shape mismatch")
    }
    match pub_response.matches_subscription(subscription_id) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
    for item in pub_response.notification.items {
      if item.client_handle == 1L {
        match item.value.value {
          Some(@uabinary.Variant::Double(value)) =>
            if value == triggered_value {
              seen = true
            }
          _ => return Err("crosscheck-sub: DataChange value is not a Double")
        }
      }
    }
  }
  if !seen {
    return Err(
      "crosscheck-sub: DataChange for the written value was not received",
    )
  }
  println(
    "[crosscheck-sub] Publish DataChange: client_handle=1 value=26.25 PASS",
  )

  let del_item_header = match next_header(session, handle, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let del_items_request = match
    @services.DeleteMonitoredItemsRequest::new(
      del_item_header,
      subscription_id,
      [monitored_item_id],
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let del_items_body = match
    exchange(
      connection,
      channel,
      @services.encode_delete_monitored_items_request(del_items_request),
    ) {
    Err(e) => return Err("crosscheck-sub: DeleteMonitoredItems transport: " + e)
    Ok(value) => value
  }
  let (del_items_response, del_items_end) = match
    @services.decode_delete_monitored_items_response(del_items_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if del_items_end != del_items_body.length() ||
    del_items_response.response_header.service_result != 0L ||
    del_items_response.results.length() != 1 ||
    del_items_response.results[0] != 0L {
    return Err("crosscheck-sub: DeleteMonitoredItems rejected")
  }
  println("[crosscheck-sub] DeleteMonitoredItems: status=Good PASS")

  let del_sub_header = match next_header(session, handle, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let del_sub_request = match
    @services.DeleteSubscriptionsRequest::new(del_sub_header, [subscription_id]) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let del_sub_body = match
    exchange(
      connection,
      channel,
      @services.encode_delete_subscriptions_request(del_sub_request),
    ) {
    Err(e) => return Err("crosscheck-sub: DeleteSubscriptions transport: " + e)
    Ok(value) => value
  }
  let (del_sub_response, del_sub_end) = match
    @services.decode_delete_subscriptions_response(del_sub_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if del_sub_end != del_sub_body.length() ||
    del_sub_response.response_header.service_result != 0L ||
    del_sub_response.results.length() != 1 ||
    del_sub_response.results[0] != 0L {
    return Err("crosscheck-sub: DeleteSubscriptions rejected")
  }
  println("[crosscheck-sub] DeleteSubscriptions: status=Good PASS")
  Ok(())
}
