///|
fn connect_error(host : String, port : Int32) -> String {
  match connect(host, port) {
    Err(e) => e
    Ok(connection) => {
      connection.close()
      "unexpected connection success"
    }
  }
}

///|
fn connect_timeout_error(
  host : String,
  port : Int32,
  timeout_ms : Int32,
) -> String {
  match connect_with_timeout(host, port, timeout_ms) {
    Err(e) => e
    Ok(connection) => {
      connection.close()
      "unexpected connection success"
    }
  }
}

///|
/// Test-only loopback listener. Declared here rather than in the library so the
/// release build never references it; it lives in `tcp_stub.c` behind the
/// package's native stub.
#borrow(port)
extern "C" fn test_listen_ffi(port : FixedArray[Int32]) -> Int64 = "opcua_test_listen"

///|
extern "C" fn test_accept_ffi(listener : Int64, timeout_ms : Int32) -> Int64 = "opcua_test_accept"

///|
/// One accepted loopback pair: the listener, the peer socket, and the client
/// connection. Every socket-level case below runs against the real operating
/// system stack on 127.0.0.1, not a scripting harness.
fn loopback_pair() -> Result[(Int64, Int64, TcpConnection), String] {
  let port : FixedArray[Int32] = [0]
  let listener = test_listen_ffi(port)
  if listener < 0L {
    return Err("test: failed to listen on the loopback interface")
  }
  let client = match connect_with_timeout("127.0.0.1", port[0], 2_000) {
    Err(e) => {
      tcp_close_ffi(listener)
      return Err(e)
    }
    Ok(value) => value
  }
  let server = test_accept_ffi(listener, 2_000)
  if server < 0L {
    client.close()
    tcp_close_ffi(listener)
    return Err("test: failed to accept the loopback connection")
  }
  Ok((listener, server, client))
}

///|
test "socket receive timeout is mapped to a distinct error" {
  let (listener, server, client) = loopback_pair().unwrap()
  client.set_receive_timeout(200).unwrap()
  let result = client.read_frame()
  assert_eq(result, Err("transport: receive timed out"))
  tcp_close_ffi(server)
  client.close()
  tcp_close_ffi(listener)
}

///|
test "peer close before any byte is a distinct error" {
  let (listener, server, client) = loopback_pair().unwrap()
  tcp_close_ffi(server)
  let result = client.read_frame()
  assert_eq(result, Err("transport: TCP peer closed the connection"))
  client.close()
  tcp_close_ffi(listener)
}

///|
test "peer close inside a frame reports a truncated frame" {
  let (listener, server, client) = loopback_pair().unwrap()
  // A complete MSG/Final header announcing 100 bytes, then only 20 body bytes,
  // then a graceful close: the framer must report the truncation, not a clean
  // end of stream.
  let partial : Array[Int32] = [0x4D, 0x53, 0x47, 0x46, 100, 0, 0, 0]
  for _ in 0..<20 {
    partial.push(0x00)
  }
  assert_eq(tcp_write_ffi(server, bytes_to_latin1(partial)), partial.length())
  tcp_close_ffi(server)
  let result = client.read_frame()
  assert_eq(result, Err("transport: peer closed mid-frame"))
  client.close()
  tcp_close_ffi(listener)
}

///|
test "connection validates endpoint before entering the FFI" {
  assert_eq(connect_error("", 4840), "transport: host cannot be empty")
  assert_eq(
    connect_error("localhost", 0),
    "transport: port must be in 1..65535",
  )
  assert_eq(
    connect_error("localhost", 65536),
    "transport: port must be in 1..65535",
  )
  assert_eq(
    connect_timeout_error("localhost", 4840, -1),
    "transport: connect timeout must be non-negative",
  )
}
