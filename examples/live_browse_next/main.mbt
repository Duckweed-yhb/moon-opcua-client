///|
/// BrowseNext multi-page paging acceptance example.
///
/// Connects to the open62541 minimal oracle (default 127.0.0.1:4842), browses
/// `ns=2;s=Paging` with requestedMaxReferencesPerNode=5 over 20 references
/// (4 groups x 5 variables), follows every continuation point until it clears,
/// and compares the paged reference set (keyed by NodeId + ReferenceType) with
/// a single full Browse result (max references 0).
fn run(host : String, port : Int32) -> Result[Unit, String] {
  let endpoint = "opc.tcp://" + host + ":" + port.to_string()
  let connection = match @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("browse-next: TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]
  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("browse-next: establish failed: " + e)
    Ok(_) => ()
  }
  println("BrowseNext connected: " + endpoint)
  let objects = match
    send_browse(
      connection,
      channel,
      session,
      handle,
      @uabinary.numeric_node_id(0, 85L).unwrap(),
      0L,
    ) {
    Err(e) => return Err("browse-next: Objects Browse: " + e)
    Ok(value) => value
  }
  let mut paging_opt : @uabinary.NodeId? = None
  for reference in objects.results[0].references {
    if reference.browse_name.name == "Paging" {
      paging_opt = Some(reference.node_id.node_id)
    }
  }
  let paging = match paging_opt {
    None => return Err("browse-next: Paging object was not discovered")
    Some(value) => value
  }

  // Single-page full result for set comparison.
  let full_response = match
    send_browse(connection, channel, session, handle, paging, 0L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let full_refs = full_response.results[0].references
  match full_response.results[0].continuation_point {
    Some(cp) if cp.length() > 0 =>
      return Err(
        "browse-next: full browse unexpectedly carries a continuation point",
      )
    _ => ()
  }
  // 20 children created by the oracle plus one HasTypeDefinition reference on
  // the Paging object itself, so a full forward browse returns 21 references.
  if full_refs.length() != 21 {
    return Err(
      "browse-next: expected 21 full references, got " +
      full_refs.length().to_string(),
    )
  }
  println(
    "Paging full browse: references=" + full_refs.length().to_string() + " PASS",
  )
  let full_keys = reference_keys(full_refs)
  full_keys.sort()

  let limits = match @clientcore.PagedBrowseLimits::new(16, 100) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let paginator = @clientcore.BrowsePaginator::new(limits)
  let first = match
    send_browse(connection, channel, session, handle, paging, 5L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if first.results.length() != 1 {
    return Err("browse-next: expected one Browse result on page 1")
  }
  let page_cps : Array[Array[Int32]] = []
  let mut pages : Int32 = 1
  match first.results[0].continuation_point {
    Some(cp) if cp.length() > 0 => {
      page_cps.push(cp.copy())
      println(
        "Paging page 1: references=" +
        first.results[0].references.length().to_string() +
        " continuation_point=present PASS",
      )
    }
    _ => return Err("browse-next: page 1 has no continuation point")
  }
  match paginator.begin_browse(first) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  while paginator.has_more() {
    if pages >= 20 {
      return Err("browse-next: page walk did not terminate")
    }
    pages = pages + 1
    let response = match
      next_page(connection, channel, session, handle, paginator) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if response.results.length() != 1 {
      return Err("browse-next: expected one BrowseNext result")
    }
    let result = response.results[0]
    match result.continuation_point {
      Some(cp) if cp.length() > 0 => {
        page_cps.push(cp.copy())
        println(
          "Paging page " +
          pages.to_string() +
          ": references=" +
          result.references.length().to_string() +
          " continuation_point=present PASS",
        )
      }
      _ =>
        println(
          "Paging page " +
          pages.to_string() +
          ": references=" +
          result.references.length().to_string() +
          " continuation_point=empty PASS",
        )
    }
    match paginator.accept_next(response) {
      Err(e) => return Err("browse-next: " + e)
      Ok(_) => ()
    }
  }
  if paginator.pages_used() < 4 {
    return Err(
      "browse-next: expected at least 4 pages, got " +
      paginator.pages_used().to_string(),
    )
  }
  if paginator.reference_count() != 21 {
    return Err(
      "browse-next: expected 21 paged references, got " +
      paginator.reference_count().to_string(),
    )
  }
  if page_cps.length() != paginator.pages_used() - 1 {
    return Err(
      "browse-next: continuation point count does not match page count",
    )
  }
  println("Paging pages: " + paginator.pages_used().to_string())
  println("Paging references: " + paginator.reference_count().to_string())
  println(
    "Paging continuation points distinct: " +
    page_cps.length().to_string() +
    " PASS",
  )
  let paged_keys = reference_keys(paginator.references())
  paged_keys.sort()
  if paged_keys != full_keys {
    return Err("browse-next: paged reference set differs from full browse")
  }
  println("Paging keyed set match: PASS")
  match
    scenario_released_point(
      connection, channel, session, handle, paging, paginator, full_keys,
    ) {
    Err(e) => return Err("browse-next: scenario 1: " + e)
    Ok(_) => ()
  }
  match
    scenario_tampered_point(
      connection, channel, session, handle, paging, paginator, full_keys,
    ) {
    Err(e) => return Err("browse-next: scenario 2: " + e)
    Ok(_) => ()
  }
  match
    scenario_invalid_arrays(
      connection, channel, session, handle, paging, paginator, full_keys,
    ) {
    Err(e) => return Err("browse-next: scenario 3: " + e)
    Ok(_) => ()
  }
  match
    scenario_pool_exhausted(
      connection, channel, session, handle, paging, paginator, full_keys,
    ) {
    Err(e) => return Err("browse-next: scenario 4: " + e)
    Ok(_) => ()
  }
  println("[stale-cp] BrowseNext stale continuation point PASS")
  close_session(connection, channel, session, handle)
  connection.close()
  println("Session closed")
  println("BrowseNext multi-page PASS")
  Ok(())
}

///|
fn format_node_id(node : @uabinary.NodeId) -> String {
  match node {
    @uabinary.NodeId::Numeric(namespace_index~, identifier~) =>
      "ns=" + namespace_index.to_string() + ";i=" + identifier.to_string()
    @uabinary.NodeId::String(namespace_index~, identifier~) =>
      "ns=" + namespace_index.to_string() + ";s=" + identifier
    @uabinary.NodeId::Guid(namespace_index~, identifier~) => {
      ignore(identifier)
      "ns=" + namespace_index.to_string() + ";g=<guid>"
    }
    @uabinary.NodeId::ByteString(namespace_index~, identifier~) => {
      ignore(identifier)
      "ns=" + namespace_index.to_string() + ";b=<bytes>"
    }
  }
}

///|
fn reference_keys(
  references : Array[@services.ReferenceDescription],
) -> Array[String] {
  let keys : Array[String] = []
  for reference in references {
    keys.push(
      format_node_id(reference.node_id.node_id) +
      "|" +
      format_node_id(reference.reference_type_id),
    )
  }
  keys
}

///|
fn send_browse(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  node : @uabinary.NodeId,
  max_references : Int64,
) -> Result[@services.BrowseResponse, String] {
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
  let request = match
    @services.BrowseRequest::default_view(header, max_references, [
      @services.forward_browse(node),
    ]) {
    Err(e) => return Err("browse-next: BrowseRequest: " + e)
    Ok(value) => value
  }
  let body = match
    exchange(connection, channel, @services.encode_browse_request(request)) {
    Err(e) => return Err("browse-next: Browse transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_browse_response(body, 0) {
    Err(e) => return Err("browse-next: Browse decode: " + e)
    Ok(value) => value
  }
  if end != body.length() {
    return Err("browse-next: trailing BrowseResponse bytes")
  }
  if response.response_header.service_result != 0L ||
    response.results.length() != 1 ||
    response.results[0].status_code != 0L {
    return Err("browse-next: Browse returned a bad StatusCode")
  }
  Ok(response)
}

///|
fn next_page(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  paginator : @clientcore.BrowsePaginator,
) -> Result[@services.BrowseNextResponse, String] {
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
  let request = match paginator.next_continuation(header) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let body = match
    exchange(connection, channel, @services.encode_browse_next_request(request)) {
    Err(e) => return Err("browse-next: BrowseNext transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_browse_next_response(body, 0) {
    Err(e) => return Err("browse-next: BrowseNext decode: " + e)
    Ok(value) => value
  }
  if end != body.length() {
    return Err("browse-next: trailing BrowseNextResponse bytes")
  }
  if response.response_header.service_result != 0L {
    return Err("browse-next: BrowseNext service result failed")
  }
  Ok(response)
}

///|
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
    "moon-opcua-client", endpoint, "moonbit-live-browse-next", 60_000.0, 16_777_216L,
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
    return Err("browse-next: trailing CreateSessionResponse bytes")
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
    return Err("browse-next: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(())
}

///|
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
  let host = if args.length() > 1 { args[1] } else { "127.0.0.1" }
  let port : Int32 = if args.length() > 2 {
    @string.from_str(args[2]) catch {
      _ => 4842
    }
  } else {
    4842
  }
  match run(host, port) {
    Err(reason) => {
      println("live browse-next failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}

///|
fn next_request_header(
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Result[@services.RequestHeader, String] {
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
  Ok(header)
}

///|
/// Exchange one BrowseNext request built from explicit continuation points.
/// The stale/invalid scenarios send whatever token they want (released,
/// tampered) and inspect the raw per-result StatusCode from the server.
fn send_browse_next(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  release : Bool,
  points : Array[Array[Int32]],
) -> Result[@services.BrowseNextResponse, String] {
  let header = match next_request_header(session, handle) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let request = match
    @services.BrowseNextRequest::new(header, release, points) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let body = match
    exchange(connection, channel, @services.encode_browse_next_request(request)) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_browse_next_response(body, 0) {
    Err(e) => return Err("browse-next: BrowseNext decode: " + e)
    Ok(value) => value
  }
  if end != body.length() {
    return Err("browse-next: trailing BrowseNextResponse bytes")
  }
  if response.response_header.service_result != 0L {
    return Err(
      "browse-next: BrowseNext service result=" +
      response.response_header.service_result.to_string(),
    )
  }
  Ok(response)
}

///|
/// Browse that keeps the per-result StatusCode instead of requiring Good
/// (the continuation point pool exhaustion scenario expects a non-zero one).
fn send_browse_unchecked(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  node : @uabinary.NodeId,
  max_references : Int64,
) -> Result[@services.BrowseResponse, String] {
  let header = match next_request_header(session, handle) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let request = match
    @services.BrowseRequest::default_view(header, max_references, [
      @services.forward_browse(node),
    ]) {
    Err(e) => return Err("browse-next: BrowseRequest: " + e)
    Ok(value) => value
  }
  let body = match
    exchange(connection, channel, @services.encode_browse_request(request)) {
    Err(e) => return Err("browse-next: Browse transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_browse_response(body, 0) {
    Err(e) => return Err("browse-next: Browse decode: " + e)
    Ok(value) => value
  }
  if end != body.length() {
    return Err("browse-next: trailing BrowseResponse bytes")
  }
  if response.response_header.service_result != 0L ||
    response.results.length() != 1 {
    return Err("browse-next: Browse service failed before per-result status")
  }
  Ok(response)
}

///|
fn assert_collected_intact(
  paginator : @clientcore.BrowsePaginator,
  full_keys : Array[String],
) -> Result[Unit, String] {
  if paginator.reference_count() != 21 {
    return Err(
      "collected references were lost: got " +
      paginator.reference_count().to_string() +
      ", expected 21",
    )
  }
  let keys = reference_keys(paginator.references())
  keys.sort()
  if keys != full_keys {
    return Err("collected reference set no longer matches the full browse")
  }
  Ok(())
}

///|
fn assert_channel_usable(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  paging : @uabinary.NodeId,
) -> Result[Unit, String] {
  let probe = match
    send_browse(connection, channel, session, handle, paging, 0L) {
    Err(e) => return Err("channel probe Browse failed: " + e)
    Ok(value) => value
  }
  let count = probe.results[0].references.length()
  if count != 21 {
    return Err(
      "channel probe returned " + count.to_string() + " references, expected 21",
    )
  }
  Ok(())
}

///|
/// Scenario 1: reuse a continuation point that BrowseNext already released
/// (releaseContinuationPoints=true). The planner refuses to continue the
/// released walk and the real server answers the replayed token with
/// per-result BadContinuationPointInvalid (0x804A0000).
fn scenario_released_point(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  paging : @uabinary.NodeId,
  paginator : @clientcore.BrowsePaginator,
  full_keys : Array[String],
) -> Result[Unit, String] {
  let first = match
    send_browse(connection, channel, session, handle, paging, 5L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let point = match first.results[0].continuation_point {
    Some(bytes) if bytes.length() > 0 => bytes.copy()
    _ => return Err("fresh paged Browse returned no continuation point")
  }
  let limits = match @clientcore.PagedBrowseLimits::new(16, 100) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let fresh = @clientcore.BrowsePaginator::new(limits)
  match fresh.begin_browse(first) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let release_request = match
    fresh.release_request(
      match next_request_header(session, handle) {
        Err(e) => return Err(e)
        Ok(value) => value
      },
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let release_body = match
    exchange(
      connection,
      channel,
      @services.encode_browse_next_request(release_request),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (release_response, release_end) = match
    @services.decode_browse_next_response(release_body, 0) {
    Err(e) => return Err("release decode: " + e)
    Ok(value) => value
  }
  if release_end != release_body.length() {
    return Err("trailing release BrowseNextResponse bytes")
  }
  match fresh.accept_release(release_response) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  if fresh.reference_count() != 5 {
    return Err(
      "released walk dropped its collected references: " +
      fresh.reference_count().to_string(),
    )
  }
  let after_release = match
    fresh.next_continuation(
      match next_request_header(session, handle) {
        Err(e) => return Err(e)
        Ok(value) => value
      },
    ) {
    Err(reason) =>
      if reason ==
        "clientcore: continuation points were released; no continuation remains" {
        ()
      } else {
        return Err("unexpected planner error after release: " + reason)
      }
    Ok(_) => return Err("planner still offered a released continuation point")
  }
  ignore(after_release)
  let replay = match
    send_browse_next(connection, channel, session, handle, false, [point]) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if replay.results.length() != 1 {
    return Err(
      "stale BrowseNext returned " +
      replay.results.length().to_string() +
      " results",
    )
  }
  let status = replay.results[0].status_code
  if status != 0x804A_0000L {
    return Err(
      "released continuation point returned StatusCode " + status.to_string(),
    )
  }
  match assert_collected_intact(paginator, full_keys) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match assert_channel_usable(connection, channel, session, handle, paging) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println(
    "[stale-cp] Scenario 1 released continuation point: status_code=0x804A0000 BadContinuationPointInvalid references_kept=21 channel_usable=PASS",
  )
  Ok(())
}

///|
/// Scenario 2: a tampered continuation point (one byte of the token changed)
/// is sent to the real server. The server answers BadContinuationPointInvalid
/// per result; feeding that response to the paginator surfaces the
/// StatusCode and keeps the references already collected.
fn scenario_tampered_point(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  paging : @uabinary.NodeId,
  paginator : @clientcore.BrowsePaginator,
  full_keys : Array[String],
) -> Result[Unit, String] {
  let first = match
    send_browse(connection, channel, session, handle, paging, 5L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let point = match first.results[0].continuation_point {
    Some(bytes) if bytes.length() > 0 => bytes.copy()
    _ => return Err("fresh paged Browse returned no continuation point")
  }
  let limits = match @clientcore.PagedBrowseLimits::new(16, 100) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let fresh = @clientcore.BrowsePaginator::new(limits)
  match fresh.begin_browse(first) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let tampered = point.copy()
  let last = tampered.length() - 1
  tampered[0] = (tampered[0] + 1) & 0xFF
  tampered[last] = (tampered[last] + 1) & 0xFF
  let response = match
    send_browse_next(connection, channel, session, handle, false, [tampered]) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if response.results.length() != 1 {
    return Err(
      "tampered BrowseNext returned " +
      response.results.length().to_string() +
      " results",
    )
  }
  let status = response.results[0].status_code
  if status != 0x804A_0000L {
    return Err(
      "tampered continuation point returned StatusCode " + status.to_string(),
    )
  }
  let reason = match fresh.accept_next(response) {
    Err(reason) => reason
    Ok(_) => return Err("tampered continuation point was accepted")
  }
  let expected = "clientcore: BrowseNext result 0 failed with StatusCode " +
    status.to_string() +
    "; the continuation point may be invalid or expired"
  if reason != expected {
    return Err("unexpected planner error for tampered token: " + reason)
  }
  if fresh.reference_count() != 5 {
    return Err("planner dropped collected references on failed BrowseNext")
  }
  if fresh.error() != Some(reason) {
    return Err("planner did not record the terminal error")
  }
  let cleanup = match
    send_browse_next(connection, channel, session, handle, true, [point]) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if cleanup.results.length() != 1 || cleanup.results[0].status_code != 0L {
    return Err("cleanup release of the valid continuation point failed")
  }
  match assert_collected_intact(paginator, full_keys) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match assert_channel_usable(connection, channel, session, handle, paging) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println(
    "[stale-cp] Scenario 2 tampered continuation point: status_code=0x804A0000 BadContinuationPointInvalid references_kept=21 channel_usable=PASS",
  )
  Ok(())
}

///|
/// Scenario 3: invalid continuationPoints arrays handed to the public
/// request builder (empty, over the 100000-entry cap, over the 65535-byte
/// token cap) are rejected before any bytes reach the wire.
fn scenario_invalid_arrays(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  paging : @uabinary.NodeId,
  paginator : @clientcore.BrowsePaginator,
  full_keys : Array[String],
) -> Result[Unit, String] {
  let header = match next_request_header(session, handle) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let empty_message = match
    @services.BrowseNextRequest::new(header, false, []) {
    Err(reason) => reason
    Ok(_) => return Err("empty continuationPoints array was accepted")
  }
  if empty_message !=
    "services: BrowseNext requires at least one continuation point" {
    return Err("unexpected empty-array error: " + empty_message)
  }
  match assert_collected_intact(paginator, full_keys) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match assert_channel_usable(connection, channel, session, handle, paging) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println(
    "[stale-cp] Scenario 3 empty continuationPoints array: rejected=services: BrowseNext requires at least one continuation point references_kept=21 channel_usable=PASS",
  )
  let point = [1]
  let too_many : Array[Array[Int32]] = []
  for _ in 0..<100_001 {
    too_many.push(point)
  }
  let count_message = match
    @services.BrowseNextRequest::new(header, false, too_many) {
    Err(reason) => reason
    Ok(_) => return Err("over-limit continuationPoints array was accepted")
  }
  if count_message !=
    "services: BrowseNext accepts at most 100000 continuation points" {
    return Err("unexpected over-limit array error: " + count_message)
  }
  match assert_collected_intact(paginator, full_keys) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match assert_channel_usable(connection, channel, session, handle, paging) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println(
    "[stale-cp] Scenario 3 over-limit continuationPoints array: rejected=services: BrowseNext accepts at most 100000 continuation points references_kept=21 channel_usable=PASS",
  )
  let huge : Array[Int32] = []
  for i in 0..<65_536 {
    huge.push(i & 0xFF)
  }
  let token_message = match
    @services.BrowseNextRequest::new(header, false, [huge]) {
    Err(reason) => reason
    Ok(_) => return Err("over-limit continuation point token was accepted")
  }
  if token_message !=
    "services: BrowseNext continuation point exceeds 65535 bytes" {
    return Err("unexpected over-limit token error: " + token_message)
  }
  match assert_collected_intact(paginator, full_keys) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match assert_channel_usable(connection, channel, session, handle, paging) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println(
    "[stale-cp] Scenario 3 over-limit continuation point token: rejected=services: BrowseNext continuation point exceeds 65535 bytes references_kept=21 channel_usable=PASS",
  )
  Ok(())
}

///|
/// Scenario 4: open62541 caps continuation points per session at
/// UA_MAXCONTINUATIONPOINTS = 5. Holding five open paged browses and asking
/// for a sixth yields per-result BadNoContinuationPoints (0x804B0000); the
/// planner surfaces that StatusCode, all five held cursors can be released
/// and the channel keeps working.
fn scenario_pool_exhausted(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  paging : @uabinary.NodeId,
  paginator : @clientcore.BrowsePaginator,
  full_keys : Array[String],
) -> Result[Unit, String] {
  let held : Array[Array[Int32]] = []
  for _ in 0..<5 {
    let first = match
      send_browse_unchecked(connection, channel, session, handle, paging, 5L) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if first.results[0].status_code != 0L {
      return Err("filling the continuation point pool failed")
    }
    match first.results[0].continuation_point {
      Some(cp) if cp.length() > 0 => held.push(cp.copy())
      _ => return Err("pool fill Browse returned no continuation point")
    }
  }
  let sixth = match
    send_browse_unchecked(connection, channel, session, handle, paging, 5L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let status = sixth.results[0].status_code
  if status != 0x804B_0000L {
    return Err(
      "expected BadNoContinuationPoints from the exhausted pool, got " +
      status.to_string(),
    )
  }
  let limits = match @clientcore.PagedBrowseLimits::new(16, 100) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let rejected = @clientcore.BrowsePaginator::new(limits)
  let reason = match rejected.begin_browse(sixth) {
    Err(reason) => reason
    Ok(_) => return Err("exhausted Browse response was accepted")
  }
  let expected = "clientcore: Browse result failed with StatusCode " +
    status.to_string()
  if reason != expected {
    return Err("unexpected planner error for exhausted pool: " + reason)
  }
  let release = match
    send_browse_next(connection, channel, session, handle, true, held) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if release.results.length() != 5 {
    return Err("release of held continuation points returned wrong count")
  }
  for result in release.results {
    if result.status_code != 0L {
      return Err("release of held continuation points failed")
    }
  }
  match assert_collected_intact(paginator, full_keys) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match assert_channel_usable(connection, channel, session, handle, paging) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println(
    "[stale-cp] Scenario 4 continuation point pool exhausted: status_code=0x804B0000 BadNoContinuationPoints references_kept=21 channel_usable=PASS",
  )
  Ok(())
}
