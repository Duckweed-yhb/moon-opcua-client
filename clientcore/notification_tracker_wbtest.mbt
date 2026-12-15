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

///|
test "arm_publish rejects a negative timeout hint with exact error" {
  let tracker = NotificationTracker::new(7L, 1_000L).unwrap()
  assert_eq(
    tracker.arm_publish(10L, -1L),
    Err("clientcore: publish timeout hint cannot be negative"),
  )
  assert_true(!tracker.publish_timed_out(10_000L))
}

///|
test "re-arming and clearing the publish deadline governs timeout" {
  let tracker = NotificationTracker::new(7L, 1_000L).unwrap()
  tracker.arm_publish(0L, 300L).unwrap()
  assert_true(!tracker.publish_timed_out(299L))
  assert_true(tracker.publish_timed_out(300L))
  tracker.arm_publish(300L, 200L).unwrap()
  assert_true(!tracker.publish_timed_out(450L))
  assert_true(tracker.publish_timed_out(500L))
  tracker.clear_publish_deadline()
  assert_true(!tracker.publish_timed_out(999L))
}

///|
test "negative sequence is rejected without moving the high-water mark" {
  let tracker = NotificationTracker::new(7L, 1_000L).unwrap()
  ignore(tracker.record(2L, 0L))
  assert_eq(
    tracker.record(-1L, 5L),
    Err("clientcore: notification sequence number cannot be negative"),
  )
  assert_eq(tracker.last_sequence(), Some(2L))
}
