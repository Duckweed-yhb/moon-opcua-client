///|
/// OPC 10000-4 §6.7 "Re-establishing connections" acceptance example.
///
/// The example runs against the controlled asyncua 1.1.8 server with the
/// `OPCUA_RECOVERY_FIXTURE=1` + `OPCUA_REPUBLISH_ERRORS=1` fixtures and walks
/// the two branches of §6.7 with real Subscriptions:
///
/// Phase 1: CreateSession → ActivateSession → CreateSubscription →
///   CreateMonitoredItems → write → Publish (sequence 1). A second write and a
///   Publish that is written but never read leave sequence 2 in the server's
///   retransmission queue; the TCP connection is then closed without
///   CloseSession (link loss).
///
/// Phase 2 (the Session survived): a new TCP connection + SecureChannel calls
///   ActivateSession with the existing Session token - "The ActivateSession
///   assigns the new SecureChannel to the existing Session and allows the
///   Client to reuse the Session and Subscriptions in the Server". The Client
///   then calls Republish in a loop starting at the next expected sequence
///   number (2) until the Server returns Bad_MessageNotAvailable (0x807B0000),
///   and Publish resumes on the same Subscription without re-creating it.
///
/// Phase 3 (the Session is gone): another link loss, this time with the
///   Session expired (the fixture treats a Session whose connection was lost
///   longer ago than OPCUA_RECOVERY_SESSION_TIMEOUT_MS as expired). The first
///   ActivateSession answers the ServiceFault Bad_SessionIdInvalid
///   (0x80250000) - "The Client shall only create a new Session if
///   ActivateSession fails". A new Session is created and activated, then
///   TransferSubscriptions (TypeId 841 -> 844) moves the Subscription to it and
///   returns the available sequence numbers; TransferSubscriptions on an
///   unknown id returns Bad_SubscriptionIdInvalid (0x80280000). The Republish
///   loop drains the held sequence, a Publish on the new Session keeps
///   delivering DataChanges from the same MonitoredItem, and the Subscription
///   is deleted before CloseSession.
///
/// Phase 4 (§5.14.7 / §6.7 boundary branches): TransferSubscriptions on a
///   Subscription already owned by the calling Session returns Bad_NothingToDo
///   (0x800F0000, §5.14.7 Table 96); an existing Subscription owned by another
///   Session that the fixture marks untransferable returns Bad_SubscriptionIdInvalid
///   (0x80280000), after which the Client follows §6.7 "If TransferSubscriptions
///   fails, the Client needs to create a new Subscription" by CreateSubscription
///   -> CreateMonitoredItems -> write -> Publish receiving the new value; and
///   sendInitialValues=true (§5.14.7 Table 94) repeats the last sent value in
///   the first Publish response after a transfer when no value is queued, or
///   sends the queued next value when one is queued. The untransferable answer
///   and the sendInitialValues replay are supplied by the controlled fixture,
///   not stock asyncua.
fn run() -> Result[Unit, String] {
  let args = @env.args()
  let host = if args.length() > 1 && !args[1].is_blank() {
    args[1]
  } else {
    "127.0.0.1"
  }
  let port : Int32 = if args.length() > 2 {
    @string.from_str(args[2]) catch {
      _ => 4840
    }
  } else {
    4840
  }
  let namespace_index : Int32 = if args.length() > 3 {
    @string.from_str(args[3]) catch {
      _ => 1
    }
  } else {
    1
  }
  let endpoint = "opc.tcp://" + host + ":" + port.to_string()
  println("Target: " + endpoint + " namespace=" + namespace_index.to_string())
  let node = @uabinary.string_node_id(namespace_index, "Demo.Temperature").unwrap()
  let handle : Array[Int64] = [1L]

  // ---------------- Phase 1: Session, Subscription, one received sequence --
  let conn1 = match connect(host, port) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let ch1 = @clientcore.ClientHandshake::new(endpoint)
  match open_channel_layer(conn1, ch1) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let session = @clientcore.ClientSession::new()
  match
    create_and_activate(
      conn1, ch1, session, endpoint, handle, "moonbit-recover-67",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let sub_id = match create_subscription(conn1, ch1, session, handle) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match create_monitored_item(conn1, ch1, session, handle, sub_id, node) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match write_temperature(conn1, ch1, session, handle, node, 78.5) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let first = match publish(conn1, ch1, session, handle) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let seq1 = first.notification.sequence_number
  if seq1 != 1L || first.notification.items.length() != 1 {
    return Err(
      "recover67: first Publish did not carry sequence 1 with one DataChange",
    )
  }
  let v1 = match double_of(first.notification.items[0]) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if v1 != 78.5 {
    return Err("recover67: first DataChange value is not 78.5")
  }
  println(
    "PHASE1_SUBSCRIBED subscription=" +
    sub_id.to_string() +
    " sequence=" +
    seq1.to_string() +
    " value=" +
    v1.to_string(),
  )
  // Second write + Publish frame that the client never reads: the server
  // answers sequence 2 into a socket that is closed before the read.
  match write_temperature(conn1, ch1, session, handle, node, 79.5) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match send_publish_only(conn1, ch1, session, handle) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  @transport.sleep_ms(700)
  conn1.close()
  println("PHASE1_LINK_LOST pending_sequence=2")

  // ---------------- Phase 2: ActivateSession re-assigns the Session --------
  let conn2 = match connect(host, port) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let ch2 = @clientcore.ClientHandshake::new(endpoint)
  match open_channel_layer(conn2, ch2) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let reactivated = match reactivate(conn2, ch2, session, handle) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if reactivated != 0L {
    return Err(
      "recover67: ActivateSession on the live Session did not answer Good (" +
      hex_fixed(reactivated) +
      ")",
    )
  }
  println("PHASE2_REACTIVATED_SESSION status=00000000")
  let mut next_expected = 2L
  let mut recovered_phase2 = 0
  while true {
    let (status, message) = match
      republish(conn2, ch2, session, handle, sub_id, next_expected) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    if status == 0L {
      if message.sequence_number != next_expected ||
        message.notification.items.length() != 1 {
        return Err(
          "recover67: Republish answered sequence " +
          message.sequence_number.to_string() +
          " expected " +
          next_expected.to_string(),
        )
      }
      println(
        "REPUBLISH_LOOP sequence=" +
        next_expected.to_string() +
        " value=" +
        value_text(message.notification.items[0]) +
        " status=00000000",
      )
      recovered_phase2 = recovered_phase2 + 1
      next_expected = next_expected + 1L
      continue
    }
    if status == 0x807B_0000L {
      println(
        "REPUBLISH_LOOP_STOP after_sequence=" +
        next_expected.to_string() +
        " status=807b0000",
      )
      break
    }
    return Err("recover67: Republish loop got status " + hex_fixed(status))
  }
  if recovered_phase2 != 1 {
    return Err(
      "recover67: expected exactly one message held for retransmission in phase 2",
    )
  }
  // Publish resumes on the same Subscription without recreating anything.
  match write_temperature(conn2, ch2, session, handle, node, 80.5) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let resumed2 = match publish(conn2, ch2, session, handle) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let resumed2_seq = resumed2.notification.sequence_number
  if resumed2_seq != next_expected || resumed2.notification.items.length() != 1 {
    return Err(
      "recover67: Publish after re-activation answered sequence " +
      resumed2_seq.to_string() +
      " expected " +
      next_expected.to_string(),
    )
  }
  println(
    "PHASE2_PUBLISH_RESUMED sequence=" +
    resumed2_seq.to_string() +
    " value=" +
    value_text(resumed2.notification.items[0]),
  )
  next_expected = next_expected + 1L

  // Second link loss: write + unread Publish leaves the next sequence held.
  match write_temperature(conn2, ch2, session, handle, node, 81.5) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match send_publish_only(conn2, ch2, session, handle) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  @transport.sleep_ms(700)
  conn2.close()
  println("PHASE2_LINK_LOST pending_sequence=" + next_expected.to_string())
  // Wait past the fixture's session-expiry window (2000 ms) so the Session
  // is gone by the time the client tries to re-use it.
  @transport.sleep_ms(2_600)

  // ---------------- Phase 3: ActivateSession fails -> new Session -> Transfer
  let conn3 = match connect(host, port) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let ch3 = @clientcore.ClientHandshake::new(endpoint)
  match open_channel_layer(conn3, ch3) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let rejected = match reactivate(conn3, ch3, session, handle) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if rejected != 0x8025_0000L {
    return Err(
      "recover67: expected ActivateSession ServiceFault Bad_SessionIdInvalid after session expiry, got " +
      hex_fixed(rejected),
    )
  }
  println("PHASE3_ACTIVATE_REJECTED status=80250000")
  // §6.7: only after ActivateSession failed, create a new Session.
  session.reset()
  match
    create_and_activate(
      conn3, ch3, session, endpoint, handle, "moonbit-recover-67-b",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("PHASE3_NEW_SESSION_CREATED")
  let transferred = match
    transfer_subscriptions(conn3, ch3, session, handle, [sub_id], true) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if transferred.results.length() != 1 {
    return Err("recover67: TransferSubscriptions returned no result")
  }
  let result = transferred.results[0]
  if result.status_code != 0L {
    return Err(
      "recover67: TransferSubscriptions was rejected with " +
      hex_fixed(result.status_code),
    )
  }
  let mut holds_pending = false
  for number in result.available_sequence_numbers {
    if number == next_expected {
      holds_pending = true
    }
  }
  println(
    "TRANSFER_RESULT subscription=" +
    sub_id.to_string() +
    " status=00000000 available=" +
    sequence_list(result.available_sequence_numbers) +
    " holds_pending=" +
    holds_pending.to_string(),
  )
  if !holds_pending {
    return Err(
      "recover67: TransferSubscriptions did not report the held sequence " +
      next_expected.to_string(),
    )
  }
  let unknown = match
    transfer_subscriptions(
      conn3,
      ch3,
      session,
      handle,
      [sub_id + 9_000L],
      false,
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if unknown.results.length() != 1 ||
    unknown.results[0].status_code != 0x8028_0000L {
    return Err(
      "recover67: TransferSubscriptions on an unknown id did not answer Bad_SubscriptionIdInvalid",
    )
  }
  println("TRANSFER_UNKNOWN_SUBSCRIPTION status=80280000")
  // §6.7 Republish loop on the transferred Subscription.
  let mut recovered_phase3 = 0
  while true {
    let (status, message) = match
      republish(conn3, ch3, session, handle, sub_id, next_expected) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    if status == 0L {
      if message.sequence_number != next_expected {
        return Err("recover67: phase-3 Republish answered another sequence")
      }
      println(
        "REPUBLISH_LOOP_PHASE3 sequence=" +
        next_expected.to_string() +
        " value=" +
        value_text(message.notification.items[0]) +
        " status=00000000",
      )
      recovered_phase3 = recovered_phase3 + 1
      next_expected = next_expected + 1L
      continue
    }
    if status == 0x807B_0000L {
      println(
        "REPUBLISH_LOOP_PHASE3_STOP after_sequence=" +
        next_expected.to_string() +
        " status=807b0000",
      )
      break
    }
    return Err(
      "recover67: phase-3 Republish loop got status " + hex_fixed(status),
    )
  }
  if recovered_phase3 != 1 {
    return Err("recover67: expected exactly one held message after transfer")
  }
  // The transferred Subscription + MonitoredItem keep delivering on the new
  // Session: write again and Publish.
  match write_temperature(conn3, ch3, session, handle, node, 82.5) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let resumed3 = match publish(conn3, ch3, session, handle) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let resumed3_seq = resumed3.notification.sequence_number
  if resumed3_seq != next_expected || resumed3.notification.items.length() != 1 {
    return Err(
      "recover67: Publish on the transferred Subscription answered sequence " +
      resumed3_seq.to_string() +
      " expected " +
      next_expected.to_string(),
    )
  }
  println(
    "PHASE3_PUBLISH_RESUMED sequence=" +
    resumed3_seq.to_string() +
    " value=" +
    value_text(resumed3.notification.items[0]),
  )
  match delete_subscriptions(conn3, ch3, session, handle, sub_id) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  println("SUBSCRIPTION_DELETED")

  // ---------------- Phase 4: §5.14.7 / §6.7 boundary branches --------------
  // 4a: TransferSubscriptions on a Subscription already owned by the calling
  // Session returns Bad_NothingToDo (0x800F0000; Part 4 §5.14.7 Table 96:
  // "returned if the Subscription is already owned by the Session used to
  // call TransferSubscription").
  let self_sub = match
    create_subscription_interval(conn3, ch3, session, handle, 200.0) {
    Err(e) => return Err("recover67: self-transfer subscription: " + e)
    Ok(v) => v
  }
  let self_transfer = match
    transfer_subscriptions(conn3, ch3, session, handle, [self_sub], false) {
    Err(e) => return Err("recover67: self-transfer: " + e)
    Ok(v) => v
  }
  if self_transfer.results.length() != 1 ||
    self_transfer.results[0].status_code != 0x800F_0000L {
    return Err(
      "recover67: same-session TransferSubscriptions did not answer Bad_NothingToDo (0x800f0000)",
    )
  }
  println(
    "PHASE4_SELF_TRANSFER subscription=" +
    self_sub.to_string() +
    " status=800f0000 PASS",
  )
  match delete_subscriptions(conn3, ch3, session, handle, self_sub) {
    Err(e) => return Err("recover67: delete self-transfer subscription: " + e)
    Ok(_) => ()
  }

  // 4b: an existing Subscription owned by another Session is refused with
  // Bad_SubscriptionIdInvalid (0x80280000). Per §6.7 "If TransferSubscriptions
  // fails, the Client needs to create a new Subscription": CreateSubscription
  // -> CreateMonitoredItems -> write -> Publish delivers the new value.
  let conn4 = match connect(host, port) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let ch4 = @clientcore.ClientHandshake::new(endpoint)
  match open_channel_layer(conn4, ch4) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let other_session = @clientcore.ClientSession::new()
  match
    create_and_activate(
      conn4, ch4, other_session, endpoint, handle, "moonbit-recover-67-other",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let blocked_sub = match
    create_subscription_interval(conn4, ch4, other_session, handle, 777.0) {
    Err(e) => return Err("recover67: untransferable subscription: " + e)
    Ok(v) => v
  }
  let refused = match
    transfer_subscriptions(conn3, ch3, session, handle, [blocked_sub], false) {
    Err(e) => return Err("recover67: refused transfer: " + e)
    Ok(v) => v
  }
  if refused.results.length() != 1 ||
    refused.results[0].status_code != 0x8028_0000L {
    return Err(
      "recover67: existing untransferable subscription did not answer Bad_SubscriptionIdInvalid",
    )
  }
  println(
    "PHASE4_TRANSFER_REJECTED subscription=" +
    blocked_sub.to_string() +
    " status=80280000 fallback=create_subscription PASS",
  )
  let fallback_sub = match
    create_subscription_interval(conn3, ch3, session, handle, 200.0) {
    Err(e) => return Err("recover67: fallback CreateSubscription: " + e)
    Ok(v) => v
  }
  println(
    "PHASE4_FALLBACK_SUBSCRIPTION id=" +
    fallback_sub.to_string() +
    " status=00000000",
  )
  match create_monitored_item(conn3, ch3, session, handle, fallback_sub, node) {
    Err(e) => return Err("recover67: fallback CreateMonitoredItems: " + e)
    Ok(_) => ()
  }
  println(
    "PHASE4_FALLBACK_MONITORED_ITEM subscription=" +
    fallback_sub.to_string() +
    " status=00000000",
  )
  let fb_initial = match publish(conn3, ch3, session, handle) {
    Err(e) => return Err("recover67: fallback initial Publish: " + e)
    Ok(v) => v
  }
  if fb_initial.notification.items.length() != 1 {
    return Err("recover67: fallback initial Publish item count mismatch")
  }
  let fb_initial_value = match double_of(fb_initial.notification.items[0]) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if fb_initial_value != 82.5 {
    return Err(
      "recover67: fallback initial value " +
      fb_initial_value.to_string() +
      ", expected 82.5",
    )
  }
  println(
    "PHASE4_FALLBACK_PUBLISH_INITIAL sequence=" +
    fb_initial.notification.sequence_number.to_string() +
    " value=82.5",
  )
  match write_temperature(conn3, ch3, session, handle, node, 83.5) {
    Err(e) => return Err("recover67: fallback write new value: " + e)
    Ok(_) => ()
  }
  let fb_new = match publish(conn3, ch3, session, handle) {
    Err(e) => return Err("recover67: fallback new-value Publish: " + e)
    Ok(v) => v
  }
  if fb_new.notification.items.length() != 1 {
    return Err("recover67: fallback new-value Publish item count mismatch")
  }
  let fb_new_value = match double_of(fb_new.notification.items[0]) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if fb_new_value != 83.5 {
    return Err(
      "recover67: fallback new value " +
      fb_new_value.to_string() +
      ", expected 83.5",
    )
  }
  println(
    "PHASE4_FALLBACK_PUBLISH subscription=" +
    fallback_sub.to_string() +
    " sequence=" +
    fb_new.notification.sequence_number.to_string() +
    " value=83.5 PASS",
  )
  match delete_subscriptions(conn3, ch3, session, handle, fallback_sub) {
    Err(e) => return Err("recover67: delete fallback subscription: " + e)
    Ok(_) => ()
  }
  match delete_subscriptions(conn4, ch4, other_session, handle, blocked_sub) {
    Err(e) => return Err("recover67: delete untransferable subscription: " + e)
    Ok(_) => ()
  }
  match close_session(conn4, ch4, other_session, handle) {
    Err(e) => return Err("recover67: close other session: " + e)
    Ok(_) => ()
  }
  conn4.close()

  // 4c: sendInitialValues=true (OPC 10000-4 §5.14.7 Table 94): the first
  // Publish response after TransferSubscriptions repeats the last sent value if
  // no value is queued, and sends the queued next value when one is queued.
  let init_sub = match
    create_subscription_interval(conn3, ch3, session, handle, 200.0) {
    Err(e) => return Err("recover67: initial-values subscription: " + e)
    Ok(v) => v
  }
  match create_monitored_item(conn3, ch3, session, handle, init_sub, node) {
    Err(e) => return Err("recover67: initial-values monitored item: " + e)
    Ok(_) => ()
  }
  let init_initial = match publish(conn3, ch3, session, handle) {
    Err(e) => return Err("recover67: initial-values initial Publish: " + e)
    Ok(v) => v
  }
  if init_initial.notification.items.length() != 1 {
    return Err("recover67: initial-values initial Publish item count mismatch")
  }
  let init_initial_value = match double_of(init_initial.notification.items[0]) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if init_initial_value != 83.5 {
    return Err("recover67: initial-values initial value is not 83.5")
  }
  match write_temperature(conn3, ch3, session, handle, node, 84.5) {
    Err(e) => return Err("recover67: initial-values write 84.5: " + e)
    Ok(_) => ()
  }
  let init_last = match publish(conn3, ch3, session, handle) {
    Err(e) => return Err("recover67: initial-values Publish 84.5: " + e)
    Ok(v) => v
  }
  if init_last.notification.items.length() != 1 {
    return Err("recover67: initial-values Publish 84.5 item count mismatch")
  }
  let init_last_value = match double_of(init_last.notification.items[0]) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if init_last_value != 84.5 {
    return Err("recover67: initial-values Publish value is not 84.5")
  }
  let init_last_seq = init_last.notification.sequence_number
  println(
    "PHASE4_SEND_INITIAL_VALUES_READY subscription=" +
    init_sub.to_string() +
    " sequence=" +
    init_last_seq.to_string() +
    " value=84.5",
  )
  let conn5 = match connect(host, port) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let ch5 = @clientcore.ClientHandshake::new(endpoint)
  match open_channel_layer(conn5, ch5) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let target_session = @clientcore.ClientSession::new()
  match
    create_and_activate(
      conn5, ch5, target_session, endpoint, handle, "moonbit-recover-67-target",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let init_transfer = match
    transfer_subscriptions(conn5, ch5, target_session, handle, [init_sub], true) {
    Err(e) => return Err("recover67: sendInitialValues transfer: " + e)
    Ok(v) => v
  }
  if init_transfer.results.length() != 1 ||
    init_transfer.results[0].status_code != 0L {
    return Err("recover67: sendInitialValues transfer was not Good")
  }
  println(
    "PHASE4_SEND_INITIAL_VALUES_TRANSFER subscription=" +
    init_sub.to_string() +
    " status=00000000 send_initial_values=true PASS",
  )
  let init_repeat = match publish(conn5, ch5, target_session, handle) {
    Err(e) => return Err("recover67: sendInitialValues repeat Publish: " + e)
    Ok(v) => v
  }
  if init_repeat.notification.items.length() != 1 {
    return Err(
      "recover67: sendInitialValues repeat Publish item count mismatch",
    )
  }
  let init_repeat_value = match double_of(init_repeat.notification.items[0]) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let init_repeat_seq = init_repeat.notification.sequence_number
  if init_repeat_value != 84.5 || init_repeat_seq != init_last_seq + 1L {
    return Err(
      "recover67: sendInitialValues did not repeat the last sent value in the next Publish",
    )
  }
  println(
    "PHASE4_SEND_INITIAL_VALUES_REPEAT subscription=" +
    init_sub.to_string() +
    " sequence=" +
    init_repeat_seq.to_string() +
    " value=84.5 PASS",
  )
  match write_temperature(conn5, ch5, target_session, handle, node, 85.5) {
    Err(e) => return Err("recover67: sendInitialValues queued write: " + e)
    Ok(_) => ()
  }
  let init_queued_transfer = match
    transfer_subscriptions(conn3, ch3, session, handle, [init_sub], true) {
    Err(e) => return Err("recover67: queued transfer back: " + e)
    Ok(v) => v
  }
  if init_queued_transfer.results.length() != 1 ||
    init_queued_transfer.results[0].status_code != 0L {
    return Err("recover67: queued transfer back was not Good")
  }
  println(
    "PHASE4_SEND_INITIAL_VALUES_QUEUED_TRANSFER subscription=" +
    init_sub.to_string() +
    " status=00000000 PASS",
  )
  let init_queued = match publish(conn3, ch3, session, handle) {
    Err(e) => return Err("recover67: sendInitialValues queued Publish: " + e)
    Ok(v) => v
  }
  if init_queued.notification.items.length() != 1 {
    return Err(
      "recover67: sendInitialValues queued Publish item count mismatch",
    )
  }
  let init_queued_value = match double_of(init_queued.notification.items[0]) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let init_queued_seq = init_queued.notification.sequence_number
  if init_queued_value != 85.5 || init_queued_seq != init_repeat_seq + 1L {
    return Err(
      "recover67: sendInitialValues did not send the queued next value",
    )
  }
  println(
    "PHASE4_SEND_INITIAL_VALUES_QUEUED subscription=" +
    init_sub.to_string() +
    " sequence=" +
    init_queued_seq.to_string() +
    " value=85.5 PASS",
  )
  match delete_subscriptions(conn3, ch3, session, handle, init_sub) {
    Err(e) => return Err("recover67: delete initial-values subscription: " + e)
    Ok(_) => ()
  }
  match close_session(conn5, ch5, target_session, handle) {
    Err(e) => return Err("recover67: close target session: " + e)
    Ok(_) => ()
  }
  conn5.close()

  match close_session(conn3, ch3, session, handle) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  conn3.close()
  println("recover 6.7: PASS")
  Ok(())
}

///|
fn connect(
  host : String,
  port : Int32,
) -> Result[@transport.TcpConnection, String] {
  match @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => Err("recover67: TCP connect failed: " + e)
    Ok(value) => Ok(value)
  }
}

///|
/// HEL/ACK and OpenSecureChannel: the transport + SecureChannel layer a new
/// TCP connection has to bring up before any Session service can be sent.
fn open_channel_layer(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
) -> Result[Unit, String] {
  let hello = match channel.start() {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match connection.write_frame(hello) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let ack = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match channel.accept_transport_response(ack) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let open_header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    1L,
    10_000L,
  ).unwrap()
  let open_request = @services.OpenSecureChannelRequest::issue_none(
    open_header, 600_000L,
  ).unwrap()
  let open_frame = match channel.open_channel(open_request) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match connection.write_frame(open_frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let open_response = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match channel.accept_open_response(open_response) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(())
}

///|
/// CreateSession + ActivateSession for a fresh ClientSession (phase
/// NoSession -> Active).
fn create_and_activate(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  endpoint : String,
  handle : Array[Int64],
  name : String,
) -> Result[Unit, String] {
  match session.begin_create_with_handle(handle[0]) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let create_header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    handle[0],
    10_000L,
  ).unwrap()
  handle[0] = handle[0] + 1L
  let create = @services.CreateSessionRequest::anonymous_none(
    create_header, "urn:moonbit:moon-opcua-client", "https://github.com/Duckweed-yhb/moon-opcua-client",
    "moon-opcua-client", endpoint, name, 60_000.0, 16_777_216L,
  ).unwrap()
  let create_body = match
    exchange(
      connection,
      channel,
      @services.encode_create_session_request(create),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (created, create_end) = match
    @services.decode_create_session_response(create_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if create_end != create_body.length() {
    return Err("recover67: trailing CreateSessionResponse bytes")
  }
  match session.accept_create_response(created) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let activate = match
    session.begin_activation(
      handle[0],
      10_000L,
      session.anonymous_policy_or("anonymous"),
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let activate_body = match
    exchange(
      connection,
      channel,
      @services.encode_activate_session_request(activate),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (activated, activate_end) = match
    @services.decode_activate_session_response(activate_body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if activate_end != activate_body.length() {
    return Err("recover67: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(())
}

///|
/// ActivateSession with the token of the Session that is already Active on
/// the lost SecureChannel (§6.7). Returns the StatusCode the server put on
/// the answer: 0 when the Session was re-assigned to this SecureChannel, or
/// the ServiceFault code (for example Bad_SessionIdInvalid 0x80250000) when
/// the server no longer holds that Session. A transport or decode failure is
/// an Err.
fn reactivate(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Result[Int64, String] {
  let request = match
    session.begin_reactivation(
      handle[0],
      10_000L,
      session.anonymous_policy_or("anonymous"),
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_activate_session_request(request),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (type_id, p1) = match @uabinary.decode_node_id(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if type_id == @uabinary.numeric_node_id(0, 397L).unwrap() {
    let (header, _) = match @services.decode_response_header(body, p1) {
      Err(e) => return Err("recover67: undecodable ServiceFault: " + e)
      Ok(v) => v
    }
    return Ok(header.service_result)
  }
  let (activated, end) = match
    @services.decode_activate_session_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if end != body.length() {
    return Err("recover67: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => Ok(0L)
  }
}

///|
fn create_subscription(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Result[Int64, String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let request = match
    @services.CreateSubscriptionRequest::new(header, 200.0, 100, 10, 0, true, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_create_subscription_request(request),
    ) {
    Err(e) => return Err("recover67: CreateSubscription transport: " + e)
    Ok(v) => v
  }
  let (response, end) = match
    @services.decode_create_subscription_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if end != body.length() {
    return Err("recover67: trailing CreateSubscriptionResponse bytes")
  }
  if response.response_header.service_result != 0L {
    return Err("recover67: CreateSubscription rejected")
  }
  Ok(response.subscription_id)
}

///|
/// CreateSubscription with an explicit publishing interval (used by Phase 4 to
/// give the controlled fixture a distinguishable untransferable Subscription).
fn create_subscription_interval(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  interval_ms : Double,
) -> Result[Int64, String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let request = match
    @services.CreateSubscriptionRequest::new(
      header, interval_ms, 100, 10, 0, true, 0,
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_create_subscription_request(request),
    ) {
    Err(e) => return Err("recover67: CreateSubscription transport: " + e)
    Ok(v) => v
  }
  let (response, end) = match
    @services.decode_create_subscription_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if end != body.length() {
    return Err("recover67: trailing CreateSubscriptionResponse bytes")
  }
  if response.response_header.service_result != 0L {
    return Err("recover67: CreateSubscription rejected")
  }
  Ok(response.subscription_id)
}

///|
fn create_monitored_item(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
  node : @uabinary.NodeId,
) -> Result[Unit, String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let monitored : @services.MonitoredItem = {
    client_handle: 1L,
    node_id: node,
    sampling_interval: 100.0,
    queue_size: 1,
    discard_oldest: true,
    attribute_id: 13L,
    event_filter: None,
  }
  let request = match
    @services.CreateMonitoredItemsRequest::new(
      header,
      subscription_id,
      @services.TimestampsToReturn::Neither,
      [monitored],
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_create_monitored_items_request(request),
    ) {
    Err(e) => return Err("recover67: CreateMonitoredItems transport: " + e)
    Ok(v) => v
  }
  let (response, end) = match
    @services.decode_create_monitored_items_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if end != body.length() {
    return Err("recover67: trailing CreateMonitoredItemsResponse bytes")
  }
  if response.results.length() != 1 || response.results[0].status_code != 0L {
    return Err("recover67: CreateMonitoredItems was rejected")
  }
  Ok(())
}

///|
fn write_temperature(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  node : @uabinary.NodeId,
  value : Double,
) -> Result[Unit, String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let request = @services.WriteRequest::new(header, [
    @services.write_value(
      node,
      @uabinary.data_value(Some(@uabinary.double_variant(value)), None),
    ),
  ]).unwrap()
  let body = match
    exchange(connection, channel, @services.encode_write_request(request)) {
    Err(e) => return Err("recover67: write transport: " + e)
    Ok(v) => v
  }
  let (response, _) = match @services.decode_write_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if response.results.length() != 1 || response.results[0] != 0L {
    return Err("recover67: write was rejected")
  }
  Ok(())
}

///|
/// Publish with the normal read of the answer (no acknowledgements).
fn publish(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Result[@services.PublishResponse, String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  match connection.set_receive_timeout(header.timeout_hint.to_int()) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let request : @services.PublishRequest = {
    request_header: header,
    acknowledgements: [],
  }
  let body = match
    exchange(connection, channel, @services.encode_publish_request(request)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (response, end) = match @services.decode_publish_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if end != body.length() {
    return Err("recover67: trailing PublishResponse bytes")
  }
  Ok(response)
}

///|
/// Write a Publish request frame and do not read its answer: the server
/// answers into a socket the client is about to close, exactly the "Publish
/// responses may have been sent but not received by the Client" case of
/// §6.7.
fn send_publish_only(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Result[Unit, String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let request : @services.PublishRequest = {
    request_header: header,
    acknowledgements: [],
  }
  let frame = match
    channel.send_service(@services.encode_publish_request(request)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match connection.write_frame(frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(())
}

///|
fn republish(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
  sequence : Int64,
) -> Result[(Int64, @services.NotificationMessage), String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let request = match
    @services.RepublishRequest::new(header, subscription_id, sequence) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let body = match
    exchange(connection, channel, @services.encode_republish_request(request)) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (response, end) = match @services.decode_republish_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if end != body.length() {
    return Err("recover67: trailing RepublishResponse bytes")
  }
  Ok((response.response_header.service_result, response.notification_message))
}

///|
fn transfer_subscriptions(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_ids : Array[Int64],
  send_initial_values : Bool,
) -> Result[@services.TransferSubscriptionsResponse, String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let request = match
    @services.TransferSubscriptionsRequest::new(
      header, subscription_ids, send_initial_values,
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_transfer_subscriptions_request(request),
    ) {
    Err(e) => return Err("recover67: TransferSubscriptions transport: " + e)
    Ok(v) => v
  }
  let (response, end) = match
    @services.decode_transfer_subscriptions_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if end != body.length() {
    return Err("recover67: trailing TransferSubscriptionsResponse bytes")
  }
  if response.response_header.service_result != 0L {
    return Err(
      "recover67: TransferSubscriptions ServiceResult " +
      hex_fixed(response.response_header.service_result),
    )
  }
  Ok(response)
}

///|
fn delete_subscriptions(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
) -> Result[Unit, String] {
  let header = match
    session.active_request_header(
      handle[0],
      10_000L,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let request = match
    @services.DeleteSubscriptionsRequest::new(header, [subscription_id]) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_delete_subscriptions_request(request),
    ) {
    Err(e) => return Err("recover67: DeleteSubscriptions transport: " + e)
    Ok(v) => v
  }
  let (response, end) = match
    @services.decode_delete_subscriptions_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if end != body.length() {
    return Err("recover67: trailing DeleteSubscriptionsResponse bytes")
  }
  if response.results.length() != 1 || response.results[0] != 0L {
    return Err("recover67: DeleteSubscriptions was not Good")
  }
  Ok(())
}

///|
fn close_session(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Result[Unit, String] {
  let request = match
    session.begin_close(
      handle[0],
      10_000L,
      true,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  handle[0] = handle[0] + 1L
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_close_session_request(request),
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  let (closed, end) = match @services.decode_close_session_response(body, 0) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  if end != body.length() {
    return Err("recover67: trailing CloseSessionResponse bytes")
  }
  match session.accept_close(closed) {
    Err(e) => return Err(e)
    Ok(_) => Ok(())
  }
}

///|
fn double_of(
  item : @services.MonitoredItemNotification,
) -> Result[Double, String] {
  match item.value.value {
    Some(@uabinary.Variant::Double(value)) => Ok(value)
    _ => Err("recover67: expected a Double notification value")
  }
}

///|
fn value_text(item : @services.MonitoredItemNotification) -> String {
  match double_of(item) {
    Ok(value) => value.to_string()
    Err(_) => "?"
  }
}

///|
fn sequence_list(numbers : Array[Int64]) -> String {
  let a = StringBuilder()
  a.write_string("[")
  let mut first = true
  for number in numbers {
    if !first {
      a.write_string(",")
    }
    first = false
    a.write_string(number.to_string())
  }
  a.write_string("]")
  a.to_string()
}

///|
fn exchange(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  body : Array[Int32],
) -> Result[Array[Int32], String] {
  let frame = match channel.send_service(body) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  match connection.write_frame(frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let response = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  channel.accept_service_response(response)
}

///|
fn hex_fixed(value : Int64) -> String {
  let digits = "0123456789abcdef"
  let text = StringBuilder()
  for shift in [28, 24, 20, 16, 12, 8, 4, 0] {
    let nibble = ((value >> shift) & 0xFL).to_int()
    text.write_char(digits.get_char(nibble).unwrap())
  }
  text.to_string()
}

///|
fn main {
  match run() {
    Err(reason) => {
      println("live recover 6.7 failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
