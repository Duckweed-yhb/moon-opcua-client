///|
fn handles(items : Array[@services.MonitoredItemNotification]) -> Array[Int64] {
  let out : Array[Int64] = []
  for item in items {
    out.push(item.client_handle)
  }
  out
}

///|
fn fake_item(handle : Int64) -> @services.MonitoredItemNotification {
  let value : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(handle.to_double())),
    None,
  )
  { client_handle: handle, value, }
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

///|
test "requeue overflow fails back the excess cycle and keeps queued order" {
  let registry = PendingPublishRegistry::new(PublishTimeoutPolicy::Requeue, 1).unwrap()
  registry.mark_outstanding(10L, [1, 2, 3], "first").unwrap()
  registry.mark_outstanding(20L, [4, 5], "second").unwrap()
  ignore(registry.on_timeout(10L).unwrap())
  assert_eq(registry.requeued_count(), 1)
  assert_eq(registry.requeue_pending(), 1)
  match registry.on_timeout(20L) {
    Err(e) => assert_eq(e, "clientcore: requeue queue full")
    Ok(_) => abort("expected requeue overflow rejection")
  }
  // The excess cycle falls back: counted and no longer outstanding, while
  // the entry already in the replay queue keeps its order, tag and body.
  assert_eq(registry.failed_back_count(), 1)
  assert_eq(registry.pending_count(), 0)
  assert_eq(registry.requeue_pending(), 1)
  let replay = registry.take_requeue()
  assert_eq(replay.length(), 1)
  assert_eq(replay[0].handle, 10L)
  assert_eq(replay[0].tag, "first")
  assert_eq(replay[0].body, [1, 2, 3])
}
