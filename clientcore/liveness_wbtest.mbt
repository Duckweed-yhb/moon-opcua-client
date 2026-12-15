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

///|
test "pure silent keepalive gap schedules retry only after the idle window" {
  let liveness = make_liveness(500L, 3)
  match liveness.poll(500L) {
    LivenessOutcome::Healthy => assert_true(liveness.can_issue_request())
    _ => abort("expected healthy at the exact idle window")
  }
  match liveness.poll(501L) {
    LivenessOutcome::ReconnectScheduled(backoff) => assert_eq(backoff, 100L)
    _ => abort("expected one scheduled retry after the idle window")
  }
  assert_eq(liveness.error(), Some("clientcore: keepalive idle timeout"))
  assert_eq(liveness.phase(), ReconnectPhase::WaitingRetry)
}

///|
test "empty keepalive activity keeps the idle window healthy" {
  let liveness = make_liveness(500L, 3)
  liveness.note_activity(400L)
  match liveness.poll(900L) {
    LivenessOutcome::Healthy => assert_true(liveness.can_issue_request())
    _ => abort("expected an empty KeepAlive response to refresh activity")
  }
  match liveness.poll(901L) {
    LivenessOutcome::ReconnectScheduled(backoff) => assert_eq(backoff, 100L)
    _ => abort("expected expiry one millisecond after the window")
  }
}

///|
test "notifications refresh activity and negative sequences are rejected" {
  let liveness = make_liveness(500L, 3)
  assert_eq(liveness.record_notification(1L, 300L), Ok(NotifyOutcome::Accepted))
  assert_eq(
    liveness.record_notification(-1L, 400L),
    Err("clientcore: notification sequence number cannot be negative"),
  )
  match liveness.poll(800L) {
    LivenessOutcome::Healthy => assert_true(liveness.can_issue_request())
    _ => abort("expected the accepted notification to refresh activity")
  }
}

///|
test "exhaustion is terminal with the exact keepalive reason" {
  let liveness = make_liveness(300L, 2)
  ignore(liveness.poll(301L))
  match liveness.poll(500L) {
    LivenessOutcome::ReconnectScheduled(backoff) => assert_eq(backoff, 200L)
    _ => abort("expected the second retry to grow the backoff")
  }
  match liveness.poll(800L) {
    LivenessOutcome::ReconnectExhausted(reason) =>
      assert_eq(reason, "clientcore: keepalive idle timeout")
    _ => abort("expected exhaustion on the third failure")
  }
  assert_eq(liveness.phase(), ReconnectPhase::Exhausted)
  assert_eq(liveness.attempts_used(), 3)
  assert_eq(liveness.error(), Some("clientcore: keepalive idle timeout"))
  assert_true(!liveness.can_issue_request())
  match liveness.poll(1000L) {
    LivenessOutcome::ReconnectExhausted(reason) =>
      assert_eq(reason, "clientcore: keepalive idle timeout")
    _ => abort("expected exhaustion to stay terminal")
  }
}

///|
test "cancellation before expiry returns the cancelled terminal state" {
  let liveness = make_liveness(300L, 3)
  liveness.cancel("application shutting down")
  assert_eq(liveness.phase(), ReconnectPhase::Cancelled)
  assert_eq(liveness.error(), Some("application shutting down"))
  assert_true(!liveness.can_issue_request())
  match liveness.poll(301L) {
    LivenessOutcome::ReconnectCancelled(reason) =>
      assert_eq(reason, "clientcore: keepalive idle timeout")
    _ => abort("expected cancellation on expiry")
  }
  assert_eq(liveness.phase(), ReconnectPhase::Cancelled)
}

///|
test "recovered after expiry resets the budget and refreshes activity" {
  let liveness = make_liveness(500L, 2)
  ignore(liveness.poll(501L))
  liveness.recovered(600L)
  assert_eq(liveness.phase(), ReconnectPhase::Connected)
  assert_eq(liveness.attempts_used(), 0)
  assert_eq(liveness.next_backoff_ms(), 0L)
  assert_eq(liveness.error(), None)
  match liveness.poll(1100L) {
    LivenessOutcome::Healthy => assert_true(liveness.can_issue_request())
    _ => abort("expected recovered to refresh the activity timestamp")
  }
  match liveness.poll(1101L) {
    LivenessOutcome::ReconnectScheduled(backoff) => assert_eq(backoff, 100L)
    _ => abort("expected a fresh retry budget after recovery")
  }
}

///|
test "backoff caps at the maximum while the retry budget remains" {
  let liveness = make_liveness(100L, 5)
  ignore(liveness.poll(101L))
  ignore(liveness.poll(300L))
  ignore(liveness.poll(700L))
  ignore(liveness.poll(1200L))
  match liveness.poll(1700L) {
    LivenessOutcome::ReconnectScheduled(backoff) => assert_eq(backoff, 400L)
    _ => abort("expected the fifth failure to keep the capped backoff")
  }
  assert_eq(liveness.attempts_used(), 5)
  assert_eq(liveness.next_backoff_ms(), 400L)
  match liveness.poll(2200L) {
    LivenessOutcome::ReconnectExhausted(reason) =>
      assert_eq(reason, "clientcore: keepalive idle timeout")
    _ => abort("expected exhaustion after the fifth retry")
  }
}

///|
test "successive notifications keep the supervisor connected" {
  let liveness = make_liveness(500L, 3)
  assert_eq(liveness.record_notification(1L, 200L), Ok(NotifyOutcome::Accepted))
  match liveness.poll(700L) {
    LivenessOutcome::Healthy => assert_true(liveness.can_issue_request())
    _ => abort("expected the first notification to keep the link healthy")
  }
  assert_eq(liveness.record_notification(2L, 701L), Ok(NotifyOutcome::Accepted))
  match liveness.poll(1201L) {
    LivenessOutcome::Healthy => assert_true(liveness.can_issue_request())
    _ => abort("expected the second notification to keep the link healthy")
  }
  match liveness.poll(1202L) {
    LivenessOutcome::ReconnectScheduled(backoff) => assert_eq(backoff, 100L)
    _ => abort("expected expiry after the last notification window")
  }
}
