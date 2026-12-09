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
