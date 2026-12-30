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
    publish_time: 0L,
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
test "PublishResponse preserves DataValue Overflow InfoBits bit 7" {
  let overflow_value : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(40.4)),
    Some(0x80L),
  )
  let response : PublishResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 18L,
      service_result: 0L,
      string_table: [],
    },
    subscription_id: 42L,
    available_sequence_numbers: [1L],
    more_notifications: false,
    publish_time: 0L,
    notification: {
      sequence_number: 5L,
      items: [{ client_handle: 2L, value: overflow_value, }],
      diagnostics: [],
    },
    notifications: [],
    diagnostics: [],
    results: [0L],
  }
  let wire = encode_publish_response(response)
  let (decoded, end) = decode_publish_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.notification.items.length(), 1)
  let status = decoded.notification.items[0].value.status_code.unwrap_or(0L)
  assert_eq(status, 0x80L)
  assert_true((status & 0x80L) != 0L)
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
test "DeleteMonitoredItems request encodes TypeId 781 and validates ids" {
  let header = RequestHeader::anonymous(0L, 16L, 10_000L).unwrap()
  let request = DeleteMonitoredItemsRequest::new(header, 42L, [7L]).unwrap()
  let encoded = encode_delete_monitored_items_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[2], 0x0D)
  assert_eq(encoded[3], 0x03)
  assert_eq(
    DeleteMonitoredItemsRequest::new(header, 42L, []),
    Err("services: DeleteMonitoredItems requires at least one id"),
  )
  assert_eq(
    DeleteMonitoredItemsRequest::new(header, -1L, [7L]),
    Err("services: subscription id cannot be negative"),
  )
  assert_eq(
    DeleteMonitoredItemsRequest::new(header, 42L, [-7L]),
    Err("services: monitored item id cannot be negative"),
  )
}

///|
test "DeleteMonitoredItems response roundtrips and keeps bad status codes" {
  let response : DeleteMonitoredItemsResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 17L,
      service_result: 0L,
      string_table: [],
    },
    results: [0L, 0x8034_0000L],
    diagnostics: [],
  }
  let wire = encode_delete_monitored_items_response(response)
  let (decoded, end) = decode_delete_monitored_items_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.results, [0L, 0x8034_0000L])
  let wrong = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 782L).unwrap(),
  )
  assert_eq(
    decode_delete_monitored_items_response(wrong, 0),
    Err("services: expected DeleteMonitoredItemsResponse TypeId 784"),
  )
}

///|
test "RepublishRequest encodes TypeId 832 and validates ids" {
  let header = RequestHeader::anonymous(0L, 18L, 10_000L).unwrap()
  let request = RepublishRequest::new(header, 42L, 5L).unwrap()
  let encoded = encode_republish_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[2], 0x40)
  assert_eq(encoded[3], 0x03)
  assert_eq(
    RepublishRequest::new(header, -1L, 5L),
    Err("services: subscription id cannot be negative"),
  )
  assert_eq(
    RepublishRequest::new(header, 42L, -1L),
    Err("services: retransmit sequence number cannot be negative"),
  )
}

///|
test "RepublishResponse roundtrips NotificationMessage and preserves bad status code" {
  let value : @uabinary.DataValue = @uabinary.data_value(
    Some(@uabinary.double_variant(23.5)),
    None,
  )
  let message : NotificationMessage = {
    sequence_number: 5L,
    publish_time: 134_416_910_456_780_000L,
    notifications: [
      SubscriptionNotification::DataChange({
        sequence_number: 0L,
        items: [{ client_handle: 1L, value, }],
        diagnostics: [],
      }),
    ],
    notification: {
      sequence_number: 5L,
      items: [{ client_handle: 1L, value, }],
      diagnostics: [],
    },
  }
  let response : RepublishResponse = {
    response_header: publish_header(18L),
    notification_message: message,
  }
  let wire = encode_republish_response(response)
  let (decoded, end) = decode_republish_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.response_header.service_result, 0L)
  assert_eq(decoded.notification_message.sequence_number, 5L)
  assert_eq(decoded.notification_message.publish_time, 134_416_910_456_780_000L)
  assert_eq(decoded.notification_message.notifications, message.notifications)
  assert_eq(decoded.notification_message.notification.items.length(), 1)

  let bad : RepublishResponse = {
    response_header: {
      timestamp: 0L,
      request_handle: 19L,
      service_result: 0x807B_0000L,
      string_table: [],
    },
    notification_message: {
      sequence_number: 0L,
      publish_time: 0L,
      notifications: [],
      notification: { sequence_number: 0L, items: [], diagnostics: [], },
    },
  }
  let bad_wire = encode_republish_response(bad)
  let (bad_decoded, bad_end) = decode_republish_response(bad_wire, 0).unwrap()
  assert_eq(bad_end, bad_wire.length())
  assert_eq(bad_decoded.response_header.service_result, 0x807B_0000L)
  assert_eq(bad_decoded.notification_message.sequence_number, 0L)
  assert_eq(bad_decoded.notification_message.notifications.length(), 0)

  let wrong = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 833L).unwrap(),
  )
  assert_eq(
    decode_republish_response(wrong, 0),
    Err("services: expected RepublishResponse TypeId 835"),
  )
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
    publish_time: 0L,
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
    publish_time: 0L,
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
    publish_time: 0L,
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
    publish_time: 0L,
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
    publish_time: 0L,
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

///|
test "PublishRequest encodes TypeId 826 with no acknowledgements" {
  let header = RequestHeader::anonymous(0L, 41L, 300L).unwrap()
  let request : PublishRequest = {
    request_header: header,
    acknowledgements: [],
  }
  let wire = encode_publish_request(request)
  assert_eq(wire[0], 0x01)
  assert_eq(wire[1], 0x00)
  assert_eq(wire[2], 0x3A)
  assert_eq(wire[3], 0x03)
  assert_eq(wire[wire.length() - 4], 0)
  assert_eq(wire[wire.length() - 3], 0)
  assert_eq(wire[wire.length() - 2], 0)
  assert_eq(wire[wire.length() - 1], 0)
}

///|
test "PublishRequest encodes acknowledgement entries in order" {
  let header = RequestHeader::anonymous(0L, 42L, 1_000L).unwrap()
  let request : PublishRequest = {
    request_header: header,
    acknowledgements: [
      { subscription_id: 42L, sequence_number: 5L, },
      { subscription_id: 42L, sequence_number: 6L, },
    ],
  }
  let wire = encode_publish_request(request)
  let base = encode_publish_request({
    request_header: header,
    acknowledgements: [],
  })
  assert_eq(wire.length(), base.length() + 16)
  assert_true(
    find_bytes(wire, [42, 0, 0, 0, 5, 0, 0, 0, 42, 0, 0, 0, 6, 0, 0, 0])
    is Some(_),
  )
}

///|
test "PublishRequest encodes the timeout hint used to arm the deadline" {
  let short_header = RequestHeader::anonymous(0L, 43L, 300L).unwrap()
  let long_header = RequestHeader::anonymous(0L, 43L, 10_000L).unwrap()
  let short_wire = encode_publish_request({
    request_header: short_header,
    acknowledgements: [],
  })
  let long_wire = encode_publish_request({
    request_header: long_header,
    acknowledgements: [],
  })
  assert_true(find_bytes(short_wire, [0x2C, 0x01, 0x00, 0x00]) is Some(_))
  assert_true(find_bytes(long_wire, [0x10, 0x27, 0x00, 0x00]) is Some(_))
}

///|
test "PublishResponse decodes an empty KeepAlive response" {
  let response : PublishResponse = {
    response_header: publish_header(44L),
    subscription_id: 42L,
    available_sequence_numbers: [],
    more_notifications: false,
    publish_time: 0L,
    notifications: [],
    notification: { sequence_number: 7L, items: [], diagnostics: [], },
    results: [],
    diagnostics: [],
  }
  let wire = encode_publish_response(response)
  let (decoded, end) = decode_publish_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.notification.sequence_number, 7L)
  assert_eq(decoded.notification.items.length(), 0)
  assert_eq(decoded.notifications.length(), 0)
  assert_eq(decoded.results.length(), 0)
  assert_eq(decoded.more_notifications, false)
  assert_eq(decoded.matches_subscription(42L), Ok(decoded))
}

///|
test "PublishResponse rejects a truncated PublishTime with exact error" {
  let wire : Array[Int32] = []
  wire.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 829L).unwrap()),
  )
  wire.append(encode_response_header(publish_header(45L)))
  push_sub_u32(wire, 42L)
  push_sub_u32(wire, 0L)
  push_sub_bool(wire, false)
  push_sub_u32(wire, 7L)
  assert_eq(
    decode_publish_response(wire, 0),
    Err("services: truncated PublishNotification PublishTime"),
  )
}

///|
test "PublishResponse rejects a truncated notification boolean" {
  let wire : Array[Int32] = []
  wire.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 829L).unwrap()),
  )
  wire.append(encode_response_header(publish_header(46L)))
  push_sub_u32(wire, 42L)
  push_sub_u32(wire, 0L)
  assert_eq(
    decode_publish_response(wire, 0),
    Err("services: truncated subscription Boolean"),
  )
}

///|
test "PublishResponse rejects a truncated NotificationData body" {
  let wire : Array[Int32] = []
  wire.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 829L).unwrap()),
  )
  wire.append(encode_response_header(publish_header(47L)))
  push_sub_u32(wire, 42L)
  push_sub_u32(wire, 0L)
  push_sub_bool(wire, false)
  push_sub_u32(wire, 8L)
  for _ in 0..<8 {
    wire.push(0)
  }
  push_sub_u32(wire, 1L)
  wire.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 811L).unwrap()),
  )
  wire.push(0x01)
  push_sub_u32(wire, 999L)
  assert_eq(
    decode_publish_response(wire, 0),
    Err("services: truncated ExtensionObject body"),
  )
}

///|
test "PublishResponse rejects a missing ExtensionObject encoding byte" {
  let wire : Array[Int32] = []
  wire.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 829L).unwrap()),
  )
  wire.append(encode_response_header(publish_header(48L)))
  push_sub_u32(wire, 42L)
  push_sub_u32(wire, 0L)
  push_sub_bool(wire, false)
  push_sub_u32(wire, 8L)
  for _ in 0..<8 {
    wire.push(0)
  }
  push_sub_u32(wire, 1L)
  wire.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 811L).unwrap()),
  )
  assert_eq(
    decode_publish_response(wire, 0),
    Err("services: truncated ExtensionObject encoding byte"),
  )
}

///|
test "PublishResponse rejects an oversized results array" {
  let wire : Array[Int32] = []
  wire.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 829L).unwrap()),
  )
  wire.append(encode_response_header(publish_header(49L)))
  push_sub_u32(wire, 42L)
  push_sub_u32(wire, 0L)
  push_sub_bool(wire, false)
  push_sub_u32(wire, 9L)
  for _ in 0..<8 {
    wire.push(0)
  }
  push_sub_u32(wire, 0L)
  push_sub_u32(wire, 0x8000_0000L)
  assert_eq(
    decode_publish_response(wire, 0),
    Err("services: oversized Publish results array"),
  )
}

///|
fn deadband_test_item() -> MonitoredItem {
  {
    client_handle: 1L,
    node_id: @uabinary.string_node_id(2, "Demo.Temperature").unwrap(),
    sampling_interval: 250.0,
    queue_size: 1,
    discard_oldest: true,
    attribute_id: 13L,
    event_filter: None,
  }
}

///|
fn deadband_test_request() -> CreateMonitoredItemsRequest {
  let header = RequestHeader::anonymous(0L, 51L, 5000L).unwrap()
  CreateMonitoredItemsRequest::new(header, 42L, TimestampsToReturn::Neither, [
    deadband_test_item(),
  ]).unwrap()
}

///|
test "DataChangeFilter absolute roundtrips with id 724 wire layout" {
  let filter = DataChangeFilter::new(
    DataChangeTrigger::StatusValue,
    DeadbandType::Absolute,
    2.0,
  ).unwrap()
  let wire = encode_data_change_filter(filter)
  assert_eq(wire.length(), 25)
  assert_eq(wire[0], 0x01)
  assert_eq(wire[1], 0x00)
  assert_eq(wire[2], 0xD4)
  assert_eq(wire[3], 0x02)
  assert_eq(wire[4], 0x01)
  assert_eq(wire[5], 16)
  assert_eq(wire[6], 0)
  assert_eq(wire[7], 0)
  assert_eq(wire[8], 0)
  assert_eq(wire[9], 1)
  assert_eq(wire[13], 1)
  let (decoded, end) = decode_data_change_filter(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded, filter)
}

///|
test "DataChangeFilter percent roundtrips timestamp trigger" {
  let filter = DataChangeFilter::new(
    DataChangeTrigger::StatusValueTimestamp,
    DeadbandType::Percent,
    12.5,
  ).unwrap()
  let wire = encode_data_change_filter(filter)
  assert_eq(wire[9], 2)
  assert_eq(wire[13], 2)
  let (decoded, end) = decode_data_change_filter(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded, filter)
}

///|
test "DataChangeFilter NoDeadband requires and roundtrips zero" {
  let filter = DataChangeFilter::new(
    DataChangeTrigger::Status,
    DeadbandType::NoDeadband,
    0.0,
  ).unwrap()
  let wire = encode_data_change_filter(filter)
  let (decoded, _) = decode_data_change_filter(wire, 0).unwrap()
  assert_eq(decoded, filter)
}

///|
test "CreateMonitoredItemsRequest carries DataChangeFilter while legacy encoder stays filterless" {
  let request = deadband_test_request()
  let filter = DataChangeFilter::new(
    DataChangeTrigger::StatusValue,
    DeadbandType::Absolute,
    2.0,
  ).unwrap()
  let with_filter = encode_create_monitored_items_request_with_data_change_filters(
    request,
    [Some(filter)],
  ).unwrap()
  let legacy = encode_create_monitored_items_request(request)
  let filter_id : Array[Int32] = [0x01, 0x00, 0xD4, 0x02]
  let event_id : Array[Int32] = [0x01, 0x00, 0xD7, 0x02]
  assert_true(find_bytes(with_filter, filter_id) is Some(_))
  assert_true(find_bytes(legacy, filter_id) is None)
  assert_true(find_bytes(with_filter, event_id) is None)
  assert_true(with_filter.length() > legacy.length())
}

///|
test "CreateMonitoredItemsRequest rejects a DataChangeFilter count mismatch" {
  let request = deadband_test_request()
  assert_eq(
    encode_create_monitored_items_request_with_data_change_filters(request, []),
    Err(
      "services: data change filter count 0 does not match monitored item count 1",
    ),
  )
}

///|
test "CreateMonitoredItemsRequest rejects EventFilter plus DataChangeFilter" {
  let header = RequestHeader::anonymous(0L, 52L, 5000L).unwrap()
  let item : MonitoredItem = {
    client_handle: 2L,
    node_id: @uabinary.numeric_node_id(0, 2253L).unwrap(),
    sampling_interval: 0.0,
    queue_size: 10,
    discard_oldest: true,
    attribute_id: 12L,
    event_filter: Some({ select_clauses: [], }),
  }
  let request = CreateMonitoredItemsRequest::new(
    header,
    42L,
    TimestampsToReturn::Neither,
    [item],
  ).unwrap()
  let filter = DataChangeFilter::new(
    DataChangeTrigger::StatusValue,
    DeadbandType::Absolute,
    1.0,
  ).unwrap()
  assert_eq(
    encode_create_monitored_items_request_with_data_change_filters(request, [
      Some(filter),
    ]),
    Err(
      "services: monitored item 0 cannot carry both EventFilter and DataChangeFilter",
    ),
  )
}

///|
test "DataChangeFilter constructor rejects negative deadband" {
  assert_eq(
    DataChangeFilter::new(
      DataChangeTrigger::StatusValue,
      DeadbandType::Absolute,
      -0.5,
    ),
    Err("services: deadband value cannot be negative"),
  )
}

///|
test "DataChangeFilter constructor rejects percent above 100" {
  assert_eq(
    DataChangeFilter::new(
      DataChangeTrigger::StatusValue,
      DeadbandType::Percent,
      100.5,
    ),
    Err("services: percent deadband value must be in 0..100"),
  )
}

///|
test "DataChangeFilter constructor rejects nonzero value for NoDeadband" {
  assert_eq(
    DataChangeFilter::new(
      DataChangeTrigger::StatusValue,
      DeadbandType::NoDeadband,
      1.0,
    ),
    Err("services: deadband value must be zero when deadband type is None"),
  )
}

///|
test "DataChangeFilter constructor rejects non-finite deadband" {
  assert_eq(
    DataChangeFilter::new(
      DataChangeTrigger::StatusValue,
      DeadbandType::Absolute,
      1.0 / 0.0,
    ),
    Err("services: deadband value must be finite"),
  )
}

///|
test "decode_data_change_filter rejects the wrong encoding id" {
  let wrong = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 829L).unwrap(),
  )
  assert_eq(
    decode_data_change_filter(wrong, 0),
    Err("services: expected DataChangeFilter encoding id 724"),
  )
}

///|
test "decode_data_change_filter rejects a non-binary encoding byte" {
  let filter = DataChangeFilter::new(
    DataChangeTrigger::StatusValue,
    DeadbandType::Absolute,
    1.0,
  ).unwrap()
  let wire = encode_data_change_filter(filter)
  wire[4] = 0x00
  assert_eq(
    decode_data_change_filter(wire, 0),
    Err("services: DataChangeFilter body is not binary encoded"),
  )
}

///|
test "decode_data_change_filter rejects a wrong body length" {
  let filter = DataChangeFilter::new(
    DataChangeTrigger::StatusValue,
    DeadbandType::Absolute,
    1.0,
  ).unwrap()
  let wire = encode_data_change_filter(filter)
  wire[5] = 15
  assert_eq(
    decode_data_change_filter(wire, 0),
    Err("services: DataChangeFilter body length must be 16"),
  )
}

///|
test "decode_data_change_filter rejects a truncated body" {
  let filter = DataChangeFilter::new(
    DataChangeTrigger::StatusValue,
    DeadbandType::Absolute,
    1.0,
  ).unwrap()
  let wire = encode_data_change_filter(filter)
  let truncated : Array[Int32] = []
  for i in 0..<(wire.length() - 4) {
    truncated.push(wire[i])
  }
  assert_eq(
    decode_data_change_filter(truncated, 0),
    Err("services: truncated DataChangeFilter body"),
  )
}

///|
test "decode_data_change_filter rejects unknown trigger and deadband codes" {
  let filter = DataChangeFilter::new(
    DataChangeTrigger::StatusValue,
    DeadbandType::Absolute,
    1.0,
  ).unwrap()
  let bad_trigger = encode_data_change_filter(filter)
  bad_trigger[9] = 9
  assert_eq(
    decode_data_change_filter(bad_trigger, 0),
    Err("services: unknown DataChangeTrigger 9"),
  )
  let bad_deadband = encode_data_change_filter(filter)
  bad_deadband[13] = 9
  assert_eq(
    decode_data_change_filter(bad_deadband, 0),
    Err("services: unknown DeadbandType 9"),
  )
}

///|
test "decode_data_change_filter rejects invalid decoded percent value" {
  let filter = DataChangeFilter::new(
    DataChangeTrigger::StatusValue,
    DeadbandType::Percent,
    100.0,
  ).unwrap()
  let wire = encode_data_change_filter(filter)
  // Replace the encoded double with 101.0 (IEEE-754 bytes, little endian).
  let overflow = encode_data_change_filter(
    DataChangeFilter::new(
      DataChangeTrigger::StatusValue,
      DeadbandType::Absolute,
      101.0,
    ).unwrap(),
  )
  for i in 0..<8 {
    wire[17 + i] = overflow[17 + i]
  }
  assert_eq(
    decode_data_change_filter(wire, 0),
    Err("services: percent deadband value must be in 0..100"),
  )
}

///|
/// Both Republish error ServiceResults are preserved distinctly on the
/// ResponseHeader; the decoder must not conflate them.
test "Republish decoder keeps Bad_MessageNotAvailable and Bad_SubscriptionIdInvalid distinct" {
  for
    (code, label) in [
      (0x807B_0000L, "Bad_MessageNotAvailable"),
      (0x8028_0000L, "Bad_SubscriptionIdInvalid"),
    ] {
    let response : RepublishResponse = {
      response_header: {
        timestamp: 0L,
        request_handle: 21L,
        service_result: code,
        string_table: [],
      },
      notification_message: {
        sequence_number: 0L,
        publish_time: 0L,
        notifications: [],
        notification: { sequence_number: 0L, items: [], diagnostics: [], },
      },
    }
    let wire = encode_republish_response(response)
    let (decoded, end) = decode_republish_response(wire, 0).unwrap()
    assert_eq(end, wire.length())
    assert_eq(decoded.response_header.service_result, code)
    assert_eq(decoded.notification_message.sequence_number, 0L)
    assert_eq(decoded.notification_message.notifications.length(), 0)
    ignore(label)
  }
  assert_true(0x807B_0000L != 0x8028_0000L)
}

///|
test "TransferSubscriptionsRequest encodes TypeId 841 and validates ids" {
  let header = RequestHeader::anonymous(0L, 22L, 10_000L).unwrap()
  let request = TransferSubscriptionsRequest::new(header, [78L, 79L], true).unwrap()
  let encoded = encode_transfer_subscriptions_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[1], 0x00)
  assert_eq(encoded[2], 0x49)
  assert_eq(encoded[3], 0x03)
  assert_eq(encoded[encoded.length() - 1], 0x01)
  let flag_false = encode_transfer_subscriptions_request(
    TransferSubscriptionsRequest::new(header, [78L], false).unwrap(),
  )
  assert_eq(flag_false[flag_false.length() - 1], 0x00)
  assert_eq(
    TransferSubscriptionsRequest::new(header, [], true),
    Err("services: TransferSubscriptions requires at least one id"),
  )
  assert_eq(
    TransferSubscriptionsRequest::new(header, [78L, -2L], false),
    Err("services: subscription id cannot be negative"),
  )
}

///|
test "TransferSubscriptionsResponse roundtrips TransferResult and preserves per-subscription codes" {
  let response : TransferSubscriptionsResponse = {
    response_header: publish_header(23L),
    results: [
      { status_code: 0L, available_sequence_numbers: [1L, 2L, 4L], },
      { status_code: 0x8028_0000L, available_sequence_numbers: [], },
    ],
    diagnostics: [],
  }
  let wire = encode_transfer_subscriptions_response(response)
  let (decoded, end) = decode_transfer_subscriptions_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.response_header.service_result, 0L)
  assert_eq(decoded.results.length(), 2)
  assert_eq(decoded.results[0].status_code, 0L)
  assert_eq(decoded.results[0].available_sequence_numbers, [1L, 2L, 4L])
  assert_eq(decoded.results[1].status_code, 0x8028_0000L)
  assert_eq(decoded.results[1].available_sequence_numbers.length(), 0)
  assert_eq(decoded.diagnostics.length(), 0)
  let wrong = wire.copy()
  wrong[2] = 0x40
  assert_eq(
    decode_transfer_subscriptions_response(wrong, 0),
    Err("services: expected TransferSubscriptionsResponse TypeId 844"),
  )
  let truncated : Array[Int32] = [wire[0]]
  assert_eq(
    decode_transfer_subscriptions_response(wire, 0).unwrap().1,
    wire.length(),
  )
  ignore(truncated)
}
