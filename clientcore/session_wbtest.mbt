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
    response_header: {
      timestamp: 0L,
      request_handle: 2L,
      service_result: 0L,
      string_table: [],
    },
    server_nonce: [3, 4],
    results: [],
    diagnostics: [],
  })
  .unwrap()
  assert_eq(session.phase(), SessionPhase::Active)
  let close = session.begin_close(3L, 5000L, true).unwrap()
  assert_true(close.delete_subscriptions)
  session
  .accept_close({
    response_header: {
      timestamp: 0L,
      request_handle: 3L,
      service_result: 0L,
      string_table: [],
    },
  })
  .unwrap()
  assert_eq(session.phase(), SessionPhase::Closed)
}

///|
test "Session forwards an injected UA DateTime into every request header" {
  let stamp = @services.ua_datetime_from_unix_millis(1_796_817_600_000L)
  let session = ClientSession::new()
  session.begin_create().unwrap()
  session
  .accept_created(@uabinary.numeric_node_id(1, 100L).unwrap(), [1, 2])
  .unwrap()
  let activate = session
    .begin_activation(2L, 5000L, "anonymous", timestamp=stamp)
    .unwrap()
  assert_eq(activate.request_header.timestamp, stamp)
  session
  .accept_activation({
    response_header: {
      timestamp: 0L,
      request_handle: 2L,
      service_result: 0L,
      string_table: [],
    },
    server_nonce: [3, 4],
    results: [],
    diagnostics: [],
  })
  .unwrap()
  let header = session
    .active_request_header(3L, 5000L, timestamp=stamp)
    .unwrap()
  assert_eq(header.timestamp, stamp)
  let close = session.begin_close(4L, 5000L, true, timestamp=stamp).unwrap()
  assert_eq(close.request_header.timestamp, stamp)
}

///|
test "Session echoes the anonymous PolicyId the server advertised" {
  let session = ClientSession::new()
  assert_eq(session.anonymous_policy_id(), None)
  assert_eq(session.anonymous_policy_or("anonymous"), "anonymous")
  session.begin_create().unwrap()
  session
  .accept_create_response({
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
    session_id: @uabinary.numeric_node_id(1, 40L).unwrap(),
    authentication_token: @uabinary.numeric_node_id(1, 41L).unwrap(),
    revised_session_timeout: 60_000.0,
    server_nonce: [7, 8],
    max_request_message_size: 1_048_576L,
    anonymous_policy_id: Some("open62541-anonymous-policy"),
  })
  .unwrap()
  assert_eq(
    session.anonymous_policy_or("anonymous"),
    "open62541-anonymous-policy",
  )
  let activate = session
    .begin_activation(2L, 5000L, session.anonymous_policy_or("anonymous"))
    .unwrap()
  assert_eq(activate.policy_id, "open62541-anonymous-policy")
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
        string_table: [],
      },
      server_nonce: [],
      results: [],
      diagnostics: [],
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
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
    session_id,
    authentication_token: token,
    revised_session_timeout: 60_000.0,
    server_nonce: [7, 8],
    max_request_message_size: 1_048_576L,
    anonymous_policy_id: None,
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
        string_table: [],
      },
      session_id,
      authentication_token: token,
      revised_session_timeout: 60_000.0,
      server_nonce: [],
      max_request_message_size: 1_048_576L,
      anonymous_policy_id: None,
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
        string_table: [],
      },
      server_nonce: [],
      results: [],
      diagnostics: [],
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
    response_header: {
      timestamp: 0L,
      request_handle: 7L,
      service_result: 0L,
      string_table: [],
    },
    server_nonce: [],
    results: [],
    diagnostics: [],
  })
  .unwrap()
  ignore(session.begin_close(9L, 1000L, true).unwrap())
  assert_eq(
    session.accept_close({
      response_header: {
        timestamp: 0L,
        request_handle: 10L,
        service_result: 0L,
        string_table: [],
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

///|
test "Session re-activates an Active Session on a new SecureChannel with the same token" {
  let session = ClientSession::new()
  session.begin_create().unwrap()
  let authentication_token = @uabinary.numeric_node_id(1, 100L).unwrap()
  session.accept_created(authentication_token, [1, 2]).unwrap()
  let first = session.begin_activation(2L, 5000L, "anonymous").unwrap()
  assert_eq(first.request_header.authentication_token, authentication_token)
  session
  .accept_activation({
    response_header: {
      timestamp: 0L,
      request_handle: 2L,
      service_result: 0L,
      string_table: [],
    },
    server_nonce: [3, 4],
    results: [],
    diagnostics: [],
  })
  .unwrap()
  let reactivate = session.begin_reactivation(5L, 5000L, "anonymous").unwrap()
  assert_eq(
    reactivate.request_header.authentication_token,
    authentication_token,
  )
  assert_eq(reactivate.request_header.request_handle, 5L)
  assert_eq(session.phase(), SessionPhase::ActivatePending)
  session
  .accept_activation({
    response_header: {
      timestamp: 0L,
      request_handle: 5L,
      service_result: 0L,
      string_table: [],
    },
    server_nonce: [7, 8],
    results: [],
    diagnostics: [],
  })
  .unwrap()
  assert_eq(session.phase(), SessionPhase::Active)
  let fresh = ClientSession::new()
  match fresh.begin_reactivation(6L, 5000L, "anonymous") {
    Err(_) => ()
    Ok(_) => assert_true(false)
  }
  // After a failed re-activation the caller resets and creates a new Session.
  session.reset()
  assert_eq(session.phase(), SessionPhase::NoSession)
  session.begin_create_with_handle(9L).unwrap()
  assert_eq(session.phase(), SessionPhase::CreatePending)
}
