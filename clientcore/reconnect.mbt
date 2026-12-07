///|
/// Outcome of recording a connection failure against the retry policy.
#derive(Eq, Debug)
pub enum RetryDecision {
  /// Retry after the given backoff delay in milliseconds.
  Retry(Int64)
  /// Retry budget exhausted; the caller must not schedule another attempt.
  Exhausted(String)
  /// Reconnect was cancelled by the application; no further retries.
  Cancelled(String)
}

///|
/// Observable phase of the reconnect supervisor.
#derive(Eq, Debug)
pub enum ReconnectPhase {
  Idle
  Connected
  WaitingRetry
  Exhausted
  Cancelled
}

///|
/// Reconnection limits and exponential backoff tuning.
#derive(Eq, Debug)
pub(all) struct ReconnectPolicy {
  max_attempts : Int32
  initial_backoff_ms : Int64
  max_backoff_ms : Int64
  backoff_factor : Double
}

///|
/// Transport-independent retry supervisor. It only records outcomes and
/// schedules delays; socket I/O, clocks, and session rebuild stay with the
/// Native host.
pub struct ReconnectPlanner {
  policy : ReconnectPolicy
  phase : Array[ReconnectPhase]
  attempts_used : Array[Int32]
  backoff_ms : Array[Int64]
  last_error : Array[String?]
  cancelled : Array[Bool]
}

///|
/// Validate and build a retry policy.
pub fn ReconnectPolicy::new(
  max_attempts : Int32,
  initial_backoff_ms : Int64,
  max_backoff_ms : Int64,
  backoff_factor : Double,
) -> Result[ReconnectPolicy, String] {
  if max_attempts < 1 {
    return Err("clientcore: max reconnect attempts must be at least 1")
  }
  if initial_backoff_ms < 0L {
    return Err("clientcore: initial backoff cannot be negative")
  }
  if max_backoff_ms < initial_backoff_ms {
    return Err("clientcore: max backoff cannot be below initial backoff")
  }
  if !backoff_factor.is_finite() || backoff_factor < 1.0 {
    return Err("clientcore: backoff factor must be a finite number >= 1.0")
  }
  Ok({ max_attempts, initial_backoff_ms, max_backoff_ms, backoff_factor, })
}

///|
/// Create an idle planner for one connection outage lifecycle.
pub fn ReconnectPlanner::new(policy : ReconnectPolicy) -> ReconnectPlanner {
  {
    policy,
    phase: [ReconnectPhase::Idle],
    attempts_used: [0],
    backoff_ms: [0L],
    last_error: [None],
    cancelled: [false],
  }
}

///|
/// Current supervisor phase.
pub fn ReconnectPlanner::phase(self : ReconnectPlanner) -> ReconnectPhase {
  self.phase[0]
}

///|
/// Connection failures recorded so far in this outage cycle.
pub fn ReconnectPlanner::attempts_used(self : ReconnectPlanner) -> Int32 {
  self.attempts_used[0]
}

///|
/// Backoff delay scheduled for the current waiting retry, if any.
pub fn ReconnectPlanner::next_backoff_ms(self : ReconnectPlanner) -> Int64 {
  self.backoff_ms[0]
}

///|
/// Last terminal failure or cancellation reason, if any.
pub fn ReconnectPlanner::error(self : ReconnectPlanner) -> String? {
  self.last_error[0]
}

///|
/// Whether the application cancelled further reconnection.
pub fn ReconnectPlanner::is_cancelled(self : ReconnectPlanner) -> Bool {
  self.cancelled[0]
}

///|
/// Request admission rule: service calls are only admitted while the
/// supervisor reports an active connection. During WaitingRetry, Idle,
/// Exhausted, or Cancelled the caller must reject or queue the request
/// instead of issuing it on a dead channel.
pub fn ReconnectPlanner::can_issue_request(self : ReconnectPlanner) -> Bool {
  self.phase[0] == ReconnectPhase::Connected
}

///|
/// Mark the current connection as healthy. Per-outage attempt counters reset
/// so a later outage starts a fresh retry budget.
pub fn ReconnectPlanner::record_success(self : ReconnectPlanner) -> Unit {
  if self.cancelled[0] {
    self.phase[0] = ReconnectPhase::Cancelled
    return
  }
  self.attempts_used[0] = 0
  self.backoff_ms[0] = 0L
  self.last_error[0] = None
  self.phase[0] = ReconnectPhase::Connected
}

///|
/// Record one failed connection attempt and decide whether to retry.
pub fn ReconnectPlanner::record_failure(
  self : ReconnectPlanner,
  reason : String,
) -> RetryDecision {
  if self.cancelled[0] {
    self.phase[0] = ReconnectPhase::Cancelled
    self.last_error[0] = Some(reason)
    return RetryDecision::Cancelled(reason)
  }
  self.attempts_used[0] = self.attempts_used[0] + 1
  if self.attempts_used[0] > self.policy.max_attempts {
    self.phase[0] = ReconnectPhase::Exhausted
    self.last_error[0] = Some(reason)
    return RetryDecision::Exhausted(reason)
  }
  let previous = self.backoff_ms[0]
  let next = if self.attempts_used[0] == 1 {
    self.policy.initial_backoff_ms
  } else {
    let scaled = previous.to_double() * self.policy.backoff_factor
    if scaled > self.policy.max_backoff_ms.to_double() {
      self.policy.max_backoff_ms
    } else {
      scaled.to_int64()
    }
  }
  self.backoff_ms[0] = next
  self.last_error[0] = Some(reason)
  self.phase[0] = ReconnectPhase::WaitingRetry
  RetryDecision::Retry(next)
}

///|
/// Cancel any further reconnection. Already-issued terminal states are kept.
pub fn ReconnectPlanner::cancel(
  self : ReconnectPlanner,
  reason : String,
) -> Unit {
  self.cancelled[0] = true
  self.last_error[0] = Some(reason)
  if self.phase[0] != ReconnectPhase::Exhausted {
    self.phase[0] = ReconnectPhase::Cancelled
  }
}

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
