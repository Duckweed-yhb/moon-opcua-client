///|
/// Render the tracker outcome so a black-box test can assert the concrete
/// variant and its payload (the enum constructors themselves are read-only
/// outside the package).
fn outcome_name(outcome : @clientcore.NotifyOutcome) -> String {
  match outcome {
    @clientcore.NotifyOutcome::Accepted => "Accepted"
    @clientcore.NotifyOutcome::Duplicate => "Duplicate"
    @clientcore.NotifyOutcome::Stale(last) => "Stale(" + last.to_string() + ")"
    @clientcore.NotifyOutcome::SkippedAhead(missed) =>
      "SkippedAhead(" + missed.to_string() + ")"
  }
}

///|
/// The four notification-sequence states from the UA-TCP stub evidence
/// (docs/evidence/2026-12-15-notification-sequence/), asserted on the exact
/// enum value and on whether the delivered-sequence watermark moves.
test "accepted state advances the delivered sequence" {
  let tracker = @clientcore.NotificationTracker::new(78L, 3_000L).unwrap()
  assert_eq(tracker.last_sequence(), None)
  assert_eq(outcome_name(tracker.record(5L, 0L).unwrap()), "Accepted")
  assert_eq(tracker.last_sequence(), Some(5L))
}

///|
test "duplicate state keeps the delivered sequence" {
  let tracker = @clientcore.NotificationTracker::new(78L, 3_000L).unwrap()
  ignore(tracker.record(5L, 0L))
  assert_eq(outcome_name(tracker.record(5L, 10L).unwrap()), "Duplicate")
  assert_eq(tracker.last_sequence(), Some(5L))
}

///|
test "stale state reports the current watermark and does not move it" {
  let tracker = @clientcore.NotificationTracker::new(78L, 3_000L).unwrap()
  ignore(tracker.record(5L, 0L))
  assert_eq(outcome_name(tracker.record(4L, 10L).unwrap()), "Stale(5)")
  assert_eq(tracker.last_sequence(), Some(5L))
}

///|
test "skipped-ahead state reports the missed count and advances the watermark" {
  let tracker = @clientcore.NotificationTracker::new(78L, 3_000L).unwrap()
  ignore(tracker.record(5L, 0L))
  assert_eq(outcome_name(tracker.record(8L, 10L).unwrap()), "SkippedAhead(2)")
  assert_eq(tracker.last_sequence(), Some(8L))
  // The next in-order value is accepted again.
  assert_eq(outcome_name(tracker.record(9L, 20L).unwrap()), "Accepted")
  assert_eq(tracker.last_sequence(), Some(9L))
}
