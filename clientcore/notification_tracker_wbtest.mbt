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
