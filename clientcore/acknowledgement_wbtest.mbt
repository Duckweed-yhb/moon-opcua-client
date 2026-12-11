///|
test "received notifications become pending acknowledgements in order" {
  let ledger = AcknowledgementLedger::new(42L, 8).unwrap()
  assert_eq(ledger.record_received(3L), Ok(AcknowledgementOutcome::Recorded))
  assert_eq(ledger.record_received(1L), Ok(AcknowledgementOutcome::Recorded))
  assert_eq(ledger.pending_count(), 2)
  assert_true(ledger.has_pending())
  let acks = ledger.take_acknowledgements()
  assert_eq(acks.length(), 2)
  assert_eq(acks[0].subscription_id, 42L)
  assert_eq(acks[0].sequence_number, 1L)
  assert_eq(acks[1].sequence_number, 3L)
}

///|
test "a repeated notification is not queued twice" {
  let ledger = AcknowledgementLedger::new(42L, 8).unwrap()
  assert_eq(ledger.record_received(5L), Ok(AcknowledgementOutcome::Recorded))
  assert_eq(
    ledger.record_received(5L),
    Ok(AcknowledgementOutcome::AlreadyPending),
  )
  assert_eq(ledger.pending_count(), 1)
}

///|
test "Good results raise the confirmed high-water mark and clear pending" {
  let ledger = AcknowledgementLedger::new(42L, 8).unwrap()
  ignore(ledger.record_received(1L))
  ignore(ledger.record_received(2L))
  ledger.apply_results([0L, 0L]).unwrap()
  assert_eq(ledger.pending_count(), 0)
  assert_eq(ledger.acknowledged_through(), Some(2L))
  assert_false(ledger.has_pending())
}

///|
test "a confirmed sequence is never delivered again after a reconnect" {
  let ledger = AcknowledgementLedger::new(42L, 8).unwrap()
  ignore(ledger.record_received(1L))
  ledger.apply_results([0L]).unwrap()
  // The server retransmits 1 after the reconnect; it must not be re-delivered.
  assert_eq(
    ledger.record_received(1L),
    Ok(AcknowledgementOutcome::AlreadyAcknowledged),
  )
  assert_false(ledger.needs_delivery(1L))
  assert_true(ledger.needs_delivery(2L))
  assert_eq(ledger.pending_count(), 0)
}

///|
test "unconfirmed acknowledgements survive a reconnect and are resent" {
  let ledger = AcknowledgementLedger::new(42L, 8).unwrap()
  ignore(ledger.record_received(7L))
  // The channel broke before the server answered: the entry must stay pending.
  assert_eq(ledger.pending_count(), 1)
  let acks = ledger.take_acknowledgements()
  assert_eq(acks.length(), 1)
  assert_eq(acks[0].sequence_number, 7L)
  ledger.apply_results([0L]).unwrap()
  assert_eq(ledger.acknowledged_through(), Some(7L))
}

///|
test "Bad_SequenceNumberInvalid drops the entry without confirming it" {
  let ledger = AcknowledgementLedger::new(42L, 8).unwrap()
  ignore(ledger.record_received(4L))
  ledger.apply_results([0x8088_0000L]).unwrap()
  assert_eq(ledger.pending_count(), 0)
  assert_eq(ledger.acknowledged_through(), None)
}

///|
test "a transient status keeps the acknowledgement pending for retry" {
  let ledger = AcknowledgementLedger::new(42L, 8).unwrap()
  ignore(ledger.record_received(9L))
  ledger.apply_results([0x80A7_0000L]).unwrap()
  assert_eq(ledger.pending_count(), 1)
  assert_eq(ledger.take_acknowledgements()[0].sequence_number, 9L)
}

///|
test "the ledger rejects invalid construction and overruns" {
  match AcknowledgementLedger::new(-1L, 8) {
    Err(error) =>
      assert_eq(error, "clientcore: subscription id cannot be negative")
    Ok(_) => fail("expected a negative subscription id to be rejected")
  }
  match AcknowledgementLedger::new(1L, 0) {
    Err(error) =>
      assert_eq(error, "clientcore: acknowledgement window must be at least 1")
    Ok(_) => fail("expected a zero acknowledgement window to be rejected")
  }
  let ledger = AcknowledgementLedger::new(1L, 1).unwrap()
  ignore(ledger.record_received(1L))
  assert_eq(
    ledger.record_received(2L),
    Err("clientcore: acknowledgement window is full"),
  )
  assert_eq(
    ledger.apply_results([0L, 0L]),
    Err(
      "clientcore: acknowledgement result count 2 does not match pending count 1",
    ),
  )
  // An empty results array confirms nothing and keeps the entry pending.
  assert_eq(ledger.apply_results([]), Ok(()))
  assert_eq(ledger.pending_count(), 1)
  assert_eq(
    ledger.record_received(-1L),
    Err("clientcore: notification sequence number cannot be negative"),
  )
}
