///|
/// Socket edge-case probe driven by the Python stub harness.
///
/// argv: <mode> <host> <port>
///   connect-timeout : open with a short deadline against a non-routable peer;
///                     a timeout must surface as a distinct connect error.
///   handshake-close : connect, then read; the stub accepts and closes without
///                     replying. The read must map to a peer-close error.
///   half-frame      : connect, then read; the stub sends a truncated header
///                     and closes. The read must map to a mid-frame/truncation
///                     error rather than hanging.
fn run(mode : String, host : String, port : Int32) -> Result[Unit, String] {
  match mode {
    "connect-timeout" =>
      match @transport.connect_with_timeout(host, port, 300) {
        Err(e) => {
          println("EDGE connect-timeout: " + e)
          Ok(())
        }
        Ok(connection) => {
          connection.close()
          Err("connect-timeout: unexpected successful connection")
        }
      }
    "handshake-close" | "half-frame" => {
      let connection = match @transport.connect(host, port) {
        Err(e) => return Err("edge: initial connect failed: " + e)
        Ok(value) => value
      }
      match connection.read_frame() {
        Err(e) => {
          println("EDGE " + mode + ": " + e)
          connection.close()
          Ok(())
        }
        Ok(_) => {
          connection.close()
          Err(mode + ": unexpected frame from stub")
        }
      }
    }
    _ => Err("edge: unknown mode " + mode)
  }
}

///|
fn main {
  let args = @env.args()
  if args.length() < 4 {
    println("usage: live_socket_edge <mode> <host> <port>")
    @env.exit(1)
  }
  let port = @string.parse_int(args[3]) catch {
    _ => {
      println("edge: invalid port")
      @env.exit(1)
    }
  }
  match run(args[1], args[2], port) {
    Err(reason) => {
      println("live socket edge failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
