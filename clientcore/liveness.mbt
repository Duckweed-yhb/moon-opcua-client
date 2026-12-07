///|
/// KeepAlive liveness bound to the reconnect supervisor.
///
/// This module ties one subscription's activity tracker to the connection
/// `ReconnectPlanner`. It stays transport-independent: the host supplies the
/// monotonic clock and performs the actual reconnect, while here we only
/// decide whether an idle gap counts as a failure and how the retry budget
/// moves.

///|
/// Outcome of one liveness poll against the reconnect supervisor.
#derive(Eq, Debug)
pub enum LivenessOutcome {
  /// No KeepAlive gap within the idle window; the connection stays active.
  Healthy
  /// KeepAlive idle timeout recorded; retry scheduled after the backoff delay.
  ReconnectScheduled(Int64)
  /// Retry budget exhausted; the caller must not schedule another attempt.
  ReconnectExhausted(String)
  /// Reconnect cancelled by the application; no further retries.
  ReconnectCancelled(String)
}

///|
/// Binds one subscription's activity tracker to the connection reconnect
/// planner.
pub struct SubscriptionLiveness {
  tracker : NotificationTracker
  planner : ReconnectPlanner
}

///|
/// Build a liveness supervisor from an existing tracker and planner.
pub fn SubscriptionLiveness::new(
  tracker : NotificationTracker,
  planner : ReconnectPlanner,
) -> SubscriptionLiveness {
  { tracker, planner, }
}

///|
/// Record one notification sequence and touch the activity timestamp.
pub fn SubscriptionLiveness::record_notification(
  self : SubscriptionLiveness,
  sequence : Int64,
  now : Int64,
) -> Result[NotifyOutcome, String] {
  self.tracker.record(sequence, now)
}

///|
/// Touch activity for an empty KeepAlive Publish that carries no DataChange.
pub fn SubscriptionLiveness::note_activity(
  self : SubscriptionLiveness,
  now : Int64,
) -> Unit {
  self.tracker.touch_activity(now)
}

///|
/// Poll the idle window. When the KeepAlive gap has expired, record one
/// failure against the planner and map its retry decision to a liveness
/// outcome. A second expiry while waiting for retry records another failure
/// and advances the retry budget; once exhausted it stays terminal.
pub fn SubscriptionLiveness::poll(
  self : SubscriptionLiveness,
  now : Int64,
) -> LivenessOutcome {
  if !self.tracker.keepalive_expired(now) {
    return LivenessOutcome::Healthy
  }
  match self.planner.record_failure("clientcore: keepalive idle timeout") {
    RetryDecision::Retry(backoff) =>
      LivenessOutcome::ReconnectScheduled(backoff)
    RetryDecision::Exhausted(reason) =>
      LivenessOutcome::ReconnectExhausted(reason)
    RetryDecision::Cancelled(reason) =>
      LivenessOutcome::ReconnectCancelled(reason)
  }
}

///|
/// Mark the connection healthy after a successful reconnect; reset the retry
/// budget and refresh the activity timestamp.
pub fn SubscriptionLiveness::recovered(
  self : SubscriptionLiveness,
  now : Int64,
) -> Unit {
  self.planner.record_success()
  self.tracker.touch_activity(now)
}

///|
/// Cancel any further reconnection.
pub fn SubscriptionLiveness::cancel(
  self : SubscriptionLiveness,
  reason : String,
) -> Unit {
  self.planner.cancel(reason)
}

///|
/// Current supervisor phase.
pub fn SubscriptionLiveness::phase(
  self : SubscriptionLiveness,
) -> ReconnectPhase {
  self.planner.phase()
}

///|
/// Connection failures recorded so far in this outage cycle.
pub fn SubscriptionLiveness::attempts_used(
  self : SubscriptionLiveness,
) -> Int32 {
  self.planner.attempts_used()
}

///|
/// Whether service calls are admitted on the active connection.
pub fn SubscriptionLiveness::can_issue_request(
  self : SubscriptionLiveness,
) -> Bool {
  self.planner.can_issue_request()
}

///|
/// Last terminal failure or cancellation reason, if any.
pub fn SubscriptionLiveness::error(self : SubscriptionLiveness) -> String? {
  self.planner.error()
}

///|
/// Backoff delay scheduled for the current waiting retry, if any.
pub fn SubscriptionLiveness::next_backoff_ms(
  self : SubscriptionLiveness,
) -> Int64 {
  self.planner.next_backoff_ms()
}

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
