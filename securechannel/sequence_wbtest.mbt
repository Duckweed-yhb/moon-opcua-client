///|
test "outbound sequence and request ids have independent counters" {
  let state = SequenceState::new()
  assert_eq(state.allocate_sequence(), 1L)
  assert_eq(state.allocate_sequence(), 2L)
  assert_eq(state.allocate_request_id(), 1L)
  assert_eq(state.allocate_sequence(), 3L)
  assert_eq(state.allocate_request_id(), 2L)
}

///|
test "inbound tracker accepts strict order and reports gaps" {
  let state = SequenceState::new()
  assert_eq(state.accept_inbound(41L), Ok(()))
  assert_eq(state.accept_inbound(42L), Ok(()))
  assert_eq(
    state.accept_inbound(44L),
    Err("securechannel: unexpected SequenceNumber, expected 43 but received 44"),
  )
  // A rejected value does not advance the baseline.
  assert_eq(state.accept_inbound(43L), Ok(()))
}

///|
test "sequence numbers wrap to one and reset with a new channel" {
  let state = SequenceState::new()
  state.set_outbound_sequence(0xFFFF_FFFFL).unwrap()
  assert_eq(state.allocate_sequence(), 0xFFFF_FFFFL)
  assert_eq(state.allocate_sequence(), 1L)
  ignore(state.allocate_request_id())
  ignore(state.accept_inbound(9L))
  state.reset()
  assert_eq(state.allocate_sequence(), 1L)
  assert_eq(state.allocate_request_id(), 1L)
  assert_eq(state.accept_inbound(100L), Ok(()))
}
