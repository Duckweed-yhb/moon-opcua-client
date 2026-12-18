///|
/// Notification queue overflow and requeue FailBack acceptance example.
///
/// Runs against the controlled asyncua 1.1.8 server on 127.0.0.1:4840.
///
/// Phase 1 (MonitoredItem queue overflow, OPC 10000-4 §5.13.1.5): a
/// subscription with an 800 ms publishing interval and one MonitoredItem with
/// queueSize=1 / discardOldest=true on `ns=2;s=Demo.Temperature`. Four writes
/// inside one publishing interval overflow the server-side queue. With queue
/// size one the queue is a buffer that always contains the newest Notification
/// and the discard policy is ignored (§5.13.1.5); the Overflow bit in the
/// DataValue InfoBits shall only be set when queue size is greater than one
/// (§7.38 Table 177). The client checks that only the newest value arrives,
/// status is Good with the overflow bit clear, the NotificationMessage
/// sequence delta is +1 and the tracker outcome is Accepted (no SkippedAhead
/// or Stale).
///
/// Phase 2 (bounded requeue queue overflow turns into FailBack): two Publish
/// requests time out against a 150 ms socket deadline on the same real link
/// because the server only answers at its publishing ticks. Under the Requeue
/// policy with a capacity-1 replay queue, the first timed-out cycle is
/// requeued and the second overflows the bounded queue: the excess cycle is
/// failed back (failed_back_count + 1, removed from outstanding) with the
/// capacity error `clientcore: requeue queue full`, while the already queued
/// entry keeps its handle, tag and body. Late keep-alive PublishResponses are
/// consumed so the channel stays usable.
fn run() -> Result[Unit, String] {
  let endpoint = "opc.tcp://127.0.0.1:4840"
  let host = "127.0.0.1"
  let port = 4840
  let connection = match @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("queue-overflow: TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let session = @clientcore.ClientSession::new()
  let handle : Array[Int64] = [1L]
  match establish(connection, channel, session, endpoint, handle) {
    Err(e) => return Err("queue-overflow: establish failed: " + e)
    Ok(_) => ()
  }
  let subscription_id = match
    create_subscription(connection, channel, session, handle) {
    Err(e) => return Err("queue-overflow: CreateSubscription failed: " + e)
    Ok(value) => value
  }
  let item_id = match
    create_monitored_temperature(
      connection, channel, session, handle, subscription_id, 1L, 1L, true,
    ) {
    Err(e) => return Err("queue-overflow: CreateMonitoredItems failed: " + e)
    Ok(value) => value
  }
  ignore(item_id)
  println(
    "[queue-overflow] monitored item created: queue_size=1 discard_oldest=true sampling_interval=50.0",
  )

  let tracker = match
    @clientcore.NotificationTracker::new(subscription_id, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let limits = match @clientcore.NotificationLimits::new(4, 8) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let queue = @clientcore.BoundedNotificationQueue::new(limits)
  let probe_registry = match
    @clientcore.PendingPublishRegistry::new(
      @clientcore.PublishTimeoutPolicy::FailBack,
      2,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }

  // First Publish delivers the initial sample (23.5).
  let first = match
    publish_request_and_read(
      connection, channel, session, handle, subscription_id, 5_000,
    ) {
    Err(e) => return Err("queue-overflow: initial Publish: " + e)
    Ok(value) => value
  }
  if first.notification.items.length() != 1 {
    return Err(
      "queue-overflow: initial Publish carried " +
      first.notification.items.length().to_string() +
      " notifications, expected 1",
    )
  }
  let first_value = match double_of_notification(first.notification.items[0]) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if first_value != 23.5 {
    return Err(
      "queue-overflow: initial value " +
      first_value.to_string() +
      ", expected 23.5",
    )
  }
  let s0 = first.sequence_number()
  match tracker.record(s0, @transport.now_ms()) {
    Err(e) => return Err(e)
    Ok(@clientcore.NotifyOutcome::Accepted) => ()
    Ok(_) => return Err("queue-overflow: initial notification was not Accepted")
  }
  match queue.accept_batch(first.notification.items) {
    Err(e) => return Err("queue-overflow: initial batch rejected: " + e)
    Ok(dropped) =>
      if dropped != 0 {
        return Err("queue-overflow: initial batch dropped a notification")
      }
  }

  // Four writes inside one 800 ms publishing interval overflow the
  // server-side queueSize=1 buffer; only the newest value 30.4 survives.
  for value in [30.1, 30.2, 30.3, 30.4] {
    match write_temperature(connection, channel, session, handle, value) {
      Err(e) =>
        return Err("queue-overflow: write " + value.to_string() + ": " + e)
      Ok(_) => ()
    }
    @transport.sleep_ms(30)
  }
  let second = match
    publish_request_and_read(
      connection, channel, session, handle, subscription_id, 5_000,
    ) {
    Err(e) => return Err("queue-overflow: overflow Publish: " + e)
    Ok(value) => value
  }
  if second.notification.items.length() != 1 {
    return Err(
      "queue-overflow: overflow Publish carried " +
      second.notification.items.length().to_string() +
      " notifications, expected 1 newest",
    )
  }
  let item = second.notification.items[0]
  let second_value = match double_of_notification(item) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if second_value != 30.4 {
    return Err(
      "queue-overflow: expected newest value 30.4, got " +
      second_value.to_string(),
    )
  }
  let status = match item.value.status_code {
    Some(code) => code
    None => 0L
  }
  if status != 0L {
    return Err(
      "queue-overflow: expected Good status, got " + status.to_string(),
    )
  }
  if (status & 0x80L) != 0L {
    return Err("queue-overflow: overflow bit set with queue size 1")
  }
  let s1 = second.sequence_number()
  let delta = s1 - s0
  if delta != 1L {
    return Err(
      "queue-overflow: notification sequence delta " +
      delta.to_string() +
      ", expected +1",
    )
  }
  match tracker.record(s1, @transport.now_ms()) {
    Err(e) => return Err(e)
    Ok(@clientcore.NotifyOutcome::Accepted) => ()
    Ok(_) =>
      return Err(
        "queue-overflow: overflow notification was not Accepted (skip/stale)",
      )
  }
  if tracker.last_sequence() != Some(s1) {
    return Err("queue-overflow: tracker sequence did not advance to second")
  }
  match queue.accept_batch(second.notification.items) {
    Err(e) => return Err("queue-overflow: overflow batch rejected: " + e)
    Ok(dropped) =>
      if dropped != 0 {
        return Err("queue-overflow: overflow batch dropped a notification")
      }
  }
  if queue.pending_count() != 2 || queue.dropped_oldest() != 0 {
    return Err(
      "queue-overflow: client queue state pending=" +
      queue.pending_count().to_string() +
      " dropped_oldest=" +
      queue.dropped_oldest().to_string(),
    )
  }
  if probe_registry.failed_back_count() != 0 {
    return Err("queue-overflow: server queue overflow triggered a FailBack")
  }
  println(
    "[queue-overflow] notification sequence before=" +
    s0.to_string() +
    " after=" +
    s1.to_string() +
    " delta=" +
    delta.to_string(),
  )
  println(
    "[queue-overflow] monitored item queueSize=1 overflow: newest-only value=30.4, status=0x0 overflow_bit=0, seq delta=+1 tracker=Accepted PASS",
  )
  println(
    "[queue-overflow] client queue accepted batches: initial=1 overflow=1 pending=2 dropped_oldest=0 PASS",
  )
  println(
    "[queue-overflow] server queue overflow did not skip notification sequences: no SkippedAhead/Stale, failed_back=0 PASS",
  )
  let drained = queue.drain()
  if drained.length() != 2 {
    return Err("queue-overflow: drained notification count mismatch")
  }
  let d0 = match double_of_notification(drained[0]) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let d1 = match double_of_notification(drained[1]) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if d0 != 23.5 || d1 != 30.4 {
    return Err("queue-overflow: client queue value order mismatch")
  }

  // ---- Phase 2: bounded requeue queue overflow turns into FailBack ----
  let requeue_registry = match
    @clientcore.PendingPublishRegistry::new(
      @clientcore.PublishTimeoutPolicy::Requeue,
      1,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (handle_a, body_a) = match
    send_publish_tracked(
      connection, channel, session, handle, requeue_registry, "publish-a",
    ) {
    Err(e) => return Err("queue-overflow: first timed publish: " + e)
    Ok(value) => value
  }
  match expect_read_timeout(connection) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match requeue_registry.on_timeout(handle_a) {
    Err(e) => return Err("queue-overflow: first on_timeout: " + e)
    Ok(@clientcore.TimeoutDisposition::Requeued(h)) =>
      if h != handle_a {
        return Err("queue-overflow: requeued handle mismatch")
      }
    Ok(_) => return Err("queue-overflow: expected Requeued disposition")
  }
  if requeue_registry.requeue_pending() != 1 ||
    requeue_registry.requeued_count() != 1 ||
    requeue_registry.failed_back_count() != 0 {
    return Err("queue-overflow: first timeout registry state mismatch")
  }
  println(
    "[queue-overflow] requeue timeout 1: disposition=Requeued requeue_pending=1 failed_back=0",
  )
  let late_a = match read_late_publish(connection, channel, subscription_id) {
    Err(e) => return Err("queue-overflow: late keep-alive 1: " + e)
    Ok(value) => value
  }
  if late_a.notification.items.length() != 0 {
    return Err("queue-overflow: late response 1 was not a keep-alive")
  }
  let keep_seq_a = late_a.sequence_number()
  match tracker.record(keep_seq_a, @transport.now_ms()) {
    Err(e) => return Err(e)
    Ok(@clientcore.NotifyOutcome::Accepted) => ()
    Ok(@clientcore.NotifyOutcome::Duplicate) => ()
    Ok(_) =>
      return Err(
        "queue-overflow: keep-alive 1 produced a skipped or stale sequence",
      )
  }
  println(
    "[queue-overflow] keepalive after timeout 1: sequence=" +
    keep_seq_a.to_string() +
    " no notification body",
  )

  let (handle_b, body_b) = match
    send_publish_tracked(
      connection, channel, session, handle, requeue_registry, "publish-b",
    ) {
    Err(e) => return Err("queue-overflow: second timed publish: " + e)
    Ok(value) => value
  }
  ignore(body_b)
  match expect_read_timeout(connection) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match requeue_registry.on_timeout(handle_b) {
    Err(e) =>
      if e != "clientcore: requeue queue full" {
        return Err("queue-overflow: unexpected overflow error: " + e)
      }
    Ok(_) => return Err("queue-overflow: expected requeue overflow error")
  }
  if requeue_registry.failed_back_count() != 1 ||
    requeue_registry.requeued_count() != 1 ||
    requeue_registry.requeue_pending() != 1 ||
    requeue_registry.pending_count() != 0 {
    return Err("queue-overflow: requeue overflow registry state mismatch")
  }
  println(
    "[queue-overflow] requeue overflow: second timeout error=clientcore: requeue queue full failed_back=1 requeue_pending=1 PASS",
  )
  let late_b = match read_late_publish(connection, channel, subscription_id) {
    Err(e) => return Err("queue-overflow: late keep-alive 2: " + e)
    Ok(value) => value
  }
  if late_b.notification.items.length() != 0 {
    return Err("queue-overflow: late response 2 was not a keep-alive")
  }
  println(
    "[queue-overflow] keepalive after timeout 2: sequence=" +
    late_b.sequence_number().to_string() +
    " no notification body",
  )
  let replay = requeue_registry.take_requeue()
  if replay.length() != 1 {
    return Err(
      "queue-overflow: expected 1 queued entry, got " +
      replay.length().to_string(),
    )
  }
  if replay[0].handle != handle_a ||
    replay[0].tag != "publish-a" ||
    replay[0].body != body_a {
    return Err("queue-overflow: queued entry order/attribution changed")
  }
  println(
    "[queue-overflow] requeue order and attribution preserved: entries=1 tag=publish-a PASS",
  )

  // ---- Phase 3: real server queue overflow, FailBack and recovery ----
  let item2 = match
    create_monitored_temperature(
      connection, channel, session, handle, subscription_id, 2L, 2L, true,
    ) {
    Err(e) => return Err("queue-overflow: item2 CreateMonitoredItems: " + e)
    Ok(value) => value
  }
  ignore(item2)
  println(
    "[queue-overflow] item2 created: handle=2 queue_size=2 discard_oldest=true sampling_interval=50.0",
  )
  let item2_initial = match
    publish_request_and_read(
      connection, channel, session, handle, subscription_id, 5_000,
    ) {
    Err(e) => return Err("queue-overflow: item2 initial Publish: " + e)
    Ok(value) => value
  }
  if item2_initial.notification.items.length() != 1 {
    return Err("queue-overflow: item2 initial Publish item count mismatch")
  }
  let item2_initial_item = item2_initial.notification.items[0]
  if item2_initial_item.client_handle != 2L {
    return Err("queue-overflow: item2 initial Publish handle mismatch")
  }
  let item2_initial_value = match double_of_notification(item2_initial_item) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let item2_initial_status = item2_initial_item.value.status_code.unwrap_or(0L)
  if item2_initial_value != 30.4 || (item2_initial_status & 0x80L) != 0L {
    return Err("queue-overflow: item2 initial sample mismatch")
  }
  println(
    "[queue-overflow] item2 initial: handle=2 value=30.4 overflow_bit=0 PASS",
  )

  let burst2 : Array[Double] = [40.1, 40.2, 40.3, 40.4]
  for value in burst2 {
    match write_temperature(connection, channel, session, handle, value) {
      Err(e) =>
        return Err(
          "queue-overflow: burst write " + value.to_string() + ": " + e,
        )
      Ok(_) => ()
    }
    @transport.sleep_ms(10)
  }

  let failback_registry = match
    @clientcore.PendingPublishRegistry::new(
      @clientcore.PublishTimeoutPolicy::FailBack,
      1,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (failback_handle, failback_body) = match
    send_publish_tracked(
      connection, channel, session, handle, failback_registry, "failback-cycle",
    ) {
    Err(e) => return Err("queue-overflow: FailBack publish send: " + e)
    Ok(value) => value
  }
  ignore(failback_body)
  match expect_read_timeout(connection) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match failback_registry.on_timeout(failback_handle) {
    Err(e) => return Err("queue-overflow: FailBack on_timeout: " + e)
    Ok(@clientcore.TimeoutDisposition::FailedBack(h)) =>
      if h != failback_handle {
        return Err("queue-overflow: FailedBack handle mismatch")
      }
    Ok(_) => return Err("queue-overflow: expected FailedBack disposition")
  }
  if failback_registry.failed_back_count() != 1 ||
    failback_registry.pending_count() != 0 ||
    failback_registry.requeue_pending() != 0 ||
    failback_registry.requeued_count() != 0 {
    return Err("queue-overflow: FailBack registry state mismatch")
  }
  println(
    "[queue-overflow] FailBack entered: disposition=FailedBack failed_back=1 pending=0 PASS",
  )

  // The server answers the timed-out Publish at its next publishing tick,
  // consuming the queued notifications once. Queue size 1 keeps only the
  // newest value with Overflow bit 0 (OPC 10000-4 §7.38); queue size 2 keeps
  // two values and marks each new value after overflow with bit 7 (0x80).
  let overflowed = match
    read_late_publish(connection, channel, subscription_id) {
    Err(e) => return Err("queue-overflow: overflow Publish late response: " + e)
    Ok(value) => value
  }
  let item1_notifications : Array[(Double, Int64)] = []
  let item2_notifications : Array[(Double, Int64)] = []
  for notification in overflowed.notification.items {
    let status = notification.value.status_code.unwrap_or(0L)
    let value = match double_of_notification(notification) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    if notification.client_handle == 1L {
      item1_notifications.push((value, status))
    } else if notification.client_handle == 2L {
      item2_notifications.push((value, status))
    } else {
      return Err(
        "queue-overflow: unexpected client handle in overflow response",
      )
    }
  }
  if item1_notifications.length() != 1 {
    return Err(
      "queue-overflow: queueSize=1 overflow notification count mismatch",
    )
  }
  if item2_notifications.length() != 2 {
    return Err(
      "queue-overflow: queueSize=2 overflow notification count mismatch",
    )
  }
  let dropped1 = burst2.length() - item1_notifications.length()
  let dropped2 = burst2.length() - item2_notifications.length()
  if dropped1 <= 0 || dropped2 <= 0 {
    return Err("queue-overflow: expected dropped notification count > 0")
  }
  if item1_notifications[0].0 != 40.4 ||
    (item1_notifications[0].1 & 0x80L) != 0L {
    return Err("queue-overflow: queueSize=1 newest-only/overflow-bit mismatch")
  }
  println(
    "[queue-overflow] notification: handle=1 queue_size=1 value=40.4 overflow_bit=0 dropped=" +
    dropped1.to_string(),
  )
  let mut saw_403 = false
  let mut saw_404 = false
  for pair in item2_notifications {
    if pair.0 == 40.3 && (pair.1 & 0x80L) != 0L {
      saw_403 = true
    } else if pair.0 == 40.4 && (pair.1 & 0x80L) != 0L {
      saw_404 = true
    } else {
      return Err("queue-overflow: queueSize=2 overflow-bit mismatch")
    }
  }
  if !saw_403 || !saw_404 {
    return Err("queue-overflow: queueSize=2 retained values mismatch")
  }
  println(
    "[queue-overflow] notification: handle=2 queue_size=2 value=40.3 overflow_bit=1 dropped=" +
    dropped2.to_string(),
  )
  println(
    "[queue-overflow] notification: handle=2 queue_size=2 value=40.4 overflow_bit=1 dropped=" +
    dropped2.to_string(),
  )
  println(
    "[queue-overflow] queue overflow observed: handle=1 queue_size=1 overflow_bit=0 dropped=" +
    dropped1.to_string() +
    " PASS",
  )
  println(
    "[queue-overflow] queue overflow observed: handle=2 queue_size=2 overflow_bit=1 dropped=" +
    dropped2.to_string() +
    " PASS",
  )

  // After the server consumed the queued notifications once, write a new
  // value and verify both monitored items resume delivering it.
  match write_temperature(connection, channel, session, handle, 41.5) {
    Err(e) => return Err("queue-overflow: recovery write: " + e)
    Ok(_) => ()
  }
  let recovery = match
    publish_request_and_read(
      connection, channel, session, handle, subscription_id, 5_000,
    ) {
    Err(e) => return Err("queue-overflow: recovery Publish: " + e)
    Ok(value) => value
  }
  let mut recovery_has1 = false
  let mut recovery_has2 = false
  for notification in recovery.notification.items {
    let status = notification.value.status_code.unwrap_or(0L)
    let value = match double_of_notification(notification) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    if value != 41.5 || (status & 0x80L) != 0L {
      return Err("queue-overflow: recovery notification value/bit mismatch")
    }
    if notification.client_handle == 1L {
      recovery_has1 = true
    } else if notification.client_handle == 2L {
      recovery_has2 = true
    } else {
      return Err("queue-overflow: recovery unexpected client handle")
    }
    println(
      "[queue-overflow] recovery notification: handle=" +
      notification.client_handle.to_string() +
      " value=41.5 overflow_bit=0 dropped=0",
    )
  }
  if !recovery_has1 || !recovery_has2 {
    return Err("queue-overflow: recovery did not cover both monitored items")
  }
  println(
    "[queue-overflow] recovery after server consume: wrote=41.5 received=2 overflow_bit=0 PASS",
  )
  println("[queue-overflow] queue overflow FailBack recovery PASS")

  // ---- Phase 4: discardOldest=false on the real queue path ----
  // OPC 10000-4 §5.13.1.5: when discardOldest is FALSE the last value added
  // to the queue is replaced with the new value and the new value gets the
  // Overflow bit set. Adding a third MonitoredItem with queueSize=2 and
  // discardOldest=false next to the existing discardOldest=true item lets the
  // same burst compare both policies: the true item keeps the two newest
  // values (50.3, 50.4), the false item keeps the oldest (50.1) and replaces
  // its tail with the newest (50.4).
  let item3 = match
    create_monitored_temperature(
      connection, channel, session, handle, subscription_id, 3L, 2L, false,
    ) {
    Err(e) => return Err("queue-overflow: item3 CreateMonitoredItems: " + e)
    Ok(value) => value
  }
  ignore(item3)
  println(
    "[queue-overflow] item3 created: handle=3 queue_size=2 discard_oldest=false sampling_interval=50.0",
  )
  let item3_initial = match
    publish_request_and_read(
      connection, channel, session, handle, subscription_id, 5_000,
    ) {
    Err(e) => return Err("queue-overflow: item3 initial Publish: " + e)
    Ok(value) => value
  }
  if item3_initial.notification.items.length() != 1 {
    return Err("queue-overflow: item3 initial Publish item count mismatch")
  }
  let item3_initial_item = item3_initial.notification.items[0]
  if item3_initial_item.client_handle != 3L {
    return Err("queue-overflow: item3 initial Publish handle mismatch")
  }
  let item3_initial_value = match double_of_notification(item3_initial_item) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let item3_initial_status = item3_initial_item.value.status_code.unwrap_or(0L)
  if item3_initial_value != 41.5 || (item3_initial_status & 0x80L) != 0L {
    return Err("queue-overflow: item3 initial sample mismatch")
  }
  println(
    "[queue-overflow] item3 initial: handle=3 value=41.5 overflow_bit=0 PASS",
  )

  let burst3 : Array[Double] = [50.1, 50.2, 50.3, 50.4]
  for value in burst3 {
    match write_temperature(connection, channel, session, handle, value) {
      Err(e) =>
        return Err(
          "queue-overflow: discardOldest burst write " +
          value.to_string() +
          ": " +
          e,
        )
      Ok(_) => ()
    }
    @transport.sleep_ms(10)
  }
  let policy_response = match
    publish_request_and_read(
      connection, channel, session, handle, subscription_id, 5_000,
    ) {
    Err(e) => return Err("queue-overflow: discardOldest Publish: " + e)
    Ok(value) => value
  }
  let item1_p4 : Array[(Double, Int64)] = []
  let item2_p4 : Array[(Double, Int64)] = []
  let item3_p4 : Array[(Double, Int64)] = []
  for notification in policy_response.notification.items {
    let status = notification.value.status_code.unwrap_or(0L)
    let value = match double_of_notification(notification) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    if notification.client_handle == 1L {
      item1_p4.push((value, status))
    } else if notification.client_handle == 2L {
      item2_p4.push((value, status))
    } else if notification.client_handle == 3L {
      item3_p4.push((value, status))
    } else {
      return Err("queue-overflow: discardOldest unexpected client handle")
    }
  }
  if item1_p4.length() != 1 ||
    item1_p4[0].0 != 50.4 ||
    (item1_p4[0].1 & 0x80L) != 0L {
    return Err("queue-overflow: queueSize=1 phase4 notification mismatch")
  }
  if item2_p4.length() != 2 ||
    item2_p4[0].0 != 50.3 ||
    item2_p4[1].0 != 50.4 ||
    (item2_p4[0].1 & 0x80L) == 0L ||
    (item2_p4[1].1 & 0x80L) == 0L {
    return Err("queue-overflow: discardOldest=true phase4 values mismatch")
  }
  if item3_p4.length() != 2 ||
    item3_p4[0].0 != 50.1 ||
    (item3_p4[0].1 & 0x80L) != 0L ||
    item3_p4[1].0 != 50.4 ||
    (item3_p4[1].1 & 0x80L) == 0L {
    return Err("queue-overflow: discardOldest=false phase4 values mismatch")
  }
  let dropped3 = burst3.length() - item3_p4.length()
  if dropped3 <= 0 {
    return Err("queue-overflow: discardOldest=false dropped count mismatch")
  }
  println(
    "[queue-overflow] discardOldest=false notification: handle=3 queue_size=2 value=50.1 overflow_bit=0 dropped=" +
    dropped3.to_string(),
  )
  println(
    "[queue-overflow] discardOldest=false notification: handle=3 queue_size=2 value=50.4 overflow_bit=1 dropped=" +
    dropped3.to_string(),
  )
  println(
    "[queue-overflow] discardOldest=false policy: oldest_kept=50.1 replaced_last=50.4 overflow_bit=1 dropped=" +
    dropped3.to_string() +
    " PASS",
  )
  println(
    "[queue-overflow] discard policy contrast: discardOldest=true keeps 50.3,50.4; discardOldest=false keeps 50.1,50.4 PASS",
  )

  // Recovery after the discardOldest=false round: write 51.5 and verify all
  // three monitored items deliver it with the Overflow bit clear.
  match write_temperature(connection, channel, session, handle, 51.5) {
    Err(e) => return Err("queue-overflow: discardOldest recovery write: " + e)
    Ok(_) => ()
  }
  let recovery2 = match
    publish_request_and_read(
      connection, channel, session, handle, subscription_id, 5_000,
    ) {
    Err(e) => return Err("queue-overflow: discardOldest recovery Publish: " + e)
    Ok(value) => value
  }
  let mut seen1 = false
  let mut seen2 = false
  let mut seen3 = false
  let mut received3 = 0
  for notification in recovery2.notification.items {
    let status = notification.value.status_code.unwrap_or(0L)
    let value = match double_of_notification(notification) {
      Err(e) => return Err(e)
      Ok(v) => v
    }
    if value != 51.5 || (status & 0x80L) != 0L {
      return Err("queue-overflow: discardOldest recovery value/bit mismatch")
    }
    received3 = received3 + 1
    if notification.client_handle == 1L {
      seen1 = true
    } else if notification.client_handle == 2L {
      seen2 = true
    } else if notification.client_handle == 3L {
      seen3 = true
    } else {
      return Err("queue-overflow: discardOldest recovery unexpected handle")
    }
    println(
      "[queue-overflow] discardOldest=false recovery notification: handle=" +
      notification.client_handle.to_string() +
      " value=51.5 overflow_bit=0",
    )
  }
  if !seen1 || !seen2 || !seen3 || received3 != 3 {
    return Err("queue-overflow: discardOldest recovery did not cover all items")
  }
  println(
    "[queue-overflow] discardOldest=false recovery after server consume: wrote=51.5 received=3 overflow_bit=0 PASS",
  )
  println("[queue-overflow] queue overflow discardOldest=false PASS")

  match
    delete_subscription_checked(
      connection, channel, session, handle, subscription_id,
    ) {
    Err(e) => return Err("queue-overflow: DeleteSubscriptions: " + e)
    Ok(_) => ()
  }
  println(
    "[queue-overflow] channel still usable after requeue overflow: subscription deleted PASS",
  )
  close_session(connection, channel, session, handle)
  connection.close()
  println("[queue-overflow] queue overflow FailBack PASS")
  Ok(())
}

///|
fn next_header(
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  timeout_hint : Int64,
) -> Result[@services.RequestHeader, String] {
  let header = match
    session.active_request_header(
      handle[0],
      timeout_hint,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  Ok(header)
}

///|
fn exchange(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  body : Array[Int32],
) -> Result[Array[Int32], String] {
  let frame = match channel.send_service(body) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let response = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  channel.accept_service_response(response)
}

///|
fn establish(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  endpoint : String,
  handle : Array[Int64],
) -> Result[Unit, String] {
  let hello = match channel.start() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(hello) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let ack = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match channel.accept_transport_response(ack) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let open_header = match
    @services.RequestHeader::anonymous(
      @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
      handle[0],
      10_000L,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  let open_request = match
    @services.OpenSecureChannelRequest::issue_none(open_header, 600_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let open_frame = match channel.open_channel(open_request) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(open_frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let open_response = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match channel.accept_open_response(open_response) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match session.begin_create_with_handle(handle[0]) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let create_header = match
    @services.RequestHeader::anonymous(
      @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
      handle[0],
      10_000L,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  let create = match
    @services.CreateSessionRequest::anonymous_none(
      create_header, "urn:moonbit:moon-opcua-client", "https://github.com/Duckweed-yhb/moon-opcua-client",
      "moon-opcua-client", endpoint, "moonbit-live-queue-overflow", 60_000.0, 16_777_216L,
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let create_body = match
    exchange(
      connection,
      channel,
      @services.encode_create_session_request(create),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (created, create_end) = match
    @services.decode_create_session_response(create_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if create_end != create_body.length() {
    return Err("queue-overflow: trailing CreateSessionResponse bytes")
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
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  let activate_body = match
    exchange(
      connection,
      channel,
      @services.encode_activate_session_request(activate),
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (activated, activate_end) = match
    @services.decode_activate_session_response(activate_body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if activate_end != activate_body.length() {
    return Err("queue-overflow: trailing ActivateSessionResponse bytes")
  }
  match session.accept_activation(activated) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(())
}

///|
fn create_subscription(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Result[Int64, String] {
  let header = match next_header(session, handle, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let request = match
    @services.CreateSubscriptionRequest::new(header, 800.0, 100, 1, 0, true, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_create_subscription_request(request),
    ) {
    Err(e) => return Err("queue-overflow: CreateSubscription transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match
    @services.decode_create_subscription_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() || response.response_header.service_result != 0L {
    return Err("queue-overflow: CreateSubscription rejected")
  }
  Ok(response.subscription_id)
}

///|
fn create_monitored_temperature(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
  client_handle : Int64,
  queue_size : Int64,
  discard_oldest : Bool,
) -> Result[Int64, String] {
  let header = match next_header(session, handle, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let monitored : @services.MonitoredItem = {
    client_handle,
    node_id: @uabinary.string_node_id(2, "Demo.Temperature").unwrap(),
    sampling_interval: 50.0,
    queue_size,
    discard_oldest,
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
    Ok(value) => value
  }
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_create_monitored_items_request(request),
    ) {
    Err(e) => return Err("queue-overflow: CreateMonitoredItems transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match
    @services.decode_create_monitored_items_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() ||
    response.results.length() != 1 ||
    response.results[0].status_code != 0L {
    return Err("queue-overflow: monitored item creation rejected")
  }
  Ok(response.results[0].monitored_item_id)
}

///|
fn write_temperature(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  value : Double,
) -> Result[Unit, String] {
  let header = match next_header(session, handle, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let node = @uabinary.string_node_id(2, "Demo.Temperature").unwrap()
  let data_value = @uabinary.data_value(
    Some(@uabinary.double_variant(value)),
    None,
  )
  let request = match
    @services.WriteRequest::new(header, [
      @services.write_value(node, data_value),
    ]) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let body = match
    exchange(connection, channel, @services.encode_write_request(request)) {
    Err(e) => return Err("Write transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_write_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() ||
    response.results.length() != 1 ||
    response.results[0] != 0L {
    return Err("Write rejected")
  }
  Ok(())
}

///|
fn double_of_notification(
  item : @services.MonitoredItemNotification,
) -> Result[Double, String] {
  match item.value.value {
    Some(@uabinary.Variant::Double(value)) => Ok(value)
    _ => Err("queue-overflow: expected a Double notification value")
  }
}

///|
fn publish_request_and_read(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
  timeout_ms : Int32,
) -> Result[@services.PublishResponse, String] {
  let header = match next_header(session, handle, 5_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.set_receive_timeout(timeout_ms) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let request : @services.PublishRequest = {
    request_header: header,
    acknowledgements: [],
  }
  let body = match
    exchange(connection, channel, @services.encode_publish_request(request)) {
    Err(e) => return Err("Publish transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_publish_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() {
    return Err("queue-overflow: trailing PublishResponse bytes")
  }
  match response.matches_subscription(subscription_id) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(response)
}

///|
fn send_publish_tracked(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  registry : @clientcore.PendingPublishRegistry,
  tag : String,
) -> Result[(Int64, Array[Int32]), String] {
  let header = match next_header(session, handle, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let request : @services.PublishRequest = {
    request_header: header,
    acknowledgements: [],
  }
  let body = @services.encode_publish_request(request)
  let frame = match channel.send_service(body) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match registry.mark_outstanding(header.request_handle, body, tag) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok((header.request_handle, body))
}

///|
fn expect_read_timeout(
  connection : @transport.TcpConnection,
) -> Result[Unit, String] {
  match connection.set_receive_timeout(150) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match connection.read_frame() {
    Ok(_) => Err("queue-overflow: expected the Publish read to time out")
    Err(error) =>
      if error.contains("timed out") {
        Ok(())
      } else {
        Err("queue-overflow: unexpected transport error: " + error)
      }
  }
}

///|
fn read_late_publish(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  subscription_id : Int64,
) -> Result[@services.PublishResponse, String] {
  match connection.set_receive_timeout(8_000) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let frame = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let body = match channel.accept_service_response(frame) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_publish_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() {
    return Err("queue-overflow: trailing late PublishResponse bytes")
  }
  match response.matches_subscription(subscription_id) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok(response)
}

///|
fn delete_subscription_checked(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
  subscription_id : Int64,
) -> Result[Unit, String] {
  let header = match next_header(session, handle, 10_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let request = match
    @services.DeleteSubscriptionsRequest::new(header, [subscription_id]) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let body = match
    exchange(
      connection,
      channel,
      @services.encode_delete_subscriptions_request(request),
    ) {
    Err(e) => return Err("transport: " + e)
    Ok(value) => value
  }
  let (response, end) = match
    @services.decode_delete_subscriptions_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() ||
    response.results.length() != 1 ||
    response.results[0] != 0L {
    return Err("DeleteSubscriptions rejected")
  }
  Ok(())
}

///|
fn close_session(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  session : @clientcore.ClientSession,
  handle : Array[Int64],
) -> Unit {
  let close = match
    session.begin_close(
      handle[0],
      10_000L,
      true,
      timestamp=@services.ua_datetime_from_unix_millis(
        @transport.wall_clock_ms(),
      ),
    ) {
    Err(_) => return
    Ok(value) => value
  }
  handle[0] = handle[0] + 1L
  let body = match
    exchange(connection, channel, @services.encode_close_session_request(close)) {
    Err(_) => return
    Ok(value) => value
  }
  match @services.decode_close_session_response(body, 0) {
    Err(_) => ()
    Ok((closed, _)) => ignore(session.accept_close(closed))
  }
}

///|
fn main {
  match run() {
    Err(reason) => {
      println("live queue-overflow failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
