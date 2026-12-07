///|
/// Native TCP byte transport. The FFI layout is adapted from the author's
/// moon-mqtt transport and deliberately contains no MQTT-specific semantics.
#borrow(host, status)
extern "C" fn tcp_connect_timeout_ffi(
  host : String,
  port : Int32,
  timeout_ms : Int32,
  status : FixedArray[Int32],
) -> Int64 = "opcua_tcp_connect_timeout"

///|
#borrow(data)
extern "C" fn tcp_write_ffi(fd : Int64, data : String) -> Int32 = "opcua_tcp_write"

///|
extern "C" fn tcp_sleep_ffi(ms : Int32) -> Unit = "opcua_tcp_sleep"

///|
extern "C" fn tcp_now_ffi() -> Int64 = "opcua_tcp_now_ms"

///|
#borrow(status)
extern "C" fn tcp_read_ffi(
  fd : Int64,
  max : Int32,
  status : FixedArray[Int32],
) -> String = "opcua_tcp_read"

///|
extern "C" fn tcp_close_ffi(fd : Int64) -> Unit = "opcua_tcp_close"

///|
extern "C" fn tcp_set_recv_timeout_ffi(fd : Int64, ms : Int32) -> Int32 = "opcua_tcp_set_recv_timeout"

///|
pub struct TcpConnection {
  fd : Int64
  host : String
  port : Int32
  framer : @uatcp.Framer
  pending : Array[Array[Int32]]
  closed : Array[Bool]
}

///|
/// Connect with the default 10 s connect deadline.
pub fn connect(host : String, port : Int32) -> Result[TcpConnection, String] {
  connect_with_timeout(host, port, 10_000)
}

///|
/// Connect to a native OPC UA TCP endpoint with an explicit connect deadline.
/// A timeout returns a distinct error instead of blocking forever.
pub fn connect_with_timeout(
  host : String,
  port : Int32,
  timeout_ms : Int32,
) -> Result[TcpConnection, String] {
  if host.length() == 0 {
    return Err("transport: host cannot be empty")
  }
  if port < 1 || port > 65535 {
    return Err("transport: port must be in 1..65535")
  }
  if timeout_ms < 0 {
    return Err("transport: connect timeout must be non-negative")
  }
  let status : FixedArray[Int32] = [0]
  let fd = tcp_connect_timeout_ffi(host, port, timeout_ms, status)
  if fd < 0L {
    if status[0] == -3 {
      return Err(
        "transport: TCP connect timed out for " + host + ":" + port.to_string(),
      )
    }
    return Err(
      "transport: TCP connect failed for " + host + ":" + port.to_string(),
    )
  }
  Ok({
    fd,
    host,
    port,
    framer: @uatcp.Framer::new(16_777_216, 33_554_432).unwrap(),
    pending: [],
    closed: [false],
  })
}

///|
/// Suspend the Native host for the given backoff delay. Socket-free callers
/// must not depend on this on JS/Wasm backends.
pub fn sleep_ms(ms : Int32) -> Unit {
  if ms > 0 {
    tcp_sleep_ffi(ms)
  }
}

///|
/// Monotonic-ish millisecond clock for Native deadline and KeepAlive checks.
/// Socket-free callers must inject their own clock on JS/Wasm backends.
pub fn now_ms() -> Int64 {
  tcp_now_ffi()
}

///|
/// Write one complete UA-TCP frame.
pub fn TcpConnection::write_frame(
  self : TcpConnection,
  frame : Array[Int32],
) -> Result[Unit, String] {
  if self.closed[0] {
    return Err("transport: connection is closed")
  }
  let header = match @uatcp.decode_header(frame) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if header.message_size != frame.length().to_int64() {
    return Err("transport: frame length does not match UA-TCP header")
  }
  for index, byte in frame {
    if byte < 0 || byte > 255 {
      return Err("transport: byte out of range at index " + index.to_string())
    }
  }
  let written = tcp_write_ffi(self.fd, bytes_to_latin1(frame))
  if written < 0 {
    return Err("transport: TCP write failed")
  }
  if written != frame.length() {
    return Err(
      "transport: short TCP write " +
      written.to_string() +
      "/" +
      frame.length().to_string(),
    )
  }
  Ok(())
}

///|
/// Read exactly one complete UA-TCP frame, retaining additional frames that
/// arrived in the same TCP read for the next call.
pub fn TcpConnection::read_frame(
  self : TcpConnection,
) -> Result[Array[Int32], String] {
  if self.closed[0] {
    return Err("transport: connection is closed")
  }
  if self.pending.length() > 0 {
    return Ok(self.pending.remove(0))
  }
  while true {
    let status : FixedArray[Int32] = [0]
    let chunk = tcp_read_ffi(self.fd, 65_535, status)
    if chunk.length() == 0 {
      if status[0] == 0 {
        if self.framer.buffered_bytes() > 0 {
          return Err("transport: peer closed mid-frame")
        }
        return Err("transport: TCP peer closed the connection")
      }
      if status[0] == -2 {
        return Err("transport: receive buffer allocation failed")
      }
      if status[0] == -3 {
        return Err("transport: receive timed out")
      }
      return Err("transport: TCP read failed")
    }
    let bytes : Array[Int32] = []
    for c in chunk {
      bytes.push(c.to_int())
    }
    let frames = match self.framer.feed(bytes) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if frames.length() > 0 {
      for i in 1..<frames.length() {
        self.pending.push(frames[i])
      }
      return Ok(frames[0])
    }
  }
  abort("unreachable")
}

///|
/// Close the underlying socket. Repeated calls are harmless.
pub fn TcpConnection::close(self : TcpConnection) -> Unit {
  if !self.closed[0] {
    tcp_close_ffi(self.fd)
    self.closed[0] = true
  }
}

///|
/// Apply a per-socket receive deadline in milliseconds. A non-positive value
/// restores the default 10 s wait. Used to bind a service `timeout_hint` to
/// the real socket read instead of leaving it as an encoded header only.
pub fn TcpConnection::set_receive_timeout(
  self : TcpConnection,
  timeout_ms : Int32,
) -> Result[Unit, String] {
  if timeout_ms < 0 {
    return Err("transport: receive timeout cannot be negative")
  }
  if tcp_set_recv_timeout_ffi(self.fd, timeout_ms) != 0 {
    return Err("transport: failed to set receive timeout")
  }
  Ok(())
}

///|
fn bytes_to_latin1(bytes : Array[Int32]) -> String {
  let chars : Array[Char] = []
  for byte in bytes {
    chars.push(byte.to_char().unwrap())
  }
  String::from_array(chars.exact_view())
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
