///|
/// Subscription notification tracking, independent of the socket and clock.
///
/// The Native host supplies a monotonic millisecond clock; this module only
/// records sequence numbers, activity timestamps, and deadlines so the same
/// rules can be exercised on every backend. UInt32 sequence-number wrap-around
/// is out of scope for this milestone.

///|
/// Outcome of accepting one Publish notification sequence number.
#derive(Eq, Debug)
pub enum NotifyOutcome {
  /// First notification, or the expected next sequence number.
  Accepted
  /// Equal to the last delivered sequence number; a repeated Publish, drop it.
  Duplicate
  /// Below the last delivered sequence number; stale/out-of-order, reject it.
  Stale(Int64)
  /// Ahead of the last delivered number; `SkippedAhead(n)` reports how many
  /// sequence numbers were missed before this one.
  SkippedAhead(Int64)
}

///|
/// Per-subscription sequence and liveness tracker.
pub struct NotificationTracker {
  subscription_id : Int64
  last_sequence : Array[Int64?]
  last_activity_at : Array[Int64]
  keepalive_timeout_ms : Array[Int64]
  publish_deadline_ms : Array[Int64?]
}

///|
/// Validate and build a tracker for one subscription. `keepalive_timeout_ms`
/// is the idle window after which an unanswered KeepAlive gap counts as a
/// dead subscription; it must be non-negative.
pub fn NotificationTracker::new(
  subscription_id : Int64,
  keepalive_timeout_ms : Int64,
) -> Result[NotificationTracker, String] {
  if subscription_id < 0L {
    return Err("clientcore: subscription id cannot be negative")
  }
  if keepalive_timeout_ms < 0L {
    return Err("clientcore: keepalive timeout cannot be negative")
  }
  Ok({
    subscription_id,
    last_sequence: [None],
    last_activity_at: [0L],
    keepalive_timeout_ms: [keepalive_timeout_ms],
    publish_deadline_ms: [None],
  })
}

///|
/// Subscription id this tracker belongs to.
pub fn NotificationTracker::subscription_id(
  self : NotificationTracker,
) -> Int64 {
  self.subscription_id
}

///|
/// Last delivered sequence number, if any notification has arrived.
pub fn NotificationTracker::last_sequence(self : NotificationTracker) -> Int64? {
  self.last_sequence[0]
}

///|
/// Record one Publish notification sequence number and touch the activity
/// timestamp. A repeated number is a duplicate, a lower number is stale, and a
/// higher number reports the missed gap before advancing.
pub fn NotificationTracker::record(
  self : NotificationTracker,
  sequence : Int64,
  now : Int64,
) -> Result[NotifyOutcome, String] {
  if sequence < 0L {
    return Err("clientcore: notification sequence number cannot be negative")
  }
  self.last_activity_at[0] = now
  match self.last_sequence[0] {
    None => {
      self.last_sequence[0] = Some(sequence)
      Ok(NotifyOutcome::Accepted)
    }
    Some(last) =>
      if sequence == last {
        Ok(NotifyOutcome::Duplicate)
      } else if sequence < last {
        Ok(NotifyOutcome::Stale(last))
      } else if sequence == last + 1L {
        self.last_sequence[0] = Some(sequence)
        Ok(NotifyOutcome::Accepted)
      } else {
        let missed = sequence - last - 1L
        self.last_sequence[0] = Some(sequence)
        Ok(NotifyOutcome::SkippedAhead(missed))
      }
  }
}

///|
/// Touch activity for an empty KeepAlive Publish that carries no DataChange.
pub fn NotificationTracker::touch_activity(
  self : NotificationTracker,
  now : Int64,
) -> Unit {
  self.last_activity_at[0] = now
}

///|
/// Arm the outstanding Publish deadline from the request `timeout_hint_ms`.
pub fn NotificationTracker::arm_publish(
  self : NotificationTracker,
  now : Int64,
  timeout_hint_ms : Int64,
) -> Result[Unit, String] {
  if timeout_hint_ms < 0L {
    return Err("clientcore: publish timeout hint cannot be negative")
  }
  self.publish_deadline_ms[0] = Some(now + timeout_hint_ms)
  Ok(())
}

///|
/// Whether the outstanding Publish has passed its deadline. A missing deadline
/// is not timed out.
pub fn NotificationTracker::publish_timed_out(
  self : NotificationTracker,
  now : Int64,
) -> Bool {
  match self.publish_deadline_ms[0] {
    None => false
    Some(deadline) => now >= deadline
  }
}

///|
/// Clear the outstanding Publish deadline after a response arrives.
pub fn NotificationTracker::clear_publish_deadline(
  self : NotificationTracker,
) -> Unit {
  self.publish_deadline_ms[0] = None
}

///|
/// Whether no activity (DataChange or KeepAlive) arrived within the KeepAlive
/// idle window.
pub fn NotificationTracker::keepalive_expired(
  self : NotificationTracker,
  now : Int64,
) -> Bool {
  now - self.last_activity_at[0] > self.keepalive_timeout_ms[0]
}

///|
test "first notification is accepted and sequence advances" {
  let tracker = NotificationTracker::new(7L, 1_000L).unwrap()
  assert_eq(tracker.record(1L, 0L).unwrap(), NotifyOutcome::Accepted)
  assert_eq(tracker.last_sequence(), Some(1L))
  assert_eq(tracker.record(2L, 10L).unwrap(), NotifyOutcome::Accepted)
}

///|
test "repeated sequence number is deduplicated" {
  let tracker = NotificationTracker::new(7L, 1_000L).unwrap()
  ignore(tracker.record(4L, 0L))
  assert_eq(tracker.record(4L, 10L).unwrap(), NotifyOutcome::Duplicate)
  assert_eq(tracker.last_sequence(), Some(4L))
}

///|
test "sequence jump reports the missed gap" {
  let tracker = NotificationTracker::new(7L, 1_000L).unwrap()
  ignore(tracker.record(1L, 0L))
  match tracker.record(5L, 10L).unwrap() {
    NotifyOutcome::SkippedAhead(missed) => assert_eq(missed, 3L)
    _ => abort("expected a skipped-ahead gap")
  }
  assert_eq(tracker.last_sequence(), Some(5L))
}

///|
test "lower sequence number is stale" {
  let tracker = NotificationTracker::new(7L, 1_000L).unwrap()
  ignore(tracker.record(9L, 0L))
  match tracker.record(3L, 10L).unwrap() {
    NotifyOutcome::Stale(last) => assert_eq(last, 9L)
    _ => abort("expected a stale notification")
  }
  assert_eq(tracker.last_sequence(), Some(9L))
}

///|
test "publish deadline fires only after the timeout hint" {
  let tracker = NotificationTracker::new(7L, 1_000L).unwrap()
  tracker.arm_publish(0L, 100L).unwrap()
  assert_true(!tracker.publish_timed_out(50L))
  assert_true(tracker.publish_timed_out(100L))
  tracker.clear_publish_deadline()
  assert_true(!tracker.publish_timed_out(100L))
}

///|
test "keepalive expires after the idle window" {
  let tracker = NotificationTracker::new(7L, 500L).unwrap()
  tracker.touch_activity(0L)
  assert_true(!tracker.keepalive_expired(500L))
  assert_true(tracker.keepalive_expired(501L))
}

///|
test "constructor rejects invalid subscription and timeout" {
  match NotificationTracker::new(-1L, 500L) {
    Err(e) => assert_eq(e, "clientcore: subscription id cannot be negative")
    Ok(_) => abort("expected negative subscription id to be rejected")
  }
  match NotificationTracker::new(7L, -1L) {
    Err(e) => assert_eq(e, "clientcore: keepalive timeout cannot be negative")
    Ok(_) => abort("expected negative timeout to be rejected")
  }
}
