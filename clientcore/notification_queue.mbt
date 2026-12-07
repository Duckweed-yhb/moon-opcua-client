///|
/// Bounded client-side notification buffer with explicit overflow policy.
///
/// Notifications are bucketed per monitored item (`client_handle`). A full
/// bucket discards only its own oldest buffered item (OPC UA queue semantics
/// for `discardOldest=true`); other buckets are not evicted. A single Publish
/// batch above `max_notifications_per_publish` is rejected as a whole instead
/// of silently dropping cross-item events; the caller decides whether to
/// resize the subscription or fail the request.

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
/// FIFO buffers, one bucket per monitored item handle.
pub struct BoundedNotificationQueue {
  limits : NotificationLimits
  handles : Array[Int64]
  buckets : Array[Array[@services.MonitoredItemNotification]]
  dropped_oldest : Array[Int32]
}

///|
/// Create an empty queue for the given limits.
pub fn BoundedNotificationQueue::new(
  limits : NotificationLimits,
) -> BoundedNotificationQueue {
  { limits, handles: [], buckets: [], dropped_oldest: [0], }
}

///|
/// Index of the bucket for `handle`, or -1 when no bucket exists yet.
fn BoundedNotificationQueue::find_bucket(
  self : BoundedNotificationQueue,
  handle : Int64,
) -> Int32 {
  for i in 0..<self.handles.length() {
    if self.handles[i] == handle {
      return i
    }
  }
  -1
}

///|
/// Number of buffered notifications not yet drained across all buckets.
pub fn BoundedNotificationQueue::pending_count(
  self : BoundedNotificationQueue,
) -> Int32 {
  let mut total = 0
  for bucket in self.buckets {
    total = total + bucket.length()
  }
  total
}

///|
/// Total oldest items dropped by overflow so far.
pub fn BoundedNotificationQueue::dropped_oldest(
  self : BoundedNotificationQueue,
) -> Int32 {
  self.dropped_oldest[0]
}

///|
/// Enqueue one notification into its monitored-item bucket. When that bucket
/// is full, only its oldest buffered item is discarded before the new one is
/// accepted; other buckets keep their items.
pub fn BoundedNotificationQueue::enqueue(
  self : BoundedNotificationQueue,
  item : @services.MonitoredItemNotification,
) -> QueuePush {
  let idx = self.find_bucket(item.client_handle)
  let bucket : Array[@services.MonitoredItemNotification] = if idx < 0 {
    self.handles.push(item.client_handle)
    self.buckets.push([])
    self.buckets[self.buckets.length() - 1]
  } else {
    self.buckets[idx]
  }
  if bucket.length() >= self.limits.max_queue_size {
    ignore(bucket.remove(0))
    self.dropped_oldest[0] = self.dropped_oldest[0] + 1
    bucket.push(item)
    QueuePush::DroppedOldest(self.dropped_oldest[0])
  } else {
    bucket.push(item)
    QueuePush::Enqueued
  }
}

///|
/// Accept one Publish batch. A batch above the per-Publish cap is rejected
/// whole; otherwise every item is enqueued under the per-bucket overflow rule.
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
/// Remove and return all buffered notifications in bucket registration order,
/// each bucket in FIFO order.
pub fn BoundedNotificationQueue::drain(
  self : BoundedNotificationQueue,
) -> Array[@services.MonitoredItemNotification] {
  let out : Array[@services.MonitoredItemNotification] = []
  for bucket in self.buckets {
    for item in bucket {
      out.push(item)
    }
  }
  for bucket in self.buckets {
    while bucket.length() > 0 {
      ignore(bucket.remove(0))
    }
  }
  out
}

///|
/// What happens to an outstanding Publish when its deadline fires.
#derive(Eq, Debug)
pub enum PublishTimeoutPolicy {
  /// Keep the pending Publish cycle for reissue after the channel recovers;
  /// the host assigns a fresh request header when re-arming.
  Requeue
  /// Drop the timed-out request and return failure to the caller.
  FailBack
}

///|
/// Disposition recorded when an outstanding Publish times out.
#derive(Eq, Debug)
pub enum TimeoutDisposition {
  /// The cycle stayed pending and will be re-issued; carries the handle.
  Requeued(Int64)
  /// The cycle was dropped; failure returns to the caller; carries the handle.
  FailedBack(Int64)
}

///|
/// Tracks outstanding Publish cycles and applies the configured timeout
/// disposition. Transport-independent: the host owns the socket and clock.
pub struct PendingPublishRegistry {
  policy : PublishTimeoutPolicy
  outstanding : Array[Int64]
  requeued : Array[Int32]
  failed_back : Array[Int32]
}

///|
/// Create a registry under the given timeout policy.
pub fn PendingPublishRegistry::new(
  policy : PublishTimeoutPolicy,
) -> PendingPublishRegistry {
  { policy, outstanding: [], requeued: [0], failed_back: [0], }
}

///|
/// Index of an outstanding handle, or -1 when absent.
fn PendingPublishRegistry::find_outstanding(
  self : PendingPublishRegistry,
  handle : Int64,
) -> Int32 {
  for i in 0..<self.outstanding.length() {
    if self.outstanding[i] == handle {
      return i
    }
  }
  -1
}

///|
/// Record that a Publish cycle with the given request handle is outstanding.
/// Rejects negative and duplicate handles.
pub fn PendingPublishRegistry::mark_outstanding(
  self : PendingPublishRegistry,
  handle : Int64,
) -> Result[Unit, String] {
  if handle < 0L {
    return Err("clientcore: publish request handle cannot be negative")
  }
  if self.find_outstanding(handle) >= 0 {
    return Err("clientcore: publish request handle is already outstanding")
  }
  self.outstanding.push(handle)
  Ok(())
}

///|
/// Apply the timeout policy to a timed-out outstanding handle. `Requeue` keeps
/// it pending for reissue; `FailBack` removes it and counts a returned
/// failure. An unknown handle is rejected.
pub fn PendingPublishRegistry::on_timeout(
  self : PendingPublishRegistry,
  handle : Int64,
) -> Result[TimeoutDisposition, String] {
  let idx = self.find_outstanding(handle)
  if idx < 0 {
    return Err("clientcore: timed-out publish handle is not outstanding")
  }
  match self.policy {
    PublishTimeoutPolicy::Requeue => {
      self.requeued[0] = self.requeued[0] + 1
      Ok(TimeoutDisposition::Requeued(handle))
    }
    PublishTimeoutPolicy::FailBack => {
      ignore(self.outstanding.remove(idx))
      self.failed_back[0] = self.failed_back[0] + 1
      Ok(TimeoutDisposition::FailedBack(handle))
    }
  }
}

///|
/// Mark a cycle completed after its response arrived; remove it if present.
pub fn PendingPublishRegistry::complete(
  self : PendingPublishRegistry,
  handle : Int64,
) -> Unit {
  let idx = self.find_outstanding(handle)
  if idx >= 0 {
    ignore(self.outstanding.remove(idx))
  }
}

///|
/// Cycles currently awaiting a response.
pub fn PendingPublishRegistry::pending_count(
  self : PendingPublishRegistry,
) -> Int32 {
  self.outstanding.length()
}

///|
/// Cycles kept for reissue under the Requeue policy so far.
pub fn PendingPublishRegistry::requeued_count(
  self : PendingPublishRegistry,
) -> Int32 {
  self.requeued[0]
}

///|
/// Cycles dropped and failed back under the FailBack policy so far.
pub fn PendingPublishRegistry::failed_back_count(
  self : PendingPublishRegistry,
) -> Int32 {
  self.failed_back[0]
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
test "per-bucket overflow discards only that bucket's oldest item" {
  let limits = NotificationLimits::new(2, 10).unwrap()
  let queue = BoundedNotificationQueue::new(limits)
  ignore(queue.enqueue(fake_item(1L)))
  ignore(queue.enqueue(fake_item(1L)))
  ignore(queue.enqueue(fake_item(1L)))
  ignore(queue.enqueue(fake_item(2L)))
  ignore(queue.enqueue(fake_item(2L)))
  assert_eq(queue.pending_count(), 4)
  let drained = queue.drain()
  assert_eq(handles(drained), [1L, 1L, 2L, 2L])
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
test "accepted batch enqueues in order across buckets" {
  let limits = NotificationLimits::new(2, 5).unwrap()
  let queue = BoundedNotificationQueue::new(limits)
  let dropped = queue
    .accept_batch([fake_item(1L), fake_item(2L), fake_item(3L)])
    .unwrap()
  assert_eq(dropped, 0)
  assert_eq(handles(queue.drain()), [1L, 2L, 3L])
}

///|
test "requeue policy keeps the outstanding cycle after timeout" {
  let registry = PendingPublishRegistry::new(PublishTimeoutPolicy::Requeue)
  registry.mark_outstanding(10L).unwrap()
  match registry.on_timeout(10L).unwrap() {
    TimeoutDisposition::Requeued(handle) => assert_eq(handle, 10L)
    _ => abort("expected requeued")
  }
  assert_eq(registry.pending_count(), 1)
  assert_eq(registry.requeued_count(), 1)
  assert_eq(registry.failed_back_count(), 0)
}

///|
test "fail-back policy drops the cycle and counts the returned failure" {
  let registry = PendingPublishRegistry::new(PublishTimeoutPolicy::FailBack)
  registry.mark_outstanding(10L).unwrap()
  match registry.on_timeout(10L).unwrap() {
    TimeoutDisposition::FailedBack(handle) => assert_eq(handle, 10L)
    _ => abort("expected failed back")
  }
  assert_eq(registry.pending_count(), 0)
  assert_eq(registry.failed_back_count(), 1)
  assert_eq(registry.requeued_count(), 0)
}

///|
test "registry rejects negative, duplicate, and unknown handles" {
  let registry = PendingPublishRegistry::new(PublishTimeoutPolicy::Requeue)
  match registry.mark_outstanding(-1L) {
    Err(e) =>
      assert_eq(e, "clientcore: publish request handle cannot be negative")
    Ok(_) => abort("expected negative handle rejection")
  }
  registry.mark_outstanding(10L).unwrap()
  match registry.mark_outstanding(10L) {
    Err(e) =>
      assert_eq(e, "clientcore: publish request handle is already outstanding")
    Ok(_) => abort("expected duplicate handle rejection")
  }
  match registry.on_timeout(11L) {
    Err(e) =>
      assert_eq(e, "clientcore: timed-out publish handle is not outstanding")
    Ok(_) => abort("expected unknown handle rejection")
  }
}

///|
test "complete removes a completed cycle" {
  let registry = PendingPublishRegistry::new(PublishTimeoutPolicy::FailBack)
  registry.mark_outstanding(10L).unwrap()
  registry.complete(10L)
  assert_eq(registry.pending_count(), 0)
}
