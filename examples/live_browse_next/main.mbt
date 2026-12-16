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
  if full_refs.length() != 20 {
    return Err(
      "browse-next: expected 20 full references, got " +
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
        for previous in page_cps {
          if same_bytes(previous, cp) {
            return Err(
              "browse-next: continuation point repeated from previous page",
            )
          }
        }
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
  if paginator.reference_count() != 20 {
    return Err(
      "browse-next: expected 20 paged references, got " +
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
fn same_bytes(a : Array[Int32], b : Array[Int32]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i in 0..<a.length() {
    if a[i] != b[i] {
      return false
    }
  }
  true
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
