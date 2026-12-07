///|
/// Bounded client-side notification buffer with explicit overflow policy.
///
/// Per-monitored-item queue overflow discards the oldest buffered item
/// (OPC UA queue semantics for `discardOldest=true`). A single Publish batch
/// above `max_notifications_per_publish` is rejected as a whole instead of
/// silently dropping cross-item events; the caller decides whether to resize
/// the subscription or fail the request.

///|
/// Queue and per-Publish notification ceilings.
#derive(Eq, Debug)
pub(all) struct NotificationLimits {
  max_queue_size : Int32
  max_notifications_per_publish : Int32
}

///|
/// Validate ceilings. Both must be at least one.
pub fn NotificationLimits::new(
  max_queue_size : Int32,
  max_notifications_per_publish : Int32,
) -> Result[NotificationLimits, String] {
  if max_queue_size < 1 {
    return Err("clientcore: queue size must be at least 1")
  }
  if max_notifications_per_publish < 1 {
    return Err("clientcore: per-Publish notification cap must be at least 1")
  }
  Ok({ max_queue_size, max_notifications_per_publish, })
}

///|
/// Outcome of enqueuing one notification.
#derive(Eq, Debug)
pub enum QueuePush {
  Enqueued
  DroppedOldest(Int32)
}

///|
/// FIFO buffer bounded by `NotificationLimits`.
pub struct BoundedNotificationQueue {
  limits : NotificationLimits
  buffer : Array[@services.MonitoredItemNotification]
  dropped_oldest : Array[Int32]
}

///|
/// Create an empty queue for the given limits.
pub fn BoundedNotificationQueue::new(
  limits : NotificationLimits,
) -> BoundedNotificationQueue {
  { limits, buffer: [], dropped_oldest: [0], }
}

///|
/// Number of buffered notifications not yet drained.
pub fn BoundedNotificationQueue::pending_count(
  self : BoundedNotificationQueue,
) -> Int32 {
  self.buffer.length()
}

///|
/// Total oldest items dropped by overflow so far.
pub fn BoundedNotificationQueue::dropped_oldest(
  self : BoundedNotificationQueue,
) -> Int32 {
  self.dropped_oldest[0]
}

///|
/// Enqueue one notification. When the per-item queue is full, the oldest
/// buffered item is discarded before the new one is accepted.
pub fn BoundedNotificationQueue::enqueue(
  self : BoundedNotificationQueue,
  item : @services.MonitoredItemNotification,
) -> QueuePush {
  if self.buffer.length() >= self.limits.max_queue_size {
    ignore(self.buffer.remove(0))
    self.dropped_oldest[0] = self.dropped_oldest[0] + 1
    self.buffer.push(item)
    QueuePush::DroppedOldest(self.dropped_oldest[0])
  } else {
    self.buffer.push(item)
    QueuePush::Enqueued
  }
}

///|
/// Accept one Publish batch. A batch above the per-Publish cap is rejected
/// whole; otherwise every item is enqueued under the per-item overflow rule.
/// Returns the number of oldest items dropped while enqueuing the batch.
pub fn BoundedNotificationQueue::accept_batch(
  self : BoundedNotificationQueue,
  batch : Array[@services.MonitoredItemNotification],
) -> Result[Int32, String] {
  if batch.length() > self.limits.max_notifications_per_publish {
    return Err(
      "clientcore: Publish batch " +
      batch.length().to_string() +
      " exceeds per-Publish cap " +
      self.limits.max_notifications_per_publish.to_string(),
    )
  }
  let before = self.dropped_oldest[0]
  for item in batch {
    ignore(self.enqueue(item))
  }
  Ok(self.dropped_oldest[0] - before)
}

///|
/// Remove and return all buffered notifications in FIFO order.
pub fn BoundedNotificationQueue::drain(
  self : BoundedNotificationQueue,
) -> Array[@services.MonitoredItemNotification] {
  let out : Array[@services.MonitoredItemNotification] = []
  for item in self.buffer {
    out.push(item)
  }
  while self.buffer.length() > 0 {
    ignore(self.buffer.remove(0))
  }
  out
}

///|
fn fake_item(handle : Int64) -> @services.MonitoredItemNotification {
  let value : @uabinary.DataValue = {
    value: Some(@uabinary.double_variant(handle.to_double())),
    status_code: None,
  }
  { client_handle: handle, value, }
}

///|
fn handles(items : Array[@services.MonitoredItemNotification]) -> Array[Int64] {
  let out : Array[Int64] = []
  for item in items {
    out.push(item.client_handle)
  }
  out
}

///|
test "limits reject non-positive ceilings" {
  assert_eq(
    NotificationLimits::new(0, 5),
    Err("clientcore: queue size must be at least 1"),
  )
  assert_eq(
    NotificationLimits::new(5, 0),
    Err("clientcore: per-Publish notification cap must be at least 1"),
  )
}

///|
test "per-item overflow discards the oldest buffered item" {
  let limits = NotificationLimits::new(2, 10).unwrap()
  let queue = BoundedNotificationQueue::new(limits)
  ignore(queue.enqueue(fake_item(1L)))
  ignore(queue.enqueue(fake_item(2L)))
  match queue.enqueue(fake_item(3L)) {
    QueuePush::DroppedOldest(count) => assert_eq(count, 1)
    _ => abort("expected an oldest drop")
  }
  assert_eq(queue.pending_count(), 2)
  let drained = queue.drain()
  assert_eq(handles(drained), [2L, 3L])
}

///|
test "batch above the per-Publish cap is rejected whole" {
  let limits = NotificationLimits::new(4, 2).unwrap()
  let queue = BoundedNotificationQueue::new(limits)
  let batch = [fake_item(1L), fake_item(2L), fake_item(3L)]
  match queue.accept_batch(batch) {
    Err(e) =>
      assert_eq(e, "clientcore: Publish batch 3 exceeds per-Publish cap 2")
    Ok(_) => abort("expected the oversized batch to be rejected")
  }
  assert_eq(queue.pending_count(), 0)
}

///|
test "accepted batch enqueues in order and reports drops" {
  let limits = NotificationLimits::new(2, 5).unwrap()
  let queue = BoundedNotificationQueue::new(limits)
  let dropped = queue
    .accept_batch([fake_item(1L), fake_item(2L), fake_item(3L)])
    .unwrap()
  assert_eq(dropped, 1)
  assert_eq(handles(queue.drain()), [2L, 3L])
}
