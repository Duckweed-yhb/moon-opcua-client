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
/// Maximum continuation-point token size accepted by the planner.
let max_continuation_point_bytes : Int32 = 65_535

///|
/// Byte-wise comparison of two continuation-point tokens.
fn same_continuation_point(a : Array[Int32], b : Array[Int32]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i in 0..<a.length() {
    if a[i] != b[i] {
      return false
    }
  }
  true
}

///|
/// Whether two continuation-point tokens are byte-identical. Servers may
/// legitimately return the same token on consecutive pages (the token is an
/// opaque handle, not a page number), so callers must not treat repetition as
/// a protocol error; the walk is bounded by `max_pages` and `max_references`.
pub fn continuation_points_equal(a : Array[Int32], b : Array[Int32]) -> Bool {
  same_continuation_point(a, b)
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
/// Validate and record a non-empty continuation point. Rejects oversized tokens
/// and empty tokens that accompany results. A token identical to an earlier
/// page is legal (servers may reuse one handle while references remain); the
/// walk cannot run away because `max_pages` and `max_references` are enforced
/// by `accept_next`.
fn BrowsePaginator::note_continuation(
  self : BrowsePaginator,
  point : Array[Int32],
  has_results : Bool,
) -> Result[Unit, String] {
  if point.length() == 0 {
    if has_results {
      return self.fail(
        "clientcore: continuation point is empty yet results were returned",
      )
    }
    return Ok(())
  }
  if point.length() > max_continuation_point_bytes {
    return self.fail("clientcore: continuation point exceeds 65535 bytes")
  }
  Ok(())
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
    match result.continuation_point {
      Some(cp) =>
        match self.note_continuation(cp, result.references.length() > 0) {
          Err(e) => return Err(e)
          Ok(_) => if cp.length() > 0 { self.pending.push(cp.copy()) }
        }
      None => ()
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
  if self.pending.length() == 0 {
    return self.fail("clientcore: no continuation point is pending")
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
    match result.continuation_point {
      Some(cp) =>
        match self.note_continuation(cp, result.references.length() > 0) {
          Err(e) => return Err(e)
          Ok(_) => if cp.length() > 0 { next_pending.push(cp.copy()) }
        }
      None => ()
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
