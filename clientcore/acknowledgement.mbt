///|
/// Per-subscription Publish acknowledgement ledger, independent of the socket
/// and the clock.
///
/// OPC UA returns a subscription's notifications exactly once per sequence
/// number, but only after the client acknowledges them in a later Publish
/// request. Two rules follow, and this ledger implements both:
///
/// - every received sequence number stays pending until a Publish response
///   reports a per-acknowledgement result, so a reconnect can resend the same
///   acknowledgements on the new channel instead of losing them;
/// - a sequence number the server already confirmed is never handed to the
///   application a second time, even if the server retransmits it after a
///   reconnect.

///|
/// Outcome of recording one received notification sequence number.
#derive(Eq, Debug)
pub enum AcknowledgementOutcome {
  /// Not seen before; the next Publish request acknowledges it.
  Recorded
  /// Already received and still unconfirmed; do not deliver it again.
  AlreadyPending
  /// The server already confirmed this sequence number; do not deliver it.
  AlreadyAcknowledged
}

///|
/// The status code a server returns for an acknowledgement it no longer knows.
const BAD_SEQUENCE_NUMBER_INVALID : Int64 = 0x8088_0000L

///|
/// Acknowledgement state for one subscription.
pub struct AcknowledgementLedger {
  subscription_id : Int64
  /// Received but not yet confirmed sequence numbers, ascending.
  pending : Array[Array[Int64]]
  /// Highest sequence number the server confirmed, if any.
  acknowledged_through : Array[Int64?]
  max_pending : Array[Int32]
}

///|
/// Build a ledger for one subscription. `max_pending` bounds how many received
/// notifications may wait for confirmation; it must be at least 1.
pub fn AcknowledgementLedger::new(
  subscription_id : Int64,
  max_pending : Int32,
) -> Result[AcknowledgementLedger, String] {
  if subscription_id < 0L {
    return Err("clientcore: subscription id cannot be negative")
  }
  if max_pending < 1 {
    return Err("clientcore: acknowledgement window must be at least 1")
  }
  Ok({
    subscription_id,
    pending: [[]],
    acknowledged_through: [None],
    max_pending: [max_pending],
  })
}

///|
/// Subscription id this ledger belongs to.
pub fn AcknowledgementLedger::subscription_id(
  self : AcknowledgementLedger,
) -> Int64 {
  self.subscription_id
}

///|
/// Highest sequence number the server confirmed, if any.
pub fn AcknowledgementLedger::acknowledged_through(
  self : AcknowledgementLedger,
) -> Int64? {
  self.acknowledged_through[0]
}

///|
/// How many acknowledgements are still waiting for a server result.
pub fn AcknowledgementLedger::pending_count(
  self : AcknowledgementLedger,
) -> Int32 {
  self.pending[0].length()
}

///|
/// Whether the next Publish request has anything to acknowledge.
pub fn AcknowledgementLedger::has_pending(self : AcknowledgementLedger) -> Bool {
  self.pending[0].length() > 0
}

///|
/// Record one received notification sequence number. A sequence number the
/// server already confirmed, or one still pending, is reported instead of being
/// queued twice.
pub fn AcknowledgementLedger::record_received(
  self : AcknowledgementLedger,
  sequence : Int64,
) -> Result[AcknowledgementOutcome, String] {
  if sequence < 0L {
    return Err("clientcore: notification sequence number cannot be negative")
  }
  match self.acknowledged_through[0] {
    Some(confirmed) =>
      if sequence <= confirmed {
        return Ok(AcknowledgementOutcome::AlreadyAcknowledged)
      }
    None => ()
  }
  for entry in self.pending[0] {
    if entry == sequence {
      return Ok(AcknowledgementOutcome::AlreadyPending)
    }
  }
  if self.pending[0].length() >= self.max_pending[0] {
    return Err("clientcore: acknowledgement window is full")
  }
  self.pending[0].push(sequence)
  self.pending[0].sort()
  Ok(AcknowledgementOutcome::Recorded)
}

///|
/// The acknowledgements to put in the next Publish request, ascending. Entries
/// stay pending until `apply_results` confirms them, so a reconnect resends
/// them rather than dropping them.
pub fn AcknowledgementLedger::take_acknowledgements(
  self : AcknowledgementLedger,
) -> Array[@services.SubscriptionAcknowledgement] {
  let out : Array[@services.SubscriptionAcknowledgement] = []
  for sequence in self.pending[0] {
    out.push({
      subscription_id: self.subscription_id,
      sequence_number: sequence,
    })
  }
  out
}

///|
/// Apply the per-acknowledgement status codes a Publish response returned, in
/// the same order as `take_acknowledgements`. `Good` confirms the entry and
/// raises the confirmed high-water mark; `Bad_SequenceNumberInvalid` drops it
/// because the server no longer holds that notification; any other code leaves
/// it pending for the next Publish. An empty result array confirms nothing and
/// leaves every entry pending; `asyncua 1.1.8` answers a Publish that carries
/// acknowledgements with an empty results array.
pub fn AcknowledgementLedger::apply_results(
  self : AcknowledgementLedger,
  statuses : Array[Int64],
) -> Result[Unit, String] {
  if statuses.length() == 0 {
    return Ok(())
  }
  if statuses.length() != self.pending[0].length() {
    return Err(
      "clientcore: acknowledgement result count " +
      statuses.length().to_string() +
      " does not match pending count " +
      self.pending[0].length().to_string(),
    )
  }
  let remaining : Array[Int64] = []
  let mut confirmed : Int64? = self.acknowledged_through[0]
  for i, sequence in self.pending[0] {
    let status = statuses[i]
    if status == 0L {
      match confirmed {
        None => confirmed = Some(sequence)
        Some(previous) => if sequence > previous { confirmed = Some(sequence) }
      }
    } else if status == BAD_SEQUENCE_NUMBER_INVALID {
      ()
    } else {
      remaining.push(sequence)
    }
  }
  self.pending[0] = remaining
  self.acknowledged_through[0] = confirmed
  Ok(())
}

///|
/// Whether a notification with this sequence number must still be delivered to
/// the application. Used after a reconnect, when a server may retransmit a
/// notification whose acknowledgement it lost.
pub fn AcknowledgementLedger::needs_delivery(
  self : AcknowledgementLedger,
  sequence : Int64,
) -> Bool {
  match self.acknowledged_through[0] {
    Some(confirmed) => sequence > confirmed
    None => true
  }
}
