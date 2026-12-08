///| Tracks Secure Conversation sequence numbers and client request ids.

///|
/// SequenceNumber and RequestId are both UInt32 fields but have different
/// roles. SequenceNumber orders chunks on one channel; RequestId correlates a
/// logical request with its response and remains the same across its chunks.
pub struct SequenceState {
  next_outbound_sequence : Array[Int64]
  last_inbound_sequence : Array[Int64?]
  next_request_id : Array[Int64]
}

///|
/// Create channel-local counters. Zero is skipped during rollover.
pub fn SequenceState::new() -> SequenceState {
  {
    next_outbound_sequence: [1L],
    last_inbound_sequence: [None],
    next_request_id: [1L],
  }
}

///|
/// Allocate the SequenceNumber for one outbound chunk.
pub fn SequenceState::allocate_sequence(self : SequenceState) -> Int64 {
  let value = self.next_outbound_sequence[0]
  self.next_outbound_sequence[0] = increment_u32_nonzero(value)
  value
}

///|
/// Allocate one RequestId for a logical service request.
pub fn SequenceState::allocate_request_id(self : SequenceState) -> Int64 {
  let value = self.next_request_id[0]
  self.next_request_id[0] = increment_u32_nonzero(value)
  value
}

///|
/// Validate strict inbound ordering. The first observed value establishes the
/// baseline because a peer may renew a channel without starting at one.
pub fn SequenceState::accept_inbound(
  self : SequenceState,
  sequence_number : Int64,
) -> Result[Unit, String] {
  if sequence_number < 1L || sequence_number > 0xFFFF_FFFFL {
    return Err("securechannel: SequenceNumber must be in 1..UInt32::MAX")
  }
  match self.last_inbound_sequence[0] {
    None => {
      self.last_inbound_sequence[0] = Some(sequence_number)
      Ok(())
    }
    Some(last) => {
      let expected = increment_u32_nonzero(last)
      if sequence_number != expected {
        Err(
          "securechannel: unexpected SequenceNumber, expected " +
          expected.to_string() +
          " but received " +
          sequence_number.to_string(),
        )
      } else {
        self.last_inbound_sequence[0] = Some(sequence_number)
        Ok(())
      }
    }
  }
}

///|
/// Reset counters when opening a new channel. Old channel sequence state must
/// never be carried into a reconnect.
pub fn SequenceState::reset(self : SequenceState) -> Unit {
  self.next_outbound_sequence[0] = 1L
  self.last_inbound_sequence[0] = None
  self.next_request_id[0] = 1L
}

///|
/// Test hook and deterministic restore point for rollover behavior.
pub fn SequenceState::set_outbound_sequence(
  self : SequenceState,
  value : Int64,
) -> Result[Unit, String] {
  if value < 1L || value > 0xFFFF_FFFFL {
    return Err("securechannel: outbound SequenceNumber is outside UInt32")
  }
  self.next_outbound_sequence[0] = value
  Ok(())
}

///|
fn increment_u32_nonzero(value : Int64) -> Int64 {
  if value == 0xFFFF_FFFFL {
    1L
  } else {
    value + 1L
  }
}

///|
/// Next UInt32 SequenceNumber after `value`, wrapping `0xFFFFFFFF` back to
/// one (zero is skipped), matching the outbound allocator. The reassembler
/// uses the same rule so its continuity check agrees with the send side.
pub fn next_u32_nonzero(value : Int64) -> Int64 {
  increment_u32_nonzero(value)
}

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
