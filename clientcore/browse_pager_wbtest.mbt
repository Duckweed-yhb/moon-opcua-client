///|
fn browse_next_response(
  references : Array[@services.ReferenceDescription],
  continuation_point : Array[Int32]?,
  status_code : Int64,
) -> @services.BrowseNextResponse {
  {
    response_header: {
      timestamp: 0L,
      request_handle: 2L,
      service_result: 0L,
      string_table: [],
    },
    results: [{ status_code, continuation_point, references, }],
    diagnostics: [],
  }
}

///|
fn browse_response(
  references : Array[@services.ReferenceDescription],
  continuation_point : Array[Int32]?,
) -> @services.BrowseResponse {
  {
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
    results: [{ status_code: 0L, continuation_point, references, }],
    diagnostics: [],
  }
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
    response_header: {
      timestamp: 0L,
      request_handle: 2L,
      service_result: 0L,
      string_table: [],
    },
    results: [
      { status_code: 0L, continuation_point: None, references: [], },
      { status_code: 0L, continuation_point: None, references: [], },
    ],
    diagnostics: [],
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
    response_header: {
      timestamp: 0L,
      request_handle: 3L,
      service_result: 0L,
      string_table: [],
    },
    results: [{ status_code: 0L, continuation_point: None, references: [], }],
    diagnostics: [],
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
      string_table: [],
    },
    results: [],
    diagnostics: [],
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
    response_header: {
      timestamp: 0L,
      request_handle: 3L,
      service_result: 0L,
      string_table: [],
    },
    results: [
      { status_code: 0x804A_0000L, continuation_point: None, references: [], },
    ],
    diagnostics: [],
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
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
    results: [
      { status_code: 0x8034_0000L, continuation_point: None, references: [], },
    ],
    diagnostics: [],
  }
  assert_eq(
    paginator.begin_browse(failed),
    Err("clientcore: Browse result failed with StatusCode 2150891520"),
  )
}
