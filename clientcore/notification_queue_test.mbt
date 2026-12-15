///|
/// Build one monitored-item notification for the given handle; the value only
/// has to be a well-formed DataValue, the queue logic keys on the handle.
fn test_item(handle : Int64) -> @services.MonitoredItemNotification {
  let value : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(handle.to_double())),
    None,
  )
  { client_handle: handle, value, }
}

///|
fn test_handles(
  items : Array[@services.MonitoredItemNotification],
) -> Array[Int64] {
  let out : Array[Int64] = []
  for item in items {
    out.push(item.client_handle)
  }
  out
}

///|
/// Render one enqueue outcome for exact assertions on the enum value.
fn push_name(outcome : @clientcore.QueuePush) -> String {
  match outcome {
    @clientcore.QueuePush::Enqueued => "Enqueued"
    @clientcore.QueuePush::DroppedOldest(count) =>
      "DroppedOldest(" + count.to_string() + ")"
  }
}

///|
/// Bucket-overflow rule from docs/evidence/2026-12-15-bucket-resident-loop/:
/// a full bucket drops only its own oldest item and leaves the other bucket
/// untouched.
test "full bucket drops its own oldest item and keeps other buckets intact" {
  let limits = @clientcore.NotificationLimits::new(2, 8).unwrap()
  let queue = @clientcore.BoundedNotificationQueue::new(limits)
  assert_eq(push_name(queue.enqueue(test_item(1L))), "Enqueued")
  assert_eq(push_name(queue.enqueue(test_item(1L))), "Enqueued")
  assert_eq(push_name(queue.enqueue(test_item(1L))), "DroppedOldest(1)")
  assert_eq(push_name(queue.enqueue(test_item(2L))), "Enqueued")
  assert_eq(push_name(queue.enqueue(test_item(2L))), "Enqueued")
  assert_eq(queue.dropped_oldest(), 1)
  assert_eq(queue.pending_count(), 4)
  assert_eq(test_handles(queue.drain()), [1L, 1L, 2L, 2L])
}

///|
/// Whole-batch rejection from docs/evidence/2026-12-15-bucket-resident-loop/:
/// a batch above the per-Publish cap fails as a whole and the pending count is
/// unchanged.
test "batch above the per-publish cap is rejected whole without enqueueing" {
  let limits = @clientcore.NotificationLimits::new(4, 1).unwrap()
  let queue = @clientcore.BoundedNotificationQueue::new(limits)
  assert_eq(push_name(queue.enqueue(test_item(3L))), "Enqueued")
  assert_eq(queue.pending_count(), 1)
  match queue.accept_batch([test_item(1L), test_item(1L)]) {
    Err(e) =>
      assert_eq(e, "clientcore: Publish batch 2 exceeds per-Publish cap 1")
    Ok(_) => abort("expected the batch above the cap to be rejected")
  }
  assert_eq(queue.pending_count(), 1)
  assert_eq(test_handles(queue.drain()), [3L])
}

///|
/// Cross-bucket order: buckets drain in registration order, each bucket in
/// FIFO order, and a batch never reorders an existing bucket.
test "accepted batches keep fifo order within and across buckets" {
  let limits = @clientcore.NotificationLimits::new(2, 5).unwrap()
  let queue = @clientcore.BoundedNotificationQueue::new(limits)
  assert_eq(
    queue.accept_batch([test_item(1L), test_item(2L), test_item(1L)]).unwrap(),
    0,
  )
  assert_eq(queue.accept_batch([test_item(2L)]).unwrap(), 0)
  assert_eq(queue.pending_count(), 4)
  assert_eq(test_handles(queue.drain()), [1L, 1L, 2L, 2L])
  assert_eq(queue.pending_count(), 0)
}
