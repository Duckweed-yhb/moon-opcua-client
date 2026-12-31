///|
/// TranslateBrowsePathsToNodeIds live acceptance example.
///
/// Connects to the controlled asyncua 1.1.8 server (default 127.0.0.1:4840),
/// opens a SecureChannel/Session, and sends one TypeId 554 request with three
/// BrowsePaths in one message:
///   1. Objects (i=85) --Organizes--> Demo (ns) --HasComponent--> Temperature
///      resolves to the real node id ns=<ns>;s=Demo.Temperature.
///   2. Objects --Organizes--> NoSuchNode answers per-result Bad_NoMatch
///      (0x806F0000) with no targets.
///   3. An unknown starting node answers per-result Bad_NodeIdInvalid
///      (0x80330000) with no targets, which is the code asyncua 1.1.8 returns
///      for a missing starting node in this service.
fn run(host : String, port : Int32, ns_index : Int32) -> Result[Unit, String] {
  let endpoint = "opc.tcp://" + host + ":" + port.to_string()
  let connection = match @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("translate: TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]
  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("translate: establish failed: " + e)
    Ok(_) => ()
  }
  println("Connected: " + endpoint)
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
  let objects = @uabinary.numeric_node_id(0, 85L).unwrap()
  let organizes = @uabinary.numeric_node_id(0, 35L).unwrap()
  let has_component = @uabinary.numeric_node_id(0, 47L).unwrap()
  let demo_element : @services.RelativePathElement = {
    reference_type_id: organizes,
    is_inverse: false,
    include_subtypes: true,
    target_name: { namespace_index: ns_index, name: "Demo", },
  }
  let temperature_element : @services.RelativePathElement = {
    reference_type_id: has_component,
    is_inverse: false,
    include_subtypes: true,
    target_name: { namespace_index: 0, name: "Temperature", },
  }
  let success_path : @services.BrowsePath = {
    starting_node: objects,
    relative_path: { elements: [demo_element, temperature_element], },
  }
  let no_match_path : @services.BrowsePath = {
    starting_node: objects,
    relative_path: {
      elements: [
        {
          reference_type_id: organizes,
          is_inverse: false,
          include_subtypes: true,
          target_name: { namespace_index: ns_index, name: "NoSuchNode", },
        },
      ],
    },
  }
  let missing_start = @uabinary.string_node_id(ns_index, "Missing.Start").unwrap()
  let unknown_start_path : @services.BrowsePath = {
    starting_node: missing_start,
    relative_path: { elements: [demo_element], },
  }
  let request = match
    @services.TranslateBrowsePathsToNodeIdsRequest::new(header, [
      success_path, no_match_path, unknown_start_path,
    ]) {
    Err(e) => return Err("translate: request: " + e)
    Ok(value) => value
  }
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_translate_browse_paths_to_node_ids_request(request),
    ) {
    Err(e) => return Err("translate: transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match
    @services.decode_translate_browse_paths_to_node_ids_response(body, 0) {
    Err(e) => return Err("translate: decode: " + e)
    Ok(value) => value
  }
  if end != body.length() {
    return Err("translate: trailing TranslateBrowsePathsResponse bytes")
  }
  if response.response_header.service_result != 0L {
    return Err(
      "translate: service result failed: " +
      hex_fixed(response.response_header.service_result),
    )
  }
  println(
    "TRANSLATE_SERVICE_RESULT status=" +
    hex_fixed(response.response_header.service_result) +
    " PASS",
  )
  if response.results.length() != 3 {
    return Err(
      "translate: expected 3 BrowsePathResults, got " +
      response.results.length().to_string(),
    )
  }
  let success = response.results[0]
  if success.status_code != 0L || success.targets.length() != 1 {
    return Err(
      "translate: success path status=" +
      hex_fixed(success.status_code) +
      " targets=" +
      success.targets.length().to_string(),
    )
  }
  let target = success.targets[0]
  let expected_target = @uabinary.string_node_id(ns_index, "Demo.Temperature").unwrap()
  if target.target_id.node_id != expected_target {
    return Err(
      "translate: success target is " +
      format_node_id(target.target_id.node_id) +
      ", expected " +
      format_node_id(expected_target),
    )
  }
  if target.remaining_path_index != 0xFFFF_FFFFL {
    return Err(
      "translate: success remainingPathIndex is " +
      target.remaining_path_index.to_string(),
    )
  }
  println(
    "TRANSLATE_PATH_SUCCESS index=0 status=" +
    hex_fixed(success.status_code) +
    " targets=1 target=" +
    format_node_id(target.target_id.node_id) +
    " remaining=" +
    target.remaining_path_index.to_string() +
    " PASS",
  )
  let no_match = response.results[1]
  if no_match.status_code != 0x806F_0000L || !no_match.targets.is_empty() {
    return Err(
      "translate: missing target status=" +
      hex_fixed(no_match.status_code) +
      " targets=" +
      no_match.targets.length().to_string(),
    )
  }
  println(
    "TRANSLATE_PATH_NO_MATCH index=1 status=" +
    hex_fixed(no_match.status_code) +
    " targets=0 PASS",
  )
  let unknown_start = response.results[2]
  if unknown_start.status_code != 0x8033_0000L ||
    !unknown_start.targets.is_empty() {
    return Err(
      "translate: unknown starting node status=" +
      hex_fixed(unknown_start.status_code) +
      " targets=" +
      unknown_start.targets.length().to_string(),
    )
  }
  println(
    "TRANSLATE_PATH_UNKNOWN_START index=2 status=" +
    hex_fixed(unknown_start.status_code) +
    " targets=0 PASS",
  )
  close_session(connection, channel, session, handle)
  connection.close()
  println("Session closed")
  println("translate browse paths: PASS")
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
    "moon-opcua-client", endpoint, "moonbit-live-translate", 60_000.0, 16_777_216L,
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
    return Err("translate: trailing CreateSessionResponse bytes")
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
    return Err("translate: trailing ActivateSessionResponse bytes")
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
      _ => 4840
    }
  } else {
    4840
  }
  let ns_index : Int32 = if args.length() > 3 {
    @string.from_str(args[3]) catch {
      _ => 2
    }
  } else {
    2
  }
  match run(host, port, ns_index) {
    Err(reason) => {
      println("live translate browse paths failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
