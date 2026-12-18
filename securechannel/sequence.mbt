///| Tracks Secure Conversation sequence numbers and client request ids.

///|
/// SequenceNumber and RequestId are both UInt32 fields but have different
/// roles. SequenceNumber orders chunks on one channel; RequestId correlates a
/// logical request with its response and remains the same across its chunks.
pub struct SequenceState {
  next_outbound_sequence : Array[Int64]
  last_inbound_sequence : Array[Int64?]
  next_request_id : Array[Int64]
  rejected_inbound : Array[Int64]
}

///|
/// Create channel-local counters. Zero is skipped during rollover.
pub fn SequenceState::new() -> SequenceState {
  {
    next_outbound_sequence: [1L],
    last_inbound_sequence: [None],
    next_request_id: [1L],
    rejected_inbound: [0L],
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
    self.rejected_inbound[0] = self.rejected_inbound[0] + 1L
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
        self.rejected_inbound[0] = self.rejected_inbound[0] + 1L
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
  self.rejected_inbound[0] = 0L
}

///|
/// Total inbound SequenceNumbers rejected on the current channel. A duplicate,
/// replayed, skipped or out-of-range value is dropped without advancing the
/// baseline and counted here, so a host can observe the guard through the API
/// instead of only reading log lines.
pub fn SequenceState::rejected_inbound_count(self : SequenceState) -> Int64 {
  self.rejected_inbound[0]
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
