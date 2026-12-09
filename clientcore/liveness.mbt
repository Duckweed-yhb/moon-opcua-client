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
