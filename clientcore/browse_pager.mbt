///|
/// Transport-independent paged Browse planner.
///
/// OPC UA Browse answers can be split across several responses when a node
/// has more references than `maxReferencesPerNode`. The server returns a
/// continuation point per unfinished result; the client consumes it with
/// BrowseNext (TypeId 533) until every branch has no pending cursor.
///
/// This planner keeps the continuation points bound to their original result
/// order, accumulates references, and enforces two explicit caps: the maximum
/// number of BrowseNext rounds and the maximum accumulated reference count.
/// It performs no socket I/O: the host issues the requests produced here and
/// feeds decoded Browse/BrowseNext responses back in.

///|
/// Explicit decode-time caps for one paged Browse walk.
#derive(Eq, Debug)
pub(all) struct PagedBrowseLimits {
  max_pages : Int32
  max_references : Int32
}

///|
/// Validate limits before they guard a browse walk.
pub fn PagedBrowseLimits::new(
  max_pages : Int32,
  max_references : Int32,
) -> Result[PagedBrowseLimits, String] {
  if max_pages < 1 {
    return Err("clientcore: maximum page count must be at least 1")
  }
  if max_references < 1 {
    return Err("clientcore: maximum reference count must be at least 1")
  }
  Ok({ max_pages, max_references, })
}

///|
/// State machine that walks one paged Browse result set.
pub struct BrowsePaginator {
  limits : PagedBrowseLimits
  pages : Array[Int32]
  pending : Array[Array[Int32]]
  references : Array[@services.ReferenceDescription]
  released : Array[Bool]
  failed : Array[String?]
}

///|
/// Start a planner with the supplied limits.
pub fn BrowsePaginator::new(limits : PagedBrowseLimits) -> BrowsePaginator {
  {
    limits,
    pages: [0],
    pending: [],
    references: [],
    released: [false],
    failed: [None],
  }
}

///|
/// Number of Browse/BrowseNext rounds consumed so far.
pub fn BrowsePaginator::pages_used(self : BrowsePaginator) -> Int32 {
  self.pages[0]
}

///|
/// Accumulated reference count across every consumed page.
pub fn BrowsePaginator::reference_count(self : BrowsePaginator) -> Int32 {
  self.references.length()
}

///|
/// Number of continuation points still awaiting a BrowseNext round.
pub fn BrowsePaginator::pending_count(self : BrowsePaginator) -> Int32 {
  self.pending.length()
}

///|
/// Whether at least one branch still holds a server continuation point.
pub fn BrowsePaginator::has_more(self : BrowsePaginator) -> Bool {
  self.pending.length() > 0 && !self.released[0]
}

///|
/// Snapshot of references accumulated so far.
pub fn BrowsePaginator::references(
  self : BrowsePaginator,
) -> Array[@services.ReferenceDescription] {
  self.references.copy()
}

///|
/// Last terminal planner error, if any.
pub fn BrowsePaginator::error(self : BrowsePaginator) -> String? {
  self.failed[0]
}

///|
/// Install the first BrowseResponse. Validates the service and per-result
/// status, applies the reference cap, and records indexed continuation points.
pub fn BrowsePaginator::begin_browse(
  self : BrowsePaginator,
  response : @services.BrowseResponse,
) -> Result[Unit, String] {
  match self.failed[0] {
    Some(reason) => return Err(reason)
    None => ()
  }
  if self.pages[0] != 0 {
    return Err("clientcore: paged browse has already started")
  }
  if response.response_header.service_result != 0L {
    return self.fail(
      "clientcore: Browse service returned bad StatusCode " +
      response.response_header.service_result.to_string(),
    )
  }
  for result in response.results {
    if result.status_code != 0L {
      return self.fail(
        "clientcore: Browse result failed with StatusCode " +
        result.status_code.to_string(),
      )
    }
    if self.references.length() + result.references.length() >
      self.limits.max_references {
      return self.fail(
        "clientcore: paged browse exceeds accumulated reference limit " +
        self.limits.max_references.to_string(),
      )
    }
    for reference in result.references {
      self.references.push(reference)
    }
    match result.continuation_point {
      Some(cp) if !cp.is_empty() => self.pending.push(cp.copy())
      _ => ()
    }
  }
  self.pages[0] = 1
  Ok(())
}

///|
/// Build the next BrowseNextRequest that continues every pending branch.
/// The returned request keeps the pending continuation points in the order
/// recorded from the Browse results.
pub fn BrowsePaginator::next_continuation(
  self : BrowsePaginator,
  header : @services.RequestHeader,
) -> Result[@services.BrowseNextRequest, String] {
  match self.failed[0] {
    Some(reason) => return Err(reason)
    None => ()
  }
  if self.released[0] {
    return Err(
      "clientcore: continuation points were released; no continuation remains",
    )
  }
  if self.pending.length() == 0 {
    return Err("clientcore: no continuation point to continue")
  }
  if self.pages[0] >= self.limits.max_pages {
    return self.fail_value(
      "clientcore: paged browse exceeds maximum page limit " +
      self.limits.max_pages.to_string(),
    )
  }
  if self.references.length() >= self.limits.max_references {
    return self.fail_value(
      "clientcore: paged browse exceeds accumulated reference limit " +
      self.limits.max_references.to_string(),
    )
  }
  @services.BrowseNextRequest::new(header, false, self.pending.copy())
}

///|
/// Consume one BrowseNextResponse. Results must align positionally with the
/// continuation points sent in the preceding request. A non-zero result
/// StatusCode fails the walk; that is how an invalid or expired continuation
/// point is surfaced safely instead of being silently skipped.
pub fn BrowsePaginator::accept_next(
  self : BrowsePaginator,
  response : @services.BrowseNextResponse,
) -> Result[Unit, String] {
  match self.failed[0] {
    Some(reason) => return Err(reason)
    None => ()
  }
  if response.response_header.service_result != 0L {
    return self.fail(
      "clientcore: BrowseNext service returned bad StatusCode " +
      response.response_header.service_result.to_string(),
    )
  }
  if response.results.length() != self.pending.length() {
    return self.fail(
      "clientcore: BrowseNext result count " +
      response.results.length().to_string() +
      " does not match continuation point count " +
      self.pending.length().to_string(),
    )
  }
  let next_pending : Array[Array[Int32]] = []
  for i in 0..<response.results.length() {
    let result = response.results[i]
    if result.status_code != 0L {
      return self.fail(
        "clientcore: BrowseNext result " +
        i.to_string() +
        " failed with StatusCode " +
        result.status_code.to_string() +
        "; the continuation point may be invalid or expired",
      )
    }
    if self.references.length() + result.references.length() >
      self.limits.max_references {
      return self.fail(
        "clientcore: paged browse exceeds accumulated reference limit " +
        self.limits.max_references.to_string(),
      )
    }
    for reference in result.references {
      self.references.push(reference)
    }
    match result.continuation_point {
      Some(cp) if !cp.is_empty() => next_pending.push(cp.copy())
      _ => ()
    }
  }
  self.pending.clear()
  for cp in next_pending {
    self.pending.push(cp)
  }
  self.pages[0] = self.pages[0] + 1
  Ok(())
}

///|
/// Validate the BrowseNext response for a release request. A release clears
/// server-side cursors; a non-zero service or per-result StatusCode means the
/// server did not free the resources, which the caller must surface instead
/// of treating the walk as clean.
pub fn BrowsePaginator::accept_release(
  self : BrowsePaginator,
  response : @services.BrowseNextResponse,
) -> Result[Unit, String] {
  if response.response_header.service_result != 0L {
    return self.fail(
      "clientcore: release service returned bad StatusCode " +
      response.response_header.service_result.to_string(),
    )
  }
  for i in 0..<response.results.length() {
    let result = response.results[i]
    if result.status_code != 0L {
      return self.fail(
        "clientcore: release result " +
        i.to_string() +
        " failed with StatusCode " +
        result.status_code.to_string(),
      )
    }
  }
  Ok(())
}

///|
/// Build a BrowseNextRequest that explicitly releases every pending
/// continuation point. Released cursors are dropped locally; the host still
/// exchanges the release request and decodes its response.
pub fn BrowsePaginator::release_request(
  self : BrowsePaginator,
  header : @services.RequestHeader,
) -> Result[@services.BrowseNextRequest, String] {
  match self.failed[0] {
    Some(reason) => return Err(reason)
    None => ()
  }
  if self.pending.length() == 0 {
    return Err("clientcore: no continuation point to release")
  }
  let request = match
    @services.BrowseNextRequest::new(header, true, self.pending.copy()) {
    Err(e) => return self.fail_value(e)
    Ok(value) => value
  }
  self.pending.clear()
  self.released[0] = true
  Ok(request)
}

///|
fn BrowsePaginator::fail(
  self : BrowsePaginator,
  reason : String,
) -> Result[Unit, String] {
  self.failed[0] = Some(reason)
  Err(reason)
}

///|
fn[T] BrowsePaginator::fail_value(
  self : BrowsePaginator,
  reason : String,
) -> Result[T, String] {
  self.failed[0] = Some(reason)
  Err(reason)
}

///|
fn fixture_reference(name : String) -> @services.ReferenceDescription {
  {
    reference_type_id: @uabinary.numeric_node_id(0, 35L).unwrap(),
    is_forward: true,
    node_id: {
      node_id: @uabinary.string_node_id(2, name).unwrap(),
      namespace_uri: None,
      server_index: None,
    },
    browse_name: { namespace_index: 0, name, },
    display_name: { locale: None, text: Some(name), },
    node_class: 1L,
    type_definition: {
      node_id: @uabinary.numeric_node_id(0, 58L).unwrap(),
      namespace_uri: None,
      server_index: None,
    },
  }
}

///|
fn browse_response(
  references : Array[@services.ReferenceDescription],
  continuation_point : Array[Int32]?,
) -> @services.BrowseResponse {
  {
    response_header: { timestamp: 0L, request_handle: 1L, service_result: 0L, },
    results: [{ status_code: 0L, continuation_point, references, }],
  }
}

///|
fn browse_next_response(
  references : Array[@services.ReferenceDescription],
  continuation_point : Array[Int32]?,
  status_code : Int64,
) -> @services.BrowseNextResponse {
  {
    response_header: { timestamp: 0L, request_handle: 2L, service_result: 0L, },
    results: [{ status_code, continuation_point, references, }],
  }
}

///|
test "paged browse walks two pages and accumulates references in order" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([1])))
  .unwrap()
  assert_eq(paginator.reference_count(), 1)
  assert_eq(paginator.pending_count(), 1)
  assert_true(paginator.has_more())

  let header = @services.RequestHeader::anonymous(0L, 9L, 5000L).unwrap()
  let request = paginator.next_continuation(header).unwrap()
  assert_false(request.release_continuation_points)
  assert_eq(request.continuation_points, [[1]])

  paginator
  .accept_next(browse_next_response([fixture_reference("B")], None, 0L))
  .unwrap()
  assert_false(paginator.has_more())
  assert_eq(paginator.pages_used(), 2)
  let names = paginator.references().map(item => item.browse_name.name)
  assert_eq(names, ["A", "B"])
}

///|
test "paged browse stops at the maximum page limit" {
  let limits = PagedBrowseLimits::new(1, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([7])))
  .unwrap()
  let header = @services.RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  assert_eq(
    paginator.next_continuation(header),
    Err("clientcore: paged browse exceeds maximum page limit 1"),
  )
  assert_eq(
    paginator.error(),
    Some("clientcore: paged browse exceeds maximum page limit 1"),
  )
}

///|
test "paged browse enforces the accumulated reference cap" {
  let limits = PagedBrowseLimits::new(4, 1).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([2])))
  .unwrap()
  assert_eq(
    paginator.accept_next(
      browse_next_response([fixture_reference("B")], None, 0L),
    ),
    Err("clientcore: paged browse exceeds accumulated reference limit 1"),
  )
  assert_eq(paginator.reference_count(), 1)
}

///|
test "invalid continuation point fails the walk without dropping references" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([3])))
  .unwrap()
  // Bad_ContinuationPointInvalid-style non-zero status from the server.
  let result = paginator.accept_next(
    browse_next_response([fixture_reference("B")], None, 0x80AB_0000L),
  )
  assert_true(result is Err(_))
  assert_eq(paginator.reference_count(), 1)
  assert_true(paginator.error() is Some(_))
}

///|
test "BrowseNext cardinality mismatch is rejected" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([4, 5])))
  .unwrap()
  // Response carries two results while only one continuation point was sent.
  let mismatched : @services.BrowseNextResponse = {
    response_header: { timestamp: 0L, request_handle: 2L, service_result: 0L, },
    results: [
      { status_code: 0L, continuation_point: None, references: [], },
      { status_code: 0L, continuation_point: None, references: [], },
    ],
  }
  assert_eq(
    paginator.accept_next(mismatched),
    Err(
      "clientcore: BrowseNext result count 2 does not match continuation point count 1",
    ),
  )
}

///|
test "release request drops pending continuation points" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([8])))
  .unwrap()
  let header = @services.RequestHeader::anonymous(0L, 3L, 1000L).unwrap()
  let release = paginator.release_request(header).unwrap()
  assert_true(release.release_continuation_points)
  assert_eq(release.continuation_points, [[8]])
  assert_false(paginator.has_more())
  assert_eq(
    paginator.release_request(header),
    Err("clientcore: no continuation point to release"),
  )
}

///|
test "release acceptance accepts a clean release response" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([8])))
  .unwrap()
  let header = @services.RequestHeader::anonymous(0L, 3L, 1000L).unwrap()
  ignore(paginator.release_request(header).unwrap())
  let release_ok : @services.BrowseNextResponse = {
    response_header: { timestamp: 0L, request_handle: 3L, service_result: 0L, },
    results: [{ status_code: 0L, continuation_point: None, references: [], }],
  }
  assert_eq(paginator.accept_release(release_ok), Ok(()))
}

///|
test "release acceptance rejects a failed service result" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([8])))
  .unwrap()
  let release_failed : @services.BrowseNextResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 3L,
      service_result: 0x8025_0000L,
    },
    results: [],
  }
  assert_eq(
    paginator.accept_release(release_failed),
    Err("clientcore: release service returned bad StatusCode 2149908480"),
  )
}

///|
test "release acceptance rejects a per-result bad status" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([8])))
  .unwrap()
  let release_bad_result : @services.BrowseNextResponse = {
    response_header: { timestamp: 0L, request_handle: 3L, service_result: 0L, },
    results: [
      { status_code: 0x804A_0000L, continuation_point: None, references: [], },
    ],
  }
  assert_eq(
    paginator.accept_release(release_bad_result),
    Err("clientcore: release result 0 failed with StatusCode 2152333312"),
  )
}

///|
test "initial Browse rejects a failed result status" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  let failed : @services.BrowseResponse = {
    response_header: { timestamp: 0L, request_handle: 1L, service_result: 0L, },
    results: [
      { status_code: 0x8034_0000L, continuation_point: None, references: [], },
    ],
  }
  assert_eq(
    paginator.begin_browse(failed),
    Err("clientcore: Browse result failed with StatusCode 2150891520"),
  )
}
