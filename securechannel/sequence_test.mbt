///|
/// Inbound strict-order guard from the UA-TCP stub evidence
/// (docs/evidence/2026-12-15-inbound-sequence-guard/), kept as a unit test so
/// `moon test` fails if the rule regresses rather than only the native
/// `examples/live_stub_guard` probe.
test "inbound baseline is established by the first accepted sequence" {
  let state = @securechannel.SequenceState::new()
  assert_eq(state.accept_inbound(7L), Ok(()))
  // The baseline is 7 now, so the only acceptable next value is 8.
  assert_eq(
    state.accept_inbound(6L),
    Err("securechannel: unexpected SequenceNumber, expected 8 but received 6"),
  )
}

///|
test "skipped inbound sequence is rejected and the baseline does not move" {
  let state = @securechannel.SequenceState::new()
  assert_eq(state.accept_inbound(7L), Ok(()))
  // 9 skips over 8: rejected with the exact expected/received pair.
  assert_eq(
    state.accept_inbound(9L),
    Err("securechannel: unexpected SequenceNumber, expected 8 but received 9"),
  )
  // The baseline stayed at 7, so 8 is still accepted afterwards.
  assert_eq(state.accept_inbound(8L), Ok(()))
}

///|
test "replayed inbound sequence is rejected and the baseline does not move" {
  let state = @securechannel.SequenceState::new()
  assert_eq(state.accept_inbound(7L), Ok(()))
  assert_eq(state.accept_inbound(8L), Ok(()))
  // Replaying 7 after 8 was delivered: rejected, expected is 9.
  assert_eq(
    state.accept_inbound(7L),
    Err("securechannel: unexpected SequenceNumber, expected 9 but received 7"),
  )
  // The baseline stayed at 8, so 9 is still accepted afterwards.
  assert_eq(state.accept_inbound(9L), Ok(()))
}

///|
test "expected inbound value is accepted and advances the baseline" {
  let state = @securechannel.SequenceState::new()
  assert_eq(state.accept_inbound(41L), Ok(()))
  assert_eq(state.accept_inbound(42L), Ok(()))
  assert_eq(state.accept_inbound(43L), Ok(()))
  // Baseline has advanced to 43: 44 is the expected value, 45 is not.
  assert_eq(
    state.accept_inbound(45L),
    Err("securechannel: unexpected SequenceNumber, expected 44 but received 45"),
  )
  assert_eq(state.accept_inbound(44L), Ok(()))
}

///|
test "inbound sequence wraps from UInt32 max back to one, skipping zero" {
  let state = @securechannel.SequenceState::new()
  assert_eq(state.accept_inbound(0xFFFF_FFFEL), Ok(()))
  assert_eq(state.accept_inbound(0xFFFF_FFFFL), Ok(()))
  // Wrap rule: 0xFFFFFFFF is followed by 1, and 0 is never a legal value.
  assert_eq(state.accept_inbound(1L), Ok(()))
  assert_eq(
    state.accept_inbound(0L),
    Err("securechannel: SequenceNumber must be in 1..UInt32::MAX"),
  )
  assert_eq(
    state.accept_inbound(0xFFFF_FFFFL),
    Err(
      "securechannel: unexpected SequenceNumber, expected 2 but received 4294967295",
    ),
  )
  assert_eq(state.accept_inbound(2L), Ok(()))
}

///|
test "reset starts a new channel baseline" {
  let state = @securechannel.SequenceState::new()
  assert_eq(state.accept_inbound(9L), Ok(()))
  state.reset()
  // Outbound counters start over at 1 on the new channel.
  assert_eq(state.allocate_sequence(), 1L)
  assert_eq(state.allocate_request_id(), 1L)
  // The first inbound value on the new channel establishes a fresh baseline.
  assert_eq(state.accept_inbound(100L), Ok(()))
  assert_eq(
    state.accept_inbound(5L),
    Err("securechannel: unexpected SequenceNumber, expected 101 but received 5"),
  )
}

///|
test "rejected inbound sequences are counted and reset clears the counter" {
  let state = @securechannel.SequenceState::new()
  assert_eq(state.rejected_inbound_count(), 0L)
  assert_eq(state.accept_inbound(7L), Ok(()))
  assert_eq(state.rejected_inbound_count(), 0L)
  assert_eq(
    state.accept_inbound(9L),
    Err("securechannel: unexpected SequenceNumber, expected 8 but received 9"),
  )
  assert_eq(state.rejected_inbound_count(), 1L)
  assert_eq(state.accept_inbound(8L), Ok(()))
  assert_eq(state.rejected_inbound_count(), 1L)
  // Duplicate/backwards and out-of-range values are dropped and counted too.
  assert_eq(
    state.accept_inbound(8L),
    Err("securechannel: unexpected SequenceNumber, expected 9 but received 8"),
  )
  assert_eq(
    state.accept_inbound(0L),
    Err("securechannel: SequenceNumber must be in 1..UInt32::MAX"),
  )
  assert_eq(state.rejected_inbound_count(), 3L)
  state.reset()
  assert_eq(state.rejected_inbound_count(), 0L)
}
