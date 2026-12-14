///|
/// Run the fixed acceptance scenario documented in README.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let connection = match @transport.connect("127.0.0.1", 4840) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let result = run_connected(connection, endpoint)
  connection.close()
  result
}

///|
fn run_connected(
  connection : @transport.TcpConnection,
  endpoint : String,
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
    "moon-opcua-client", endpoint, "moonbit-live-read", 60_000.0, 16_777_216L,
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
    return Err("live-read: trailing CreateSessionResponse bytes")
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
    return Err("live-read: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session activated")

  // Renew the SecureChannel security token over the live channel. The server
  // answers with a new token for the same channel id and a higher token id, and
  // the session must keep working over the renewed channel.
  let old_token = match channel.channel_token() {
    None => return Err("live-read: SecureChannel token is missing")
    Some(value) => value
  }
  let renew_header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    3L,
    10_000L,
  ).unwrap()
  let renew_request = match
    @services.OpenSecureChannelRequest::renew_none(renew_header, 600_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let renew_frame = match channel.renew_channel(renew_request) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(renew_frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let renew_response_frame = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let renew_response = match
    channel.accept_renew_response(renew_response_frame) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let new_token = channel.channel_token().unwrap()
  if new_token.channel_id != old_token.channel_id {
    return Err("live-read: channel renewal changed the channel id")
  }
  if renew_response.security_token.token_id != new_token.token_id {
    return Err("live-read: renewed token is not the one the handshake stored")
  }
  if new_token.token_id <= old_token.token_id {
    return Err("live-read: channel renewal did not advance the token id")
  }
  println(
    "Secure channel renewed: channel=" +
    new_token.channel_id.to_string() +
    " token " +
    old_token.token_id.to_string() +
    " -> " +
    new_token.token_id.to_string(),
  )

  let objects_header = match
    session.active_request_header(
      4L,
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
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
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (objects_response, objects_end) = match
    @services.decode_browse_response(objects_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if objects_end != objects_body.length() ||
    objects_response.response_header.service_result != 0L ||
    objects_response.results.length() != 1 ||
    objects_response.results[0].status_code != 0L {
    return Err("live-read: Objects Browse failed")
  }
  let mut demo_node : @uabinary.NodeId? = None
  for reference in objects_response.results[0].references {
    if reference.browse_name.name == "Demo" {
      demo_node = Some(reference.node_id.node_id)
    }
  }
  let demo = match demo_node {
    None => return Err("live-read: Demo object was not discovered")
    Some(value) => value
  }

  // Walk the Demo branch through the paged Browse planner. The controlled
  // server splits references per page, so this exercises Browse ->
  // BrowseNext rounds over the real transport before reading the variable.
  let limits = match @clientcore.PagedBrowseLimits::new(8, 100) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let paginator = @clientcore.BrowsePaginator::new(limits)

  let mut handle : Int64 = 5L
  let demo_header = match
    session.active_request_header(
      handle,
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle = handle + 1L
  let demo_browse = @services.BrowseRequest::default_view(demo_header, 2L, [
    @services.forward_browse(demo),
  ]).unwrap()
  let demo_body = match
    exchange(connection, channel, @services.encode_browse_request(demo_browse)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (demo_response, demo_end) = match
    @services.decode_browse_response(demo_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if demo_end != demo_body.length() {
    return Err("live-read: trailing BrowseResponse bytes")
  }
  match paginator.begin_browse(demo_response) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }

  while paginator.has_more() && paginator.error() == None {
    let next_header = match
      session.active_request_header(
        handle,
        10_000L,
        timestamp=@services.ua_datetime_from_unix_millis(
          @transport.wall_clock_ms(),
        ),
      ) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    handle = handle + 1L
    let next_request = match paginator.next_continuation(next_header) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    let next_body = match
      exchange(
        connection,
        channel,
        @services.encode_browse_next_request(next_request),
      ) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    let (next_response, next_end) = match
      @services.decode_browse_next_response(next_body, 0) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    if next_end != next_body.length() {
      return Err("live-read: trailing BrowseNextResponse bytes")
    }
    match paginator.accept_next(next_response) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }
  match paginator.error() {
    Some(reason) => return Err("live-read: paged browse failed: " + reason)
    None => ()
  }
  // Release any leftover server cursors before leaving the browse walk.
  if paginator.pending_count() > 0 {
    let rel_header = match
      session.active_request_header(
        handle,
        10_000L,
        timestamp=@services.ua_datetime_from_unix_millis(
          @transport.wall_clock_ms(),
        ),
      ) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    handle = handle + 1L
    let rel_request = match paginator.release_request(rel_header) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    let rel_body = match
      exchange(
        connection,
        channel,
        @services.encode_browse_next_request(rel_request),
      ) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    let (rel_response, rel_end) = match
      @services.decode_browse_next_response(rel_body, 0) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    if rel_end != rel_body.length() {
      return Err("live-read: trailing BrowseNext release response bytes")
    }
    match paginator.accept_release(rel_response) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
  }

  println(
    "Paged browse: " +
    paginator.reference_count().to_string() +
    " references across " +
    paginator.pages_used().to_string() +
    " Browse round(s)",
  )
  let mut temperature_node : @uabinary.NodeId? = None
  for reference in paginator.references() {
    if reference.browse_name.name == "Temperature" {
      temperature_node = Some(reference.node_id.node_id)
    }
  }
  let node = match temperature_node {
    None => return Err("live-read: Temperature variable was not discovered")
    Some(value) => value
  }
  println("Browsed: Objects/Demo/Temperature")

  let read_header = match
    session.active_request_header(
      handle,
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle = handle + 1L
  let read = @services.ReadRequest::new(
    read_header,
    0.0,
    @services.TimestampsToReturn::Neither,
    [@services.read_value(node)],
  ).unwrap()
  let read_body = match
    exchange(connection, channel, @services.encode_read_request(read)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (response, read_end) = match
    @services.decode_read_response(read_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if read_end != read_body.length() {
    return Err("live-read: trailing ReadResponse bytes")
  }
  if response.response_header.service_result != 0L ||
    response.results.length() != 1 {
    return Err("live-read: server did not return one successful result")
  }
  let value = match response.results[0].value {
    Some(@uabinary.Variant::Double(value)) => value
    _ => return Err("live-read: expected a Double value")
  }
  let status = response.results[0].status_code.unwrap_or(0L)
  if status != 0L {
    return Err("live-read: bad node StatusCode " + status.to_string())
  }
  println("Node: ns=2;s=Demo.Temperature")
  println("Status: Good")
  println("Value: " + value.to_string())

  // Write a new value back, then read it again to close the Write loop over
  // the real transport. The controlled server marks Temperature writable.
  let written : Double = 25.75
  let write_header = match
    session.active_request_header(
      handle,
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle = handle + 1L
  let write_payload : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(written)),
    None,
  )
  let write = @services.WriteRequest::new(write_header, [
    @services.write_value(node, write_payload),
  ]).unwrap()
  let write_body = match
    exchange(connection, channel, @services.encode_write_request(write)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (write_response, write_end) = match
    @services.decode_write_response(write_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if write_end != write_body.length() {
    return Err("live-read: trailing WriteResponse bytes")
  }
  let write_statuses = match write.pair_response(write_response) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if write_response.response_header.service_result != 0L ||
    write_statuses[0] != 0L {
    return Err(
      "live-read: Write rejected with StatusCode " +
      write_statuses[0].to_string(),
    )
  }
  println("Wrote: " + written.to_string())

  let reread_header = match
    session.active_request_header(
      handle,
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle = handle + 1L
  let reread = @services.ReadRequest::new(
    reread_header,
    0.0,
    @services.TimestampsToReturn::Neither,
    [@services.read_value(node)],
  ).unwrap()
  let reread_body = match
    exchange(connection, channel, @services.encode_read_request(reread)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (reread_response, reread_end) = match
    @services.decode_read_response(reread_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if reread_end != reread_body.length() {
    return Err("live-read: trailing ReadResponse bytes")
  }
  if reread_response.response_header.service_result != 0L ||
    reread_response.results.length() != 1 {
    return Err("live-read: server did not return one reread result")
  }
  let reread_value = match reread_response.results[0].value {
    Some(@uabinary.Variant::Double(value)) => value
    _ => return Err("live-read: reread expected a Double value")
  }
  if reread_value != written {
    return Err(
      "live-read: read-back mismatch, expected " +
      written.to_string() +
      " got " +
      reread_value.to_string(),
    )
  }
  println("Read back: " + reread_value.to_string())

  // Read-metadata check over the real link: write a DataValue that carries an
  // explicit source timestamp, then read the node back with both timestamps
  // selected. The server keeps that source timestamp and fills its own server
  // timestamp on write, so both assertions compare values this client caused.
  let stamp_header = match
    session.active_request_header(
      handle,
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle = handle + 1L
  let stamp_millis = @transport.wall_clock_ms()
  let stamp_ticks = @services.ua_datetime_from_unix_millis(stamp_millis)
  let stamped_payload : @uabinary.DataValue = {
    value: Some(@uabinary.double_variant(26.25)),
    status_code: None,
    source_timestamp: Some(stamp_ticks),
    server_timestamp: None,
    source_picoseconds: None,
    server_picoseconds: None,
  }
  let stamped_write = @services.WriteRequest::new(stamp_header, [
    @services.write_value(node, stamped_payload),
  ]).unwrap()
  let stamped_body = match
    exchange(connection, channel, @services.encode_write_request(stamped_write)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (stamped_response, stamped_end) = match
    @services.decode_write_response(stamped_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if stamped_end != stamped_body.length() {
    return Err("live-read: trailing stamped WriteResponse bytes")
  }
  let stamped_statuses = match stamped_write.pair_response(stamped_response) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if stamped_statuses[0] != 0L {
    return Err("live-read: stamped Write rejected")
  }

  let meta_header = match
    session.active_request_header(
      handle,
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle = handle + 1L
  let meta_read = @services.ReadRequest::new(
    meta_header,
    0.0,
    @services.TimestampsToReturn::Both,
    [@services.read_value(node)],
  ).unwrap()
  let meta_body = match
    exchange(connection, channel, @services.encode_read_request(meta_read)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (meta_response, meta_end) = match
    @services.decode_read_response(meta_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if meta_end != meta_body.length() || meta_response.results.length() != 1 {
    return Err("live-read: expected one timestamped Read result")
  }
  if meta_response.diagnostics.length() != 0 {
    return Err("live-read: unexpected ReadResponse diagnostic entries")
  }
  let source_ticks = match meta_response.results[0].source_timestamp {
    Some(ticks) => ticks
    None => return Err("live-read: server returned no source timestamp")
  }
  let server_ticks = match meta_response.results[0].server_timestamp {
    Some(ticks) => ticks
    None => return Err("live-read: server returned no server timestamp")
  }
  if source_ticks != stamp_ticks {
    return Err(
      "live-read: source timestamp changed on the round trip, wrote " +
      stamp_ticks.to_string() +
      " read " +
      source_ticks.to_string(),
    )
  }
  let server_millis = @services.unix_millis_from_ua_datetime(server_ticks)
  // The server stamps its own write time, so it must come from this run.
  if server_millis < 1_700_000_000_000L ||
    server_millis > stamp_millis + 600_000L {
    return Err("live-read: server timestamp is not from this run")
  }
  println("Source timestamp: " + source_ticks.to_string() + " ticks")
  println("Server timestamp: " + server_ticks.to_string() + " ticks")
  println("Read metadata: source/server timestamps exposed, diagnostics=0 PASS")

  // Read legal Float array and matrix nodes from the same real server. This
  // proves DataValue no longer rejects the array/dimensions encoding flags.
  let aggregate_header = match
    session.active_request_header(
      handle,
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle = handle + 1L
  let float_array_node = @uabinary.string_node_id(2, "Demo.FloatArray").unwrap()
  let float_matrix_node = @uabinary.string_node_id(2, "Demo.FloatMatrix").unwrap()
  let aggregate_read = @services.ReadRequest::new(
    aggregate_header,
    0.0,
    @services.TimestampsToReturn::Neither,
    [
      @services.read_value(float_array_node),
      @services.read_value(float_matrix_node),
    ],
  ).unwrap()
  let aggregate_body = match
    exchange(connection, channel, @services.encode_read_request(aggregate_read)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (aggregate_response, aggregate_end) = match
    @services.decode_read_response(aggregate_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if aggregate_end != aggregate_body.length() ||
    aggregate_response.results.length() != 2 {
    return Err("live-read: expected Float array and matrix results")
  }
  match aggregate_response.results[0].value {
    Some(
      @uabinary.Variant::Array(
        {
          element_type: 10,
          values: [
            @uabinary.Variant::Float(1.25F),
            @uabinary.Variant::Float(2.5F),
            @uabinary.Variant::Float(3.75F),
          ],
          dimensions: None,
        },
      ),
    ) => ()
    _ => return Err("live-read: Float array value mismatch")
  }
  match aggregate_response.results[1].value {
    Some(
      @uabinary.Variant::Array(
        {
          element_type: 10,
          values: [
            @uabinary.Variant::Float(1.0F),
            @uabinary.Variant::Float(2.0F),
            @uabinary.Variant::Float(3.0F),
            @uabinary.Variant::Float(4.0F),
          ],
          dimensions: Some([2, 2]),
        },
      ),
    ) => ()
    Some(@uabinary.Variant::Array(value)) => {
      let dimension_text = match value.dimensions {
        None => "none"
        Some(items) => items.map(item => item.to_string()).join(",")
      }
      return Err(
        "live-read: Float matrix value mismatch type=" +
        value.element_type.to_string() +
        " dimensions=" +
        dimension_text +
        " values=" +
        value.values.length().to_string(),
      )
    }
    _ => return Err("live-read: Float matrix value mismatch (not an array)")
  }
  println("Variant array: Float[3] PASS")
  println("Variant matrix: Float[2,2] PASS")

  // Non-numeric scalars over the same real link. The Variant row is Supported, so
  // it needs more than Float/Double arrays crossing a real ReadResponse: the
  // controlled server publishes one node per server-producible BuiltInType family
  // (NodeId, StatusCode, LocalizedText, QualifiedName) and this block decodes
  // each value from the wire and compares it with what the server published.
  let scalar_header = match
    session.active_request_header(
      handle,
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle = handle + 1L
  let scalar_nodes = [
    @uabinary.string_node_id(2, "Demo.ScalarNodeId").unwrap(),
    @uabinary.string_node_id(2, "Demo.ScalarStatusCode").unwrap(),
    @uabinary.string_node_id(2, "Demo.ScalarLocalizedText").unwrap(),
    @uabinary.string_node_id(2, "Demo.ScalarQualifiedName").unwrap(),
  ]
  let scalar_read = @services.ReadRequest::new(
    scalar_header,
    0.0,
    @services.TimestampsToReturn::Neither,
    scalar_nodes.map(node => @services.read_value(node)),
  ).unwrap()
  let scalar_body = match
    exchange(connection, channel, @services.encode_read_request(scalar_read)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (scalar_response, scalar_end) = match
    @services.decode_read_response(scalar_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if scalar_end != scalar_body.length() ||
    scalar_response.results.length() != scalar_nodes.length() {
    return Err("live-read: expected four non-numeric scalar results")
  }
  for index in 0..<scalar_response.results.length() {
    if scalar_response.results[index].status_code.unwrap_or(0L) != 0L {
      return Err(
        "live-read: scalar node StatusCode is not Good at index " +
        index.to_string(),
      )
    }
  }
  // Every node prints two things: what the decoder produced from the wire and
  // what the controlled server published. A mismatch returns before the PASS
  // line, so a PASS line in the log means the two printed values are equal.
  match scalar_response.results[0].value {
    Some(
      @uabinary.Variant::NodeId(
        @uabinary.NodeId::String(namespace_index~, identifier~),
      ),
    ) => {
      if namespace_index != 2 || identifier != "Demo.Temperature" {
        return Err(
          "live-read: NodeId scalar mismatch, decoded ns=" +
          namespace_index.to_string() +
          ";s=" +
          identifier,
        )
      }
      println(
        "Variant scalar NodeId: decoded=ns=" +
        namespace_index.to_string() +
        ";s=" +
        identifier +
        " published=ns=2;s=Demo.Temperature PASS",
      )
    }
    _ => return Err("live-read: NodeId scalar is not a String NodeId")
  }
  match scalar_response.results[1].value {
    Some(@uabinary.Variant::StatusCode(code)) => {
      if code != 0x8034_0000L {
        return Err(
          "live-read: StatusCode scalar mismatch, decoded=" +
          code.to_string() +
          " published=0x80340000",
        )
      }
      println(
        "Variant scalar StatusCode (0x80340000): decoded=" +
        code.to_string() +
        " published=" +
        0x8034_0000L.to_string() +
        " PASS",
      )
    }
    _ => return Err("live-read: StatusCode scalar is not a StatusCode")
  }
  match scalar_response.results[2].value {
    Some(@uabinary.Variant::LocalizedText(text)) => {
      if text.locale != Some("zh-CN") || text.text != Some("温度") {
        return Err("live-read: LocalizedText scalar mismatch")
      }
      println(
        "Variant scalar LocalizedText: decoded=Text=\"" +
        text.text.unwrap_or("") +
        "\" Locale=\"" +
        text.locale.unwrap_or("") +
        "\" published=Text=\"温度\" Locale=\"zh-CN\" PASS",
      )
    }
    _ => return Err("live-read: LocalizedText scalar is not a LocalizedText")
  }
  match scalar_response.results[3].value {
    Some(@uabinary.Variant::QualifiedName(name)) => {
      if name.namespace_index != 2 || name.name != "Temperature" {
        return Err(
          "live-read: QualifiedName scalar mismatch, decoded Name=" +
          name.name +
          " NamespaceIndex=" +
          name.namespace_index.to_string(),
        )
      }
      println(
        "Variant scalar QualifiedName: decoded=Name=\"" +
        name.name +
        "\" NamespaceIndex=" +
        name.namespace_index.to_string() +
        " published=Name=\"Temperature\" NamespaceIndex=2 PASS",
      )
    }
    _ => return Err("live-read: QualifiedName scalar is not a QualifiedName")
  }

  let close = match
    session.begin_close(
      handle,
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
    return Err("live-read: trailing CloseSessionResponse bytes")
  }
  match session.accept_close(closed) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Session closed")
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
fn main {
  match run() {
    Err(reason) => {
      println("live read failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
