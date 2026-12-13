///|
test "CreateSubscription request carries TypeId 787 and response roundtrips" {
  let header = RequestHeader::anonymous(0L, 11L, 10_000L).unwrap()
  let request = CreateSubscriptionRequest::new(header, 500.0, 10, 3, 0, true, 0).unwrap()
  let encoded = encode_create_subscription_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[2], 0x13)
  assert_eq(encoded[3], 0x03)

  let response : CreateSubscriptionResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 11L,
      service_result: 0L,
      string_table: [],
    },
    subscription_id: 42L,
    revised_publishing_interval: 500.0,
    revised_lifetime_count: 10,
    revised_max_keep_alive_count: 3,
  }
  let wire = encode_create_subscription_response(response)
  assert_eq(
    decode_create_subscription_response(wire, 0),
    Ok((response, wire.length())),
  )
}

///|
test "CreateMonitoredItems response roundtrips and enforces result pairing" {
  let header = RequestHeader::anonymous(0L, 12L, 10_000L).unwrap()
  let node = @uabinary.string_node_id(2, "Demo.Temperature").unwrap()
  let request = CreateMonitoredItemsRequest::new(
    header,
    42L,
    TimestampsToReturn::Neither,
    [
      {
        client_handle: 1L,
        node_id: node,
        sampling_interval: 250.0,
        queue_size: 1,
        discard_oldest: true,
        attribute_id: 13L,
        event_filter: None,
      },
    ],
  ).unwrap()
  let encoded = encode_create_monitored_items_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[2], 0xEF)
  assert_eq(encoded[3], 0x02)

  let response : CreateMonitoredItemsResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 12L,
      service_result: 0L,
      string_table: [],
    },
    results: [
      {
        status_code: 0L,
        monitored_item_id: 7L,
        revised_sampling_interval: 250.0,
        revised_queue_size: 1,
      },
    ],
    diagnostics: [],
  }
  let wire = encode_create_monitored_items_response(response)
  let (decoded, end) = decode_create_monitored_items_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.results.length(), 1)
  assert_eq(decoded.results[0].monitored_item_id, 7L)
  assert_eq(request.pair_response(decoded).unwrap().length(), 1)

  let short : CreateMonitoredItemsResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 12L,
      service_result: 0L,
      string_table: [],
    },
    results: [],
    diagnostics: [],
  }
  assert_eq(
    request.pair_response(short),
    Err(
      "services: MonitoredItems result count 0 does not match request count 1",
    ),
  )
}

///|
test "PublishResponse decodes a DataChange notification value" {
  let value : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(23.5)),
    None,
  )
  let response : PublishResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 13L,
      service_result: 0L,
      string_table: [],
    },
    subscription_id: 42L,
    available_sequence_numbers: [1L],
    more_notifications: false,
    notification: {
      sequence_number: 5L,
      items: [{ client_handle: 1L, value, }],
      diagnostics: [],
    },
    notifications: [],
    diagnostics: [],
    results: [0L],
  }
  let wire = encode_publish_response(response)
  let (decoded, end) = decode_publish_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.subscription_id, 42L)
  assert_eq(decoded.notification.sequence_number, 5L)
  assert_eq(decoded.notification.items.length(), 1)
  assert_eq(decoded.notification.items[0].client_handle, 1L)
  assert_eq(decoded.notification.items[0].value, value)
}

///|
test "DeleteSubscriptions response roundtrips and keeps bad status codes" {
  let response : DeleteSubscriptionsResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 14L,
      service_result: 0L,
      string_table: [],
    },
    results: [0L, 0x8034_0000L],
    diagnostics: [],
  }
  let wire = encode_delete_subscriptions_response(response)
  let (decoded, end) = decode_delete_subscriptions_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.results, [0L, 0x8034_0000L])

  let header = RequestHeader::anonymous(0L, 14L, 10_000L).unwrap()
  let request = DeleteSubscriptionsRequest::new(header, [42L]).unwrap()
  let encoded = encode_delete_subscriptions_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[2], 0x4F)
  assert_eq(encoded[3], 0x03)
}

///|
test "PublishResponse rejects the wrong service TypeId" {
  let wrong = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 787L).unwrap(),
  )
  assert_eq(
    decode_publish_response(wrong, 0),
    Err("services: expected PublishResponse TypeId 829"),
  )
}

///|
test "Subscription constructors reject invalid work" {
  let header = RequestHeader::anonymous(0L, 1L, 1000L).unwrap()
  assert_eq(
    CreateSubscriptionRequest::new(header, -1.0, 1, 1, 0, true, 0),
    Err("services: subscription publishing interval cannot be negative"),
  )
  assert_eq(
    CreateMonitoredItemsRequest::new(header, 1L, TimestampsToReturn::Neither, []),
    Err("services: CreateMonitoredItems requires at least one item"),
  )
  assert_eq(
    DeleteSubscriptionsRequest::new(header, []),
    Err("services: DeleteSubscriptions requires at least one id"),
  )
  assert_eq(
    DeleteSubscriptionsRequest::new(header, [-1L]),
    Err("services: subscription id cannot be negative"),
  )
}

///|
test "PublishResponse rejects a notification for another subscription" {
  let value : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(23.5)),
    None,
  )
  let response : PublishResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 15L,
      service_result: 0L,
      string_table: [],
    },
    subscription_id: 99L,
    available_sequence_numbers: [1L],
    more_notifications: false,
    notification: {
      sequence_number: 5L,
      items: [{ client_handle: 1L, value, }],
      diagnostics: [],
    },
    notifications: [],
    diagnostics: [],
    results: [0L],
  }
  assert_eq(
    response.matches_subscription(42L),
    Err(
      "services: PublishResponse subscription id 99 does not match outstanding subscription 42",
    ),
  )
  assert_eq(response.matches_subscription(99L), Ok(response))
}

///|
fn publish_header(handle : Int64) -> ResponseHeader {
  {
    timestamp: 0L,
    request_handle: handle,
    service_result: 0L,
    string_table: [],
  }
}

///|
fn find_sequence(data : Array[Int32], pattern : Array[Int32]) -> Int32? {
  let mut i = 0
  while i + pattern.length() <= data.length() {
    let mut matched = true
    for j in 0..<pattern.length() {
      if data[i + j] != pattern[j] {
        matched = false
        break
      }
    }
    if matched {
      return Some(i)
    }
    i = i + 1
  }
  None
}

///|
test "PublishResponse decodes an EventNotificationList body" {
  let event : EventNotification = {
    client_handle: 7L,
    event_fields: [
      @uabinary.string_variant("Demo.HighTemperature"),
      @uabinary.double_variant(500.0),
    ],
  }
  let response : PublishResponse = {
    response_header: publish_header(31L),
    subscription_id: 42L,
    available_sequence_numbers: [9L],
    more_notifications: false,
    notifications: [
      SubscriptionNotification::Events({ events: [event], diagnostics: [], }),
    ],
    notification: { sequence_number: 9L, items: [], diagnostics: [], },
    results: [0L],
    diagnostics: [],
  }
  let wire = encode_publish_response(response)
  let (decoded, end) = decode_publish_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.events(), [event])
  assert_eq(decoded.notification.items.length(), 0)
  assert_eq(decoded.status_change(), None)
}

///|
test "PublishResponse decodes a StatusChangeNotification body" {
  let change : StatusChangeNotification = {
    status: 0x80AA_0000L,
    diagnostic: @uabinary.empty_diagnostic_info(),
  }
  let response : PublishResponse = {
    response_header: publish_header(32L),
    subscription_id: 42L,
    available_sequence_numbers: [],
    more_notifications: false,
    notifications: [SubscriptionNotification::StatusChange(change)],
    notification: { sequence_number: 10L, items: [], diagnostics: [], },
    results: [0L],
    diagnostics: [],
  }
  let wire = encode_publish_response(response)
  let (decoded, end) = decode_publish_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.status_change(), Some(change))
  assert_eq(decoded.events(), [])
}

///|
test "PublishResponse keeps the body order of mixed notifications" {
  let value : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(23.5)),
    None,
  )
  let event : EventNotification = {
    client_handle: 3L,
    event_fields: [@uabinary.string_variant("event")],
  }
  let response : PublishResponse = {
    response_header: publish_header(33L),
    subscription_id: 42L,
    available_sequence_numbers: [],
    more_notifications: true,
    notifications: [
      SubscriptionNotification::DataChange({
        sequence_number: 0L,
        items: [{ client_handle: 1L, value, }],
        diagnostics: [],
      }),
      SubscriptionNotification::Events({ events: [event], diagnostics: [], }),
    ],
    notification: {
      sequence_number: 11L,
      items: [{ client_handle: 1L, value, }],
      diagnostics: [],
    },
    results: [0L],
    diagnostics: [@uabinary.empty_diagnostic_info()],
  }
  let wire = encode_publish_response(response)
  let (decoded, end) = decode_publish_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.notifications.length(), 2)
  assert_eq(decoded.notification.items.length(), 1)
  assert_eq(decoded.events().length(), 1)
  assert_eq(decoded.diagnostics.length(), 1)
}

///|
test "PublishResponse rejects an unknown NotificationData body type" {
  let response : PublishResponse = {
    response_header: publish_header(34L),
    subscription_id: 42L,
    available_sequence_numbers: [],
    more_notifications: false,
    notifications: [],
    notification: {
      sequence_number: 12L,
      items: [{ client_handle: 1L, value: @uabinary.data_value(None, None), }],
      diagnostics: [],
    },
    results: [0L],
    diagnostics: [],
  }
  let wire = encode_publish_response(response)
  // ns=0;i=811 FourByte encoding, retargeted to the DataType id 809 which is
  // not a DefaultBinary encoding id.
  let data_change_id : Array[Int32] = [0x01, 0x00, 0x2B, 0x03]
  match find_sequence(wire, data_change_id) {
    None => fail("expected the DataChangeNotification encoding id on the wire")
    Some(index) => {
      wire[index + 2] = 0x29
      wire[index + 3] = 0x03
    }
  }
  assert_eq(
    decode_publish_response(wire, 0),
    Err("services: unsupported NotificationData type ns=0;i=809"),
  )
}

///|
fn find_bytes(data : Array[Int32], pattern : Array[Int32]) -> Int32? {
  let mut i = 0
  while i + pattern.length() <= data.length() {
    let mut matched = true
    for j in 0..<pattern.length() {
      if data[i + j] != pattern[j] {
        matched = false
        break
      }
    }
    if matched {
      return Some(i)
    }
    i = i + 1
  }
  None
}

///|
test "event monitored item encodes an EventFilter, a value item does not" {
  let header = RequestHeader::anonymous(0L, 9L, 5000L).unwrap()
  let base = @uabinary.numeric_node_id(0, 2041L).unwrap()
  let clause = fn(name : String) -> SimpleAttributeOperand {
    {
      type_definition_id: base,
      browse_path: [{ namespace_index: 0, name, }],
      attribute_id: 13L,
      index_range: "",
    }
  }
  let value_item : MonitoredItem = {
    client_handle: 1L,
    node_id: @uabinary.numeric_node_id(0, 2253L).unwrap(),
    sampling_interval: 0.0,
    queue_size: 10,
    discard_oldest: true,
    attribute_id: 13L,
    event_filter: None,
  }
  let event_item : MonitoredItem = {
    client_handle: 2L,
    node_id: @uabinary.numeric_node_id(0, 2253L).unwrap(),
    sampling_interval: 0.0,
    queue_size: 10,
    discard_oldest: true,
    attribute_id: 12L,
    event_filter: Some({
      select_clauses: [clause("Severity"), clause("SourceName")],
    }),
  }
  let value_frame = encode_create_monitored_items_request(
    CreateMonitoredItemsRequest::new(header, 78L, TimestampsToReturn::Neither, [
      value_item,
    ]).unwrap(),
  )
  let event_frame = encode_create_monitored_items_request(
    CreateMonitoredItemsRequest::new(header, 78L, TimestampsToReturn::Neither, [
      event_item,
    ]).unwrap(),
  )
  // EventFilter binary encoding id is 727, written as a FourByte NodeId.
  let event_filter_id : Array[Int32] = [0x01, 0x00, 0xD7, 0x02]
  assert_true(find_bytes(event_frame, event_filter_id) is Some(_))
  assert_true(find_bytes(value_frame, event_filter_id) is None)
  // Attribute 12 (EventNotifier) must be on the wire, and the event request
  // must be strictly longer because of the select clauses.
  assert_true(event_frame.length() > value_frame.length())
  assert_true(event_frame.length() > 60)
}
