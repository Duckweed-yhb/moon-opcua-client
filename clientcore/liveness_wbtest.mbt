///|
fn make_liveness(
  keepalive_ms : Int64,
  max_attempts : Int32,
) -> SubscriptionLiveness {
  let tracker = NotificationTracker::new(7L, keepalive_ms).unwrap()
  let policy = ReconnectPolicy::new(max_attempts, 100L, 400L, 2.0).unwrap()
  let planner = ReconnectPlanner::new(policy)
  let liveness = SubscriptionLiveness::new(tracker, planner)
  liveness.recovered(0L)
  liveness
}

///|
test "healthy inside the idle window records no failure" {
  let liveness = make_liveness(500L, 3)
  match liveness.poll(300L) {
    LivenessOutcome::Healthy => assert_true(liveness.can_issue_request())
    _ => abort("expected healthy")
  }
  assert_eq(liveness.attempts_used(), 0)
}

///|
test "first keepalive expiry schedules a retry" {
  let liveness = make_liveness(500L, 3)
  match liveness.poll(501L) {
    LivenessOutcome::ReconnectScheduled(backoff) => assert_eq(backoff, 100L)
    _ => abort("expected a scheduled retry")
  }
  assert_eq(liveness.phase(), ReconnectPhase::WaitingRetry)
  assert_eq(liveness.attempts_used(), 1)
  assert_true(!liveness.can_issue_request())
}

///|
test "second expiry while waiting records another failure and grows backoff" {
  let liveness = make_liveness(500L, 3)
  ignore(liveness.poll(501L))
  match liveness.poll(900L) {
    LivenessOutcome::ReconnectScheduled(backoff) => assert_eq(backoff, 200L)
    _ => abort("expected a second scheduled retry")
  }
  assert_eq(liveness.attempts_used(), 2)
  assert_eq(liveness.phase(), ReconnectPhase::WaitingRetry)
}

///|
test "expiry beyond the retry budget exhausts the supervisor" {
  let liveness = make_liveness(500L, 2)
  ignore(liveness.poll(501L))
  ignore(liveness.poll(900L))
  match liveness.poll(1300L) {
    LivenessOutcome::ReconnectExhausted(reason) =>
      assert_eq(reason, "clientcore: keepalive idle timeout")
    _ => abort("expected exhausted")
  }
  assert_eq(liveness.phase(), ReconnectPhase::Exhausted)
  assert_true(!liveness.can_issue_request())
}

///|
test "cancelled planner reports cancelled on expiry" {
  let liveness = make_liveness(500L, 3)
  liveness.cancel("application shutting down")
  match liveness.poll(501L) {
    LivenessOutcome::ReconnectCancelled(reason) =>
      assert_eq(reason, "clientcore: keepalive idle timeout")
    _ => abort("expected cancelled")
  }
  assert_eq(liveness.phase(), ReconnectPhase::Cancelled)
}

///|
test "recovered resets the retry budget and admits requests" {
  let liveness = make_liveness(500L, 2)
  ignore(liveness.poll(501L))
  liveness.recovered(600L)
  assert_eq(liveness.phase(), ReconnectPhase::Connected)
  assert_eq(liveness.attempts_used(), 0)
  assert_true(liveness.can_issue_request())
  match liveness.poll(1200L) {
    LivenessOutcome::ReconnectScheduled(backoff) => assert_eq(backoff, 100L)
    _ => abort("expected a fresh retry budget")
  }
}
