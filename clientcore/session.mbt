///|
/// Observable phase of the transport-independent Session lifecycle.
#derive(Eq, Debug)
pub enum SessionPhase {
  NoSession
  CreatePending
  Created
  ActivatePending
  Active
  ClosePending
  Closed
  Failed
}

///|
/// Session orchestration state shared by future Native and browser transports.
pub struct ClientSession {
  phase : Array[SessionPhase]
  authentication_token : Array[@uabinary.NodeId?]
  server_nonce : Array[Array[Int32]]
  expected_response_handle : Array[Int64?]
  last_error : Array[String?]
}

///|
pub fn ClientSession::new() -> ClientSession {
  {
    phase: [SessionPhase::NoSession],
    authentication_token: [None],
    server_nonce: [[]],
    expected_response_handle: [None],
    last_error: [None],
  }
}

///|
pub fn ClientSession::phase(self : ClientSession) -> SessionPhase {
  self.phase[0]
}

///|
pub fn ClientSession::error(self : ClientSession) -> String? {
  self.last_error[0]
}

///|
/// Drop the current Session token and return to NoSession before rebuilding
/// a Session on a fresh SecureChannel after a reconnect. Old authentication
/// tokens are cleared so they cannot leak into the new Session.
pub fn ClientSession::reset(self : ClientSession) -> Unit {
  self.phase[0] = SessionPhase::NoSession
  self.authentication_token[0] = None
  self.server_nonce[0] = []
  self.expected_response_handle[0] = None
  self.last_error[0] = None
}

///|
/// Mark CreateSession as in flight. Encoding the request remains in services.
pub fn ClientSession::begin_create(
  self : ClientSession,
) -> Result[Unit, String] {
  if self.phase[0] != SessionPhase::NoSession {
    return Err("clientcore: CreateSession can only start without a Session")
  }
  self.phase[0] = SessionPhase::CreatePending
  self.expected_response_handle[0] = None
  Ok(())
}

///|
/// Mark CreateSession as in flight and retain its RequestHandle for response
/// correlation. The legacy `begin_create` remains available for callers that
/// construct the request elsewhere and therefore cannot provide the handle.
pub fn ClientSession::begin_create_with_handle(
  self : ClientSession,
  request_handle : Int64,
) -> Result[Unit, String] {
  if request_handle < 0L || request_handle > 0xFFFF_FFFFL {
    return Err("clientcore: CreateSession RequestHandle is outside UInt32")
  }
  match self.begin_create() {
    Err(e) => Err(e)
    Ok(_) => {
      self.expected_response_handle[0] = Some(request_handle)
      Ok(())
    }
  }
}

///|
/// Install the authentication token returned by CreateSession.
pub fn ClientSession::accept_created(
  self : ClientSession,
  authentication_token : @uabinary.NodeId,
  server_nonce : Array[Int32],
) -> Result[Unit, String] {
  if self.phase[0] != SessionPhase::CreatePending {
    return Err("clientcore: CreateSession response is not expected")
  }
  self.authentication_token[0] = Some(authentication_token)
  self.server_nonce[0] = server_nonce.copy()
  self.expected_response_handle[0] = None
  self.phase[0] = SessionPhase::Created
  Ok(())
}

///|
/// Validate and install a decoded CreateSessionResponse from the server.
pub fn ClientSession::accept_create_response(
  self : ClientSession,
  response : @services.CreateSessionResponse,
) -> Result[Unit, String] {
  if self.phase[0] != SessionPhase::CreatePending {
    return Err("clientcore: CreateSession response is not expected")
  }
  match self.validate_response_handle(response.response_header.request_handle) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  if response.response_header.service_result != 0L {
    return self.fail(
      "clientcore: CreateSession returned bad StatusCode " +
      response.response_header.service_result.to_string(),
    )
  }
  self.accept_created(response.authentication_token, response.server_nonce)
}

///|
/// Build an anonymous ActivateSession request using the installed token.
pub fn ClientSession::begin_activation(
  self : ClientSession,
  request_handle : Int64,
  timeout_hint : Int64,
  policy_id : String,
) -> Result[@services.ActivateSessionRequest, String] {
  if self.phase[0] != SessionPhase::Created {
    return Err("clientcore: ActivateSession can only start after CreateSession")
  }
  let authentication_token = match self.authentication_token[0] {
    None =>
      return self.fail_value(
        "clientcore: Session authentication token is missing",
      )
    Some(value) => value
  }
  let header : @services.RequestHeader = {
    authentication_token,
    timestamp: 0L,
    request_handle,
    return_diagnostics: 0L,
    audit_entry_id: "",
    timeout_hint,
  }
  let request = match
    @services.ActivateSessionRequest::anonymous(header, policy_id) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  self.expected_response_handle[0] = Some(request_handle)
  self.phase[0] = SessionPhase::ActivatePending
  Ok(request)
}

///|
/// Validate activation status and install the renewed server nonce.
pub fn ClientSession::accept_activation(
  self : ClientSession,
  response : @services.ActivateSessionResponse,
) -> Result[Unit, String] {
  if self.phase[0] != SessionPhase::ActivatePending {
    return Err("clientcore: ActivateSession response is not expected")
  }
  match self.validate_response_handle(response.response_header.request_handle) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  if response.response_header.service_result != 0L {
    return self.fail(
      "clientcore: ActivateSession returned bad StatusCode " +
      response.response_header.service_result.to_string(),
    )
  }
  for result in response.results {
    if result != 0L {
      return self.fail(
        "clientcore: client certificate validation failed with StatusCode " +
        result.to_string(),
      )
    }
  }
  self.server_nonce[0] = response.server_nonce.copy()
  self.expected_response_handle[0] = None
  self.phase[0] = SessionPhase::Active
  Ok(())
}

///|
/// Build a common RequestHeader for services issued by the active Session.
pub fn ClientSession::active_request_header(
  self : ClientSession,
  request_handle : Int64,
  timeout_hint : Int64,
) -> Result[@services.RequestHeader, String] {
  if self.phase[0] != SessionPhase::Active {
    return Err("clientcore: service request requires an active Session")
  }
  let authentication_token = match self.authentication_token[0] {
    None => return Err("clientcore: Session authentication token is missing")
    Some(value) => value
  }
  Ok({
    authentication_token,
    timestamp: 0L,
    request_handle,
    return_diagnostics: 0L,
    audit_entry_id: "",
    timeout_hint,
  })
}

///|
/// Build CloseSession with the active Session authentication token.
pub fn ClientSession::begin_close(
  self : ClientSession,
  request_handle : Int64,
  timeout_hint : Int64,
  delete_subscriptions : Bool,
) -> Result[@services.CloseSessionRequest, String] {
  if self.phase[0] != SessionPhase::Active {
    return Err("clientcore: CloseSession requires an active Session")
  }
  let authentication_token = match self.authentication_token[0] {
    None =>
      return self.fail_value(
        "clientcore: Session authentication token is missing",
      )
    Some(value) => value
  }
  self.phase[0] = SessionPhase::ClosePending
  self.expected_response_handle[0] = Some(request_handle)
  Ok({
    request_header: {
      authentication_token,
      timestamp: 0L,
      request_handle,
      return_diagnostics: 0L,
      audit_entry_id: "",
      timeout_hint,
    },
    delete_subscriptions,
  })
}

///|
pub fn ClientSession::accept_close(
  self : ClientSession,
  response : @services.CloseSessionResponse,
) -> Result[Unit, String] {
  if self.phase[0] != SessionPhase::ClosePending {
    return Err("clientcore: CloseSession response is not expected")
  }
  match self.validate_response_handle(response.response_header.request_handle) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  if response.response_header.service_result != 0L {
    return self.fail(
      "clientcore: CloseSession returned bad StatusCode " +
      response.response_header.service_result.to_string(),
    )
  }
  self.authentication_token[0] = None
  self.server_nonce[0] = []
  self.expected_response_handle[0] = None
  self.phase[0] = SessionPhase::Closed
  Ok(())
}

///|
fn ClientSession::validate_response_handle(
  self : ClientSession,
  actual : Int64,
) -> Result[Unit, String] {
  match self.expected_response_handle[0] {
    None => Ok(())
    Some(expected) =>
      if actual == expected {
        Ok(())
      } else {
        self.fail(
          "clientcore: response RequestHandle mismatch: expected " +
          expected.to_string() +
          ", got " +
          actual.to_string(),
        )
      }
  }
}

///|
fn ClientSession::fail(
  self : ClientSession,
  reason : String,
) -> Result[Unit, String] {
  self.phase[0] = SessionPhase::Failed
  self.last_error[0] = Some(reason)
  Err(reason)
}

///|
fn[T] ClientSession::fail_value(
  self : ClientSession,
  reason : String,
) -> Result[T, String] {
  self.phase[0] = SessionPhase::Failed
  self.last_error[0] = Some(reason)
  Err(reason)
}

///|
test "Session lifecycle reaches Active and closes cleanly" {
  let session = ClientSession::new()
  session.begin_create().unwrap()
  let authentication_token = @uabinary.numeric_node_id(1, 100L).unwrap()
  session.accept_created(authentication_token, [1, 2]).unwrap()
  let activate = session.begin_activation(2L, 5000L, "anonymous").unwrap()
  assert_eq(activate.request_header.request_handle, 2L)
  session
  .accept_activation({
    response_header: { timestamp: 0L, request_handle: 2L, service_result: 0L, },
    server_nonce: [3, 4],
    results: [],
  })
  .unwrap()
  assert_eq(session.phase(), SessionPhase::Active)
  let close = session.begin_close(3L, 5000L, true).unwrap()
  assert_true(close.delete_subscriptions)
  session
  .accept_close({
    response_header: { timestamp: 0L, request_handle: 3L, service_result: 0L, },
  })
  .unwrap()
  assert_eq(session.phase(), SessionPhase::Closed)
}

///|
test "Session lifecycle rejects invalid order and bad activation" {
  let session = ClientSession::new()
  assert_eq(
    session.begin_activation(1L, 1000L, "anonymous"),
    Err("clientcore: ActivateSession can only start after CreateSession"),
  )
  session.begin_create().unwrap()
  let token = @uabinary.numeric_node_id(1, 1L).unwrap()
  session.accept_created(token, []).unwrap()
  ignore(session.begin_activation(1L, 1000L, "anonymous"))
  assert_eq(
    session.accept_activation({
      response_header: {
        timestamp: 0L,
        request_handle: 1L,
        service_result: 0x8025_0000L,
      },
      server_nonce: [],
      results: [],
    }),
    Err("clientcore: ActivateSession returned bad StatusCode 2149908480"),
  )
  assert_eq(session.phase(), SessionPhase::Failed)
}

///|
test "Session lifecycle consumes a decoded CreateSession response" {
  let session = ClientSession::new()
  session.begin_create().unwrap()
  let session_id = @uabinary.numeric_node_id(1, 40L).unwrap()
  let token = @uabinary.numeric_node_id(1, 41L).unwrap()
  session
  .accept_create_response({
    response_header: { timestamp: 0L, request_handle: 1L, service_result: 0L, },
    session_id,
    authentication_token: token,
    revised_session_timeout: 60_000.0,
    server_nonce: [7, 8],
    max_request_message_size: 1_048_576L,
  })
  .unwrap()
  assert_eq(session.phase(), SessionPhase::Created)
  ignore(session.begin_activation(2L, 5000L, "anonymous").unwrap())
}

///|
test "Session lifecycle rejects a mismatched CreateSession RequestHandle" {
  let session = ClientSession::new()
  session.begin_create_with_handle(41L).unwrap()
  let session_id = @uabinary.numeric_node_id(1, 40L).unwrap()
  let token = @uabinary.numeric_node_id(1, 41L).unwrap()
  assert_eq(
    session.accept_create_response({
      response_header: {
        timestamp: 0L,
        request_handle: 42L,
        service_result: 0L,
      },
      session_id,
      authentication_token: token,
      revised_session_timeout: 60_000.0,
      server_nonce: [],
      max_request_message_size: 1_048_576L,
    }),
    Err("clientcore: response RequestHandle mismatch: expected 41, got 42"),
  )
  assert_eq(session.phase(), SessionPhase::Failed)
}

///|
test "Session lifecycle rejects a mismatched activation RequestHandle" {
  let session = ClientSession::new()
  session.begin_create().unwrap()
  let token = @uabinary.numeric_node_id(1, 1L).unwrap()
  session.accept_created(token, []).unwrap()
  ignore(session.begin_activation(7L, 1000L, "anonymous").unwrap())
  assert_eq(
    session.accept_activation({
      response_header: {
        timestamp: 0L,
        request_handle: 8L,
        service_result: 0L,
      },
      server_nonce: [],
      results: [],
    }),
    Err("clientcore: response RequestHandle mismatch: expected 7, got 8"),
  )
  assert_eq(session.phase(), SessionPhase::Failed)
}

///|
test "Session lifecycle rejects a mismatched CloseSession RequestHandle" {
  let session = ClientSession::new()
  session.begin_create().unwrap()
  let token = @uabinary.numeric_node_id(1, 1L).unwrap()
  session.accept_created(token, []).unwrap()
  ignore(session.begin_activation(7L, 1000L, "anonymous").unwrap())
  session
  .accept_activation({
    response_header: { timestamp: 0L, request_handle: 7L, service_result: 0L, },
    server_nonce: [],
    results: [],
  })
  .unwrap()
  ignore(session.begin_close(9L, 1000L, true).unwrap())
  assert_eq(
    session.accept_close({
      response_header: {
        timestamp: 0L,
        request_handle: 10L,
        service_result: 0L,
      },
    }),
    Err("clientcore: response RequestHandle mismatch: expected 9, got 10"),
  )
  assert_eq(session.phase(), SessionPhase::Failed)
}

///|
test "strict CreateSession RequestHandle rejects values outside UInt32" {
  let session = ClientSession::new()
  assert_eq(
    session.begin_create_with_handle(-1L),
    Err("clientcore: CreateSession RequestHandle is outside UInt32"),
  )
  assert_eq(
    session.begin_create_with_handle(0x1_0000_0000L),
    Err("clientcore: CreateSession RequestHandle is outside UInt32"),
  )
  assert_eq(session.phase(), SessionPhase::NoSession)
}
