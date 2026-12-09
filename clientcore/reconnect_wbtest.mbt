///|
test "reject invalid retry policy" {
  assert_eq(
    ReconnectPolicy::new(0, 100L, 1_000L, 2.0),
    Err("clientcore: max reconnect attempts must be at least 1"),
  )
  assert_eq(
    ReconnectPolicy::new(3, -1L, 1_000L, 2.0),
    Err("clientcore: initial backoff cannot be negative"),
  )
  assert_eq(
    ReconnectPolicy::new(3, 500L, 100L, 2.0),
    Err("clientcore: max backoff cannot be below initial backoff"),
  )
  assert_eq(
    ReconnectPolicy::new(3, 100L, 1_000L, 0.5),
    Err("clientcore: backoff factor must be a finite number >= 1.0"),
  )
}

///|
test "exponential backoff grows and caps at the max" {
  let policy = ReconnectPolicy::new(3, 100L, 400L, 2.0).unwrap()
  let planner = ReconnectPlanner::new(policy)
  match planner.record_failure("down") {
    RetryDecision::Retry(backoff) => assert_eq(backoff, 100L)
    _ => abort("expected first retry")
  }
  match planner.record_failure("still down") {
    RetryDecision::Retry(backoff) => assert_eq(backoff, 200L)
    _ => abort("expected second retry")
  }
  match planner.record_failure("still down") {
    RetryDecision::Retry(backoff) => assert_eq(backoff, 400L)
    _ => abort("expected capped retry")
  }
  assert_eq(planner.attempts_used(), 3)
  assert_eq(planner.phase(), ReconnectPhase::WaitingRetry)
}

///|
test "exceeding max attempts exhausts the retry budget" {
  let policy = ReconnectPolicy::new(2, 50L, 500L, 2.0).unwrap()
  let planner = ReconnectPlanner::new(policy)
  ignore(planner.record_failure("first"))
  ignore(planner.record_failure("second"))
  match planner.record_failure("third") {
    RetryDecision::Exhausted(reason) => assert_eq(reason, "third")
    _ => abort("expected exhausted decision")
  }
  assert_eq(planner.phase(), ReconnectPhase::Exhausted)
  assert_true(!planner.can_issue_request())
}

///|
test "cancellation stops further retries and rejects requests" {
  let policy = ReconnectPolicy::new(4, 50L, 500L, 2.0).unwrap()
  let planner = ReconnectPlanner::new(policy)
  planner.cancel("application shutting down")
  match planner.record_failure("dropped") {
    RetryDecision::Cancelled(reason) => assert_eq(reason, "dropped")
    _ => abort("expected cancelled decision")
  }
  assert_eq(planner.phase(), ReconnectPhase::Cancelled)
  assert_true(!planner.can_issue_request())
}

///|
test "success resets the attempt counter and admits requests" {
  let policy = ReconnectPolicy::new(2, 50L, 500L, 2.0).unwrap()
  let planner = ReconnectPlanner::new(policy)
  ignore(planner.record_failure("transient"))
  planner.record_success()
  assert_eq(planner.phase(), ReconnectPhase::Connected)
  assert_eq(planner.attempts_used(), 0)
  assert_true(planner.can_issue_request())
  match planner.record_failure("another outage") {
    RetryDecision::Retry(backoff) => assert_eq(backoff, 50L)
    _ => abort("expected fresh retry budget")
  }
}

///|
test "idle planner rejects service requests until connected" {
  let policy = ReconnectPolicy::new(2, 50L, 500L, 2.0).unwrap()
  let planner = ReconnectPlanner::new(policy)
  assert_true(!planner.can_issue_request())
}
