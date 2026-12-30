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
  priv anonymous_policy_id : Array[String?]
}

///|
pub fn ClientSession::new() -> ClientSession {
  {
    phase: [SessionPhase::NoSession],
    authentication_token: [None],
    server_nonce: [[]],
    expected_response_handle: [None],
    last_error: [None],
    anonymous_policy_id: [None],
  }
}

///|
/// PolicyId the server advertised for anonymous access, if any.
/// Pass it to begin_activation instead of assuming a fixed name.
pub fn ClientSession::anonymous_policy_id(self : ClientSession) -> String? {
  self.anonymous_policy_id[0]
}

///|
/// The advertised anonymous PolicyId, or `fallback` when the server sent none.
pub fn ClientSession::anonymous_policy_or(
  self : ClientSession,
  fallback : String,
) -> String {
  match self.anonymous_policy_id[0] {
    Some(id) => id
    None => fallback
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
  self.anonymous_policy_id[0] = response.anonymous_policy_id
  self.accept_created(response.authentication_token, response.server_nonce)
}

///|
/// Build an anonymous ActivateSession request using the installed token.
/// `timestamp` is a UA DateTime; the default 0 is only for offline fixtures,
/// because servers such as open62541 reject it with Bad_InvalidTimestamp.
/// This package stays clock-free, so live callers inject their own reading.
pub fn ClientSession::begin_activation(
  self : ClientSession,
  request_handle : Int64,
  timeout_hint : Int64,
  policy_id : String,
  timestamp~ : Int64 = 0L,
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
    timestamp,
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
/// Build an anonymous ActivateSession request for the Session that is already
/// Active on the lost SecureChannel (OPC 10000-4 §6.7: "The ActivateSession
/// assigns the new SecureChannel to the existing Session and allows the Client
/// to reuse the Session and Subscriptions in the Server"). The authentication
/// token is kept; only the expected RequestHandle and the phase change. If the
/// server answers a bad StatusCode the caller decides the next step, normally
/// `reset` followed by CreateSession + TransferSubscriptions.
pub fn ClientSession::begin_reactivation(
  self : ClientSession,
  request_handle : Int64,
  timeout_hint : Int64,
  policy_id : String,
  timestamp~ : Int64 = 0L,
) -> Result[@services.ActivateSessionRequest, String] {
  if self.phase[0] != SessionPhase::Active {
    return Err(
      "clientcore: ActivateSession re-activation requires an Active Session",
    )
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
    timestamp,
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
/// `timestamp` is a UA DateTime; see begin_activation for why 0 is unsafe live.
pub fn ClientSession::active_request_header(
  self : ClientSession,
  request_handle : Int64,
  timeout_hint : Int64,
  timestamp~ : Int64 = 0L,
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
    timestamp,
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
  timestamp~ : Int64 = 0L,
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
      timestamp,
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
