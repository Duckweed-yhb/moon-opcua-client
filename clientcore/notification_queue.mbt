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

///|
/// One pending service request kept for either replay after reconnect or
/// fail-back to the caller. `tag` attributes a later response back to the
/// original request; `body` is the encoded service request preserved for
/// re-issue.
#derive(Eq, Debug)
pub(all) struct RequeueEntry {
  handle : Int64
  tag : String
  body : Array[Int32]
}

///|
/// Tracks outstanding Publish cycles and applies the configured timeout
/// disposition. Transport-independent: the host owns the socket and clock.
pub struct PendingPublishRegistry {
  policy : PublishTimeoutPolicy
  outstanding : Array[RequeueEntry]
  requeue : Array[RequeueEntry]
  max_requeue : Int32
  requeued : Array[Int32]
  failed_back : Array[Int32]
}

///|
/// Create a registry under the given timeout policy. `max_requeue` bounds the
/// ordered replay queue; it must be at least one.
pub fn PendingPublishRegistry::new(
  policy : PublishTimeoutPolicy,
  max_requeue : Int32,
) -> Result[PendingPublishRegistry, String] {
  if max_requeue < 1 {
    return Err("clientcore: requeue capacity must be at least 1")
  }
  Ok({
    policy,
    outstanding: [],
    requeue: [],
    max_requeue,
    requeued: [0],
    failed_back: [0],
  })
}

///|
/// Create a registry under the `Requeue` policy with the given replay queue
/// bound. Kept as a host-side factory so callers do not have to construct the
/// policy enum across the package boundary.
pub fn PendingPublishRegistry::new_requeue(
  max_requeue : Int32,
) -> Result[PendingPublishRegistry, String] {
  PendingPublishRegistry::new(PublishTimeoutPolicy::Requeue, max_requeue)
}

///|
/// Index of an outstanding handle, or -1 when absent.
fn PendingPublishRegistry::find_outstanding(
  self : PendingPublishRegistry,
  handle : Int64,
) -> Int32 {
  for i in 0..<self.outstanding.length() {
    if self.outstanding[i].handle == handle {
      return i
    }
  }
  -1
}

///|
/// Record that a Publish cycle is outstanding, carrying its encoded request
/// body and attribution tag. Rejects negative and duplicate handles.
pub fn PendingPublishRegistry::mark_outstanding(
  self : PendingPublishRegistry,
  handle : Int64,
  body : Array[Int32],
  tag : String,
) -> Result[Unit, String] {
  if handle < 0L {
    return Err("clientcore: publish request handle cannot be negative")
  }
  if self.find_outstanding(handle) >= 0 {
    return Err("clientcore: publish request handle is already outstanding")
  }
  self.outstanding.push({ handle, tag, body, })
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
      if self.requeue.length() >= self.max_requeue {
        return Err("clientcore: requeue queue full")
      }
      let entry = self.outstanding[idx]
      ignore(self.outstanding.remove(idx))
      self.requeue.push(entry)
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
/// Drain the ordered replay queue after a successful reconnect. The host
/// re-arms each entry with a fresh request handle, re-issues it in this order,
/// and attributes the response back through the entry tag.
pub fn PendingPublishRegistry::take_requeue(
  self : PendingPublishRegistry,
) -> Array[RequeueEntry] {
  let out : Array[RequeueEntry] = []
  for entry in self.requeue {
    out.push(entry)
  }
  while self.requeue.length() > 0 {
    ignore(self.requeue.remove(0))
  }
  out
}

///|
/// Attribution tag recorded for an outstanding handle, if present.
pub fn PendingPublishRegistry::entry_tag(
  self : PendingPublishRegistry,
  handle : Int64,
) -> String? {
  let idx = self.find_outstanding(handle)
  if idx < 0 {
    return None
  }
  Some(self.outstanding[idx].tag)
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
/// Cycles waiting in the ordered replay queue.
pub fn PendingPublishRegistry::requeue_pending(
  self : PendingPublishRegistry,
) -> Int32 {
  self.requeue.length()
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
test "requeue replay preserves order and attributes responses by tag" {
  let registry = PendingPublishRegistry::new(PublishTimeoutPolicy::Requeue, 5).unwrap()
  registry.mark_outstanding(10L, [1], "a").unwrap()
  registry.mark_outstanding(20L, [2], "b").unwrap()
  registry.mark_outstanding(30L, [3], "c").unwrap()
  ignore(registry.on_timeout(10L).unwrap())
  ignore(registry.on_timeout(20L).unwrap())
  ignore(registry.on_timeout(30L).unwrap())
  assert_eq(registry.pending_count(), 0)
  assert_eq(registry.requeue_pending(), 3)
  let replay = registry.take_requeue()
  assert_eq(replay.map(fn(e) { e.tag }), ["a", "b", "c"])
  assert_eq(replay.map(fn(e) { e.handle }), [10L, 20L, 30L])
  assert_eq(registry.requeue_pending(), 0)
  // The host re-arms the first entry under a fresh handle after reconnect;
  // the response arriving on that new handle keeps the original tag.
  let first = replay[0]
  registry.mark_outstanding(11L, first.body, first.tag).unwrap()
  assert_eq(registry.entry_tag(11L), Some("a"))
  registry.complete(11L)
  assert_eq(registry.entry_tag(11L), None)
}

///|
test "new_requeue factory builds a Requeue registry and keeps capacity bound" {
  let registry = PendingPublishRegistry::new_requeue(3).unwrap()
  registry.mark_outstanding(7L, [9], "x").unwrap()
  match registry.on_timeout(7L).unwrap() {
    TimeoutDisposition::Requeued(handle) => assert_eq(handle, 7L)
    _ => abort("expected requeued")
  }
  assert_eq(registry.requeued_count(), 1)
  let below_one_err = match PendingPublishRegistry::new_requeue(0) {
    Err(_) => true
    Ok(_) => false
  }
  assert_eq(below_one_err, true)
}

///|
test "a re-armed cycle that times out again stays in the replay queue" {
  let registry = PendingPublishRegistry::new(PublishTimeoutPolicy::Requeue, 5).unwrap()
  registry.mark_outstanding(10L, [1], "a").unwrap()
  ignore(registry.on_timeout(10L).unwrap())
  let replay = registry.take_requeue()
  registry.mark_outstanding(11L, replay[0].body, replay[0].tag).unwrap()
  match registry.on_timeout(11L).unwrap() {
    TimeoutDisposition::Requeued(handle) => assert_eq(handle, 11L)
    _ => abort("expected requeued")
  }
  assert_eq(registry.requeued_count(), 2)
  assert_eq(registry.requeue_pending(), 1)
}

///|
test "fail-back drops the cycle and counts the returned failure" {
  let registry = PendingPublishRegistry::new(PublishTimeoutPolicy::FailBack, 5).unwrap()
  registry.mark_outstanding(10L, [1], "a").unwrap()
  match registry.on_timeout(10L).unwrap() {
    TimeoutDisposition::FailedBack(handle) => assert_eq(handle, 10L)
    _ => abort("expected failed back")
  }
  assert_eq(registry.pending_count(), 0)
  assert_eq(registry.failed_back_count(), 1)
  assert_eq(registry.requeued_count(), 0)
}

///|
test "mixed requeue and fail-back dispositions are counted separately" {
  let requeue = PendingPublishRegistry::new(PublishTimeoutPolicy::Requeue, 5).unwrap()
  let back = PendingPublishRegistry::new(PublishTimeoutPolicy::FailBack, 5).unwrap()
  requeue.mark_outstanding(10L, [1], "a").unwrap()
  back.mark_outstanding(20L, [2], "b").unwrap()
  ignore(requeue.on_timeout(10L).unwrap())
  ignore(back.on_timeout(20L).unwrap())
  assert_eq(requeue.requeued_count(), 1)
  assert_eq(requeue.failed_back_count(), 0)
  assert_eq(back.failed_back_count(), 1)
  assert_eq(back.requeued_count(), 0)
}

///|
test "requeue queue rejects overflow beyond its capacity" {
  let registry = PendingPublishRegistry::new(PublishTimeoutPolicy::Requeue, 1).unwrap()
  registry.mark_outstanding(10L, [1], "a").unwrap()
  registry.mark_outstanding(20L, [2], "b").unwrap()
  ignore(registry.on_timeout(10L).unwrap())
  match registry.on_timeout(20L) {
    Err(e) => assert_eq(e, "clientcore: requeue queue full")
    Ok(_) => abort("expected requeue overflow rejection")
  }
  assert_eq(registry.requeue_pending(), 1)
}

///|
test "registry rejects negative, duplicate, and unknown handles" {
  let registry = PendingPublishRegistry::new(PublishTimeoutPolicy::Requeue, 5).unwrap()
  match registry.mark_outstanding(-1L, [1], "a") {
    Err(e) =>
      assert_eq(e, "clientcore: publish request handle cannot be negative")
    Ok(_) => abort("expected negative handle rejection")
  }
  registry.mark_outstanding(10L, [1], "a").unwrap()
  match registry.mark_outstanding(10L, [1], "a") {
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
  let registry = PendingPublishRegistry::new(PublishTimeoutPolicy::FailBack, 5).unwrap()
  registry.mark_outstanding(10L, [1], "a").unwrap()
  registry.complete(10L)
  assert_eq(registry.pending_count(), 0)
}

///|
test "constructor rejects a requeue capacity below one" {
  match PendingPublishRegistry::new(PublishTimeoutPolicy::Requeue, 0) {
    Err(e) => assert_eq(e, "clientcore: requeue capacity must be at least 1")
    Ok(_) => abort("expected capacity rejection")
  }
}
