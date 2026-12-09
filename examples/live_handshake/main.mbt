///|
/// Connect to a real OPC UA server and negotiate UA-TCP plus a SecurityPolicy
/// None SecureChannel. This is intentionally a narrow diagnostic executable;
/// the next live example continues with Session activation and Read.
fn run(args : Array[String]) -> Result[Unit, String] {
  let host = if args.length() > 1 { args[1] } else { "127.0.0.1" }
  let port = if args.length() > 2 {
    @string.parse_int(args[2]) catch {
      _ => return Err("port must be an integer")
    }
  } else {
    4840
  }
  let endpoint = if args.length() > 3 {
    args[3]
  } else {
    "opc.tcp://" + host + ":" + port.to_string()
  }
  let connection = match @transport.connect(host, port) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let handshake = @clientcore.ClientHandshake::new(endpoint)
  let result = perform_handshake(connection, handshake)
  connection.close()
  result
}

///|
fn perform_handshake(
  connection : @transport.TcpConnection,
  handshake : @clientcore.ClientHandshake,
) -> Result[Unit, String] {
  let hello = match handshake.start() {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match connection.write_frame(hello) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Connected: HEL sent")
  let acknowledge = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match handshake.accept_transport_response(acknowledge) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("Transport acknowledged: ACK received")
  let header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    1L,
    10_000L,
  ).unwrap()
  let request = @services.OpenSecureChannelRequest::issue_none(header, 600_000L).unwrap()
  let open = match handshake.open_channel(request) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match connection.write_frame(open) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("SecureChannel requested: SecurityPolicy None")
  let response_frame = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let response = match handshake.accept_open_response(response_frame) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  println(
    "SecureChannel opened: channel_id=" +
    response.security_token.channel_id.to_string() +
    ", token_id=" +
    response.security_token.token_id.to_string(),
  )
  Ok(())
}

///|
fn main {
  match run(@env.args()) {
    Err(reason) => {
      println("live handshake failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
