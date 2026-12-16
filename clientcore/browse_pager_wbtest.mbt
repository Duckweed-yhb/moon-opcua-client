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

///|
test "three pages walk until the continuation point clears" {
  let limits = PagedBrowseLimits::new(8, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([1])))
  .unwrap()
  let header = @services.RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  ignore(paginator.next_continuation(header).unwrap())
  paginator
  .accept_next(browse_next_response([fixture_reference("B")], Some([2]), 0L))
  .unwrap()
  assert_true(paginator.has_more())
  let request = paginator.next_continuation(header).unwrap()
  assert_eq(request.continuation_points, [[2]])
  paginator
  .accept_next(browse_next_response([fixture_reference("C")], None, 0L))
  .unwrap()
  assert_false(paginator.has_more())
  assert_eq(paginator.pages_used(), 3)
  assert_eq(paginator.reference_count(), 3)
  assert_eq(paginator.references().map(r => r.browse_name.name), ["A", "B", "C"])
}

///|
test "empty continuation point with results is rejected with exact error" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  assert_eq(
    paginator.begin_browse(browse_response([fixture_reference("A")], Some([]))),
    Err("clientcore: continuation point is empty yet results were returned"),
  )
  assert_eq(
    paginator.error(),
    Some("clientcore: continuation point is empty yet results were returned"),
  )
}

///|
test "empty continuation point without results ends the walk cleanly" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator.begin_browse(browse_response([], Some([]))).unwrap()
  assert_false(paginator.has_more())
  assert_eq(paginator.pending_count(), 0)
  assert_eq(
    paginator.next_continuation(
      @services.RequestHeader::anonymous(0L, 1L, 1000L).unwrap(),
    ),
    Err("clientcore: no continuation point to continue"),
  )
}

///|
test "oversized continuation point is rejected by the paginator" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  let huge : Array[Int32] = []
  for i in 0..<65_536 {
    huge.push(i & 0xFF)
  }
  assert_eq(
    paginator.begin_browse(
      browse_response([fixture_reference("A")], Some(huge)),
    ),
    Err("clientcore: continuation point exceeds 65535 bytes"),
  )
}

///|
test "same continuation point on consecutive pages is accepted" {
  let limits = PagedBrowseLimits::new(8, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([7])))
  .unwrap()
  paginator
  .accept_next(browse_next_response([fixture_reference("B")], Some([7]), 0L))
  .unwrap()
  assert_eq(paginator.pages_used(), 2)
  assert_eq(paginator.reference_count(), 2)
  assert_eq(paginator.has_more(), true)
  assert_eq(continuation_points_equal([7], [7]), true)
  assert_eq(continuation_points_equal([7], [8]), false)
}

///|
test "accept_next without a pending continuation point is rejected" {
  let limits = PagedBrowseLimits::new(4, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], None))
  .unwrap()
  assert_eq(
    paginator.accept_next(
      browse_next_response([fixture_reference("B")], None, 0L),
    ),
    Err("clientcore: no continuation point is pending"),
  )
}

///|
test "empty continuation point in BrowseNext with results is rejected" {
  let limits = PagedBrowseLimits::new(8, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  paginator
  .begin_browse(browse_response([fixture_reference("A")], Some([3])))
  .unwrap()
  assert_eq(
    paginator.accept_next(
      browse_next_response([fixture_reference("B")], Some([]), 0L),
    ),
    Err("clientcore: continuation point is empty yet results were returned"),
  )
}

///|
test "multiple pending continuation points keep their order across pages" {
  let limits = PagedBrowseLimits::new(8, 100).unwrap()
  let paginator = BrowsePaginator::new(limits)
  let first : @services.BrowseResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    },
    results: [
      {
        status_code: 0L,
        continuation_point: Some([1]),
        references: [fixture_reference("A")],
      },
      {
        status_code: 0L,
        continuation_point: Some([2]),
        references: [fixture_reference("B")],
      },
    ],
    diagnostics: [],
  }
  paginator.begin_browse(first).unwrap()
  let header = @services.RequestHeader::anonymous(0L, 2L, 1000L).unwrap()
  assert_eq(paginator.next_continuation(header).unwrap().continuation_points, [
    [1],
    [2],
  ])
  let second : @services.BrowseNextResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 2L,
      service_result: 0L,
      string_table: [],
    },
    results: [
      {
        status_code: 0L,
        continuation_point: Some([3]),
        references: [fixture_reference("C")],
      },
      { status_code: 0L, continuation_point: None, references: [], },
    ],
    diagnostics: [],
  }
  paginator.accept_next(second).unwrap()
  assert_eq(paginator.next_continuation(header).unwrap().continuation_points, [
    [3],
  ])
}

///|
test "truncated continuation point bytes are rejected by the decoder" {
  let wire = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 536L).unwrap(),
  )
  wire.append(
    @services.encode_response_header({
      timestamp: 0L,
      request_handle: 1L,
      service_result: 0L,
      string_table: [],
    }),
  )
  wire.append([1, 0, 0, 0])
  wire.append([0, 0, 0, 0])
  wire.append([4, 0, 0, 0])
  wire.push(9)
  wire.push(9)
  assert_eq(
    @services.decode_browse_next_response(wire, 0),
    Err("services: invalid Browse ByteString length"),
  )
}
