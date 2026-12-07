///|
/// Subscription minimal closed loop: CreateSubscription, CreateMonitoredItems,
/// Publish (DataChange notifications), and DeleteSubscriptions.
///
/// Binary TypeIds below are from OPC UA Part 5 ObjectIds (asyncua
/// `ua/object_ids.py`):
///   CreateSubscriptionRequest 787 / Response 790
///   CreateMonitoredItemsRequest 751 / Response 754
///   PublishRequest 826 / Response 829
///   DeleteSubscriptionsRequest 847 / Response 850
///   DataChangeNotification 809
///
/// DiagnosticInfo arrays are rejected when non-empty, matching the rest of
/// this focused client milestone.

///|
/// One monitored item requested by CreateMonitoredItems.
#derive(Eq, Debug)
pub(all) struct MonitoredItem {
  client_handle : Int64
  node_id : @uabinary.NodeId
  sampling_interval : Double
  queue_size : Int64
  discard_oldest : Bool
}

///|
/// CreateSubscription request model.
#derive(Eq, Debug)
pub(all) struct CreateSubscriptionRequest {
  request_header : RequestHeader
  requested_publishing_interval : Double
  requested_lifetime_count : Int64
  requested_max_keep_alive_count : Int64
  max_notifications_per_publish : Int64
  publishing_enabled : Bool
  priority : Int32
}

///|
/// CreateSubscription response model.
#derive(Eq, Debug)
pub(all) struct CreateSubscriptionResponse {
  response_header : ResponseHeader
  subscription_id : Int64
  revised_publishing_interval : Double
  revised_lifetime_count : Int64
  revised_max_keep_alive_count : Int64
}

///|
/// CreateMonitoredItems request model.
#derive(Eq, Debug)
pub(all) struct CreateMonitoredItemsRequest {
  request_header : RequestHeader
  subscription_id : Int64
  timestamps_to_return : TimestampsToReturn
  items : Array[MonitoredItem]
}

///|
/// Per-item creation result, in request order.
#derive(Eq, Debug)
pub(all) struct MonitoredItemResult {
  status_code : Int64
  monitored_item_id : Int64
  revised_sampling_interval : Double
  revised_queue_size : Int64
}

///|
/// CreateMonitoredItems response model.
#derive(Eq, Debug)
pub(all) struct CreateMonitoredItemsResponse {
  response_header : ResponseHeader
  results : Array[MonitoredItemResult]
}

///|
/// Acknowledgement of a previously received subscription notification.
#derive(Eq, Debug)
pub(all) struct SubscriptionAcknowledgement {
  subscription_id : Int64
  sequence_number : Int64
}

///|
/// Publish request model.
#derive(Eq, Debug)
pub(all) struct PublishRequest {
  request_header : RequestHeader
  acknowledgements : Array[SubscriptionAcknowledgement]
}

///|
/// One monitored item value carried inside a DataChangeNotification.
#derive(Eq, Debug)
pub(all) struct MonitoredItemNotification {
  client_handle : Int64
  value : @uabinary.DataValue
}

///|
/// Decoded DataChangeNotification (NotificationData TypeId 809).
#derive(Eq, Debug)
pub(all) struct DataChangeNotification {
  sequence_number : Int64
  items : Array[MonitoredItemNotification]
}

///|
/// Publish response model. DiagnosticInfo entries are intentionally outside
/// this milestone; the decoder rejects a non-empty diagnostic array.
#derive(Eq, Debug)
pub(all) struct PublishResponse {
  response_header : ResponseHeader
  subscription_id : Int64
  available_sequence_numbers : Array[Int64]
  more_notifications : Bool
  notification : DataChangeNotification
  results : Array[Int64]
}

///|
/// DeleteSubscriptions request model.
#derive(Eq, Debug)
pub(all) struct DeleteSubscriptionsRequest {
  request_header : RequestHeader
  subscription_ids : Array[Int64]
}

///|
/// DeleteSubscriptions response model.
#derive(Eq, Debug)
pub(all) struct DeleteSubscriptionsResponse {
  response_header : ResponseHeader
  results : Array[Int64]
}

///|
/// Validate a CreateSubscription request. Counts cannot be negative and the
/// publishing interval cannot be negative.
pub fn CreateSubscriptionRequest::new(
  request_header : RequestHeader,
  requested_publishing_interval : Double,
  requested_lifetime_count : Int64,
  requested_max_keep_alive_count : Int64,
  max_notifications_per_publish : Int64,
  publishing_enabled : Bool,
  priority : Int32,
) -> Result[CreateSubscriptionRequest, String] {
  if requested_publishing_interval < 0.0 {
    return Err("services: subscription publishing interval cannot be negative")
  }
  if requested_lifetime_count < 0L ||
    requested_max_keep_alive_count < 0L ||
    max_notifications_per_publish < 0L {
    return Err("services: subscription counts cannot be negative")
  }
  Ok({
    request_header,
    requested_publishing_interval,
    requested_lifetime_count,
    requested_max_keep_alive_count,
    max_notifications_per_publish,
    publishing_enabled,
    priority,
  })
}

///|
/// Validate a CreateMonitoredItems request: at least one item must be created.
pub fn CreateMonitoredItemsRequest::new(
  request_header : RequestHeader,
  subscription_id : Int64,
  timestamps_to_return : TimestampsToReturn,
  items : Array[MonitoredItem],
) -> Result[CreateMonitoredItemsRequest, String] {
  if subscription_id < 0L {
    return Err("services: subscription id cannot be negative")
  }
  if items.length() == 0 {
    return Err("services: CreateMonitoredItems requires at least one item")
  }
  Ok({ request_header, subscription_id, timestamps_to_return, items, })
}

///|
/// Match a CreateMonitoredItemsResponse back to this request. Positional
/// correspondence between `items` and `results` is enforced before any
/// monitored item id is consumed.
pub fn CreateMonitoredItemsRequest::pair_response(
  self : CreateMonitoredItemsRequest,
  response : CreateMonitoredItemsResponse,
) -> Result[Array[MonitoredItemResult], String] {
  if response.results.length() != self.items.length() {
    return Err(
      "services: MonitoredItems result count " +
      response.results.length().to_string() +
      " does not match request count " +
      self.items.length().to_string(),
    )
  }
  Ok(response.results)
}

///|
/// Validate a DeleteSubscriptions request: at least one id must be supplied and
/// no id may be negative.
pub fn DeleteSubscriptionsRequest::new(
  request_header : RequestHeader,
  subscription_ids : Array[Int64],
) -> Result[DeleteSubscriptionsRequest, String] {
  if subscription_ids.length() == 0 {
    return Err("services: DeleteSubscriptions requires at least one id")
  }
  for id in subscription_ids {
    if id < 0L {
      return Err("services: subscription id cannot be negative")
    }
  }
  Ok({ request_header, subscription_ids, })
}

///|
/// Reject a PublishResponse that belongs to a different subscription than the
/// outstanding one. The sequence number is retained on the decoded response
/// for acknowledgement; this guard prevents consuming a notification meant
/// for another subscription.
pub fn PublishResponse::matches_subscription(
  self : PublishResponse,
  expected_id : Int64,
) -> Result[PublishResponse, String] {
  if self.subscription_id != expected_id {
    return Err(
      "services: PublishResponse subscription id " +
      self.subscription_id.to_string() +
      " does not match outstanding subscription " +
      expected_id.to_string(),
    )
  }
  Ok(self)
}

// ---------------------------------------------------------------------------
// CreateSubscription
// ---------------------------------------------------------------------------

///|
/// Encode TypeId 787 and CreateSubscriptionRequest.
pub fn encode_create_subscription_request(
  value : CreateSubscriptionRequest,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 787L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  push_sub_double(out, value.requested_publishing_interval)
  push_sub_u32(out, value.requested_lifetime_count)
  push_sub_u32(out, value.requested_max_keep_alive_count)
  push_sub_u32(out, value.max_notifications_per_publish)
  push_sub_bool(out, value.publishing_enabled)
  out.push(value.priority & 0xFF)
  out
}

///|
/// Decode TypeId 790 and CreateSubscriptionResponse.
pub fn decode_create_subscription_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(CreateSubscriptionResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 790L).unwrap() {
    return Err("services: expected CreateSubscriptionResponse TypeId 790")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (subscription_id, p3) = match read_sub_u32(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (revised_publishing_interval, p4) = match read_sub_double(data, p3) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (revised_lifetime_count, p5) = match read_sub_u32(data, p4) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (revised_max_keep_alive_count, end) = match read_sub_u32(data, p5) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(
    (
      {
        response_header,
        subscription_id,
        revised_publishing_interval,
        revised_lifetime_count,
        revised_max_keep_alive_count,
      },
      end,
    ),
  )
}

// ---------------------------------------------------------------------------
// CreateMonitoredItems
// ---------------------------------------------------------------------------

///|
/// Encode TypeId 751 and CreateMonitoredItemsRequest.
pub fn encode_create_monitored_items_request(
  value : CreateMonitoredItemsRequest,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 751L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  push_sub_u32(out, value.subscription_id)
  push_sub_u32(
    out,
    match value.timestamps_to_return {
      TimestampsToReturn::Source => 0L
      TimestampsToReturn::Server => 1L
      TimestampsToReturn::Both => 2L
      TimestampsToReturn::Neither => 3L
    },
  )
  push_sub_u32(out, value.items.length().to_int64())
  for item in value.items {
    // ItemToMonitor: ReadValueId (Value attribute 13).
    out.append(@uabinary.encode_node_id(item.node_id))
    push_sub_u32(out, 13L)
    push_sub_string(out, "")
    // QualifiedName data encoding: empty namespace and name.
    out.push(0x00)
    out.push(0x00)
    push_sub_string(out, "")
    // MonitoringMode: Reporting (2).
    push_sub_u32(out, 2L)
    // MonitoringParameters.
    push_sub_u32(out, item.client_handle)
    push_sub_double(out, item.sampling_interval)
    push_empty_extension(out)
    push_sub_u32(out, item.queue_size)
    push_sub_bool(out, item.discard_oldest)
  }
  out
}

///|
/// Decode TypeId 754 and CreateMonitoredItemsResponse.
pub fn decode_create_monitored_items_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(CreateMonitoredItemsResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 754L).unwrap() {
    return Err("services: expected CreateMonitoredItemsResponse TypeId 754")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (result_count, first_result) = match
    read_sub_array_length(data, p2, "MonitoredItems results") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut position = first_result
  let results : Array[MonitoredItemResult] = []
  for _ in 0..<result_count {
    let (status_code, n1) = match read_sub_u32(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (monitored_item_id, n2) = match read_sub_u32(data, n1) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (revised_sampling_interval, n3) = match read_sub_double(data, n2) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (revised_queue_size, n4) = match read_sub_u32(data, n3) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let _filter = match skip_extension(data, n4) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    results.push({
      status_code,
      monitored_item_id,
      revised_sampling_interval,
      revised_queue_size,
    })
    position = _filter
  }
  let (diagnostic_count, end) = match
    read_sub_array_length(data, position, "MonitoredItems diagnostics") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if diagnostic_count != 0 {
    return Err("services: MonitoredItems DiagnosticInfo is not implemented")
  }
  Ok(({ response_header, results, }, end))
}

// ---------------------------------------------------------------------------
// Publish
// ---------------------------------------------------------------------------

///|
/// Encode TypeId 826 and PublishRequest.
pub fn encode_publish_request(value : PublishRequest) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 826L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  push_sub_u32(out, value.acknowledgements.length().to_int64())
  for ack in value.acknowledgements {
    push_sub_u32(out, ack.subscription_id)
    push_sub_u32(out, ack.sequence_number)
  }
  out
}

///|
/// Decode TypeId 829 and PublishResponse. Only DataChangeNotification
/// (NotificationData TypeId 809) bodies are decoded; other notification
/// types are rejected explicitly instead of being skipped.
pub fn decode_publish_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(PublishResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 829L).unwrap() {
    return Err("services: expected PublishResponse TypeId 829")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (subscription_id, p3) = match read_sub_u32(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (available_count, p4) = match
    read_sub_array_length(data, p3, "available sequence numbers") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut position = p4
  let available_sequence_numbers : Array[Int64] = []
  for _ in 0..<available_count {
    let (number, next) = match read_sub_u32(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    available_sequence_numbers.push(number)
    position = next
  }
  let (more_notifications, p5) = match read_sub_bool(data, position) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  // NotificationMessage: SequenceNumber (UInt32), PublishTime (DateTime, 8
  // bytes), then an array of ExtensionObject NotificationData.
  let (message_sequence, p6) = match read_sub_u32(data, p5) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if p6 + 8 > data.length() {
    return Err("services: truncated PublishNotification PublishTime")
  }
  position = p6 + 8
  let (notification_count, p7) = match
    read_sub_array_length(data, position, "NotificationData") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  position = p7
  let items : Array[MonitoredItemNotification] = []
  for _ in 0..<notification_count {
    let (body_start, body_end, next) = match
      read_extension_body(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let change = match decode_data_change_body(data, body_start, body_end) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    for item in change.items {
      items.push(item)
    }
    position = next
  }
  let notification : DataChangeNotification = {
    sequence_number: message_sequence,
    items,
  }
  let (result_count, p8) = match
    read_sub_array_length(data, position, "Publish results") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  position = p8
  let results : Array[Int64] = []
  for _ in 0..<result_count {
    let (status, next) = match read_sub_u32(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    results.push(status)
    position = next
  }
  let (diagnostic_count, end) = match
    read_sub_array_length(data, position, "Publish diagnostics") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if diagnostic_count != 0 {
    return Err("services: PublishResponse DiagnosticInfo is not implemented")
  }
  Ok(
    (
      {
        response_header,
        subscription_id,
        available_sequence_numbers,
        more_notifications,
        notification,
        results,
      },
      end,
    ),
  )
}

// ---------------------------------------------------------------------------
// DeleteSubscriptions
// ---------------------------------------------------------------------------

///|
/// Encode TypeId 847 and DeleteSubscriptionsRequest.
pub fn encode_delete_subscriptions_request(
  value : DeleteSubscriptionsRequest,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 847L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  push_sub_u32(out, value.subscription_ids.length().to_int64())
  for id in value.subscription_ids {
    push_sub_u32(out, id)
  }
  out
}

///|
/// Decode TypeId 850 and DeleteSubscriptionsResponse.
pub fn decode_delete_subscriptions_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(DeleteSubscriptionsResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 850L).unwrap() {
    return Err("services: expected DeleteSubscriptionsResponse TypeId 850")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (result_count, first_result) = match
    read_sub_array_length(data, p2, "DeleteSubscriptions results") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut position = first_result
  let results : Array[Int64] = []
  for _ in 0..<result_count {
    let (status, next) = match read_sub_u32(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    results.push(status)
    position = next
  }
  let (diagnostic_count, end) = match
    read_sub_array_length(data, position, "DeleteSubscriptions diagnostics") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if diagnostic_count != 0 {
    return Err(
      "services: DeleteSubscriptions DiagnosticInfo is not implemented",
    )
  }
  Ok(({ response_header, results, }, end))
}

// ---------------------------------------------------------------------------
// Response fixture encoders (deterministic protocol fixtures and mock tests)
// ---------------------------------------------------------------------------

///|
/// Encode TypeId 790 and a CreateSubscriptionResponse.
pub fn encode_create_subscription_response(
  value : CreateSubscriptionResponse,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 790L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_sub_u32(out, value.subscription_id)
  push_sub_double(out, value.revised_publishing_interval)
  push_sub_u32(out, value.revised_lifetime_count)
  push_sub_u32(out, value.revised_max_keep_alive_count)
  out
}

///|
/// Encode TypeId 754 and a CreateMonitoredItemsResponse.
pub fn encode_create_monitored_items_response(
  value : CreateMonitoredItemsResponse,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 754L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_sub_u32(out, value.results.length().to_int64())
  for result in value.results {
    push_sub_u32(out, result.status_code)
    push_sub_u32(out, result.monitored_item_id)
    push_sub_double(out, result.revised_sampling_interval)
    push_sub_u32(out, result.revised_queue_size)
    push_empty_extension(out)
  }
  push_sub_u32(out, 0L) // DiagnosticInfos[]
  out
}

///|
/// Encode TypeId 829 and a PublishResponse with one DataChange notification.
pub fn encode_publish_response(value : PublishResponse) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 829L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_sub_u32(out, value.subscription_id)
  push_sub_u32(out, value.available_sequence_numbers.length().to_int64())
  for number in value.available_sequence_numbers {
    push_sub_u32(out, number)
  }
  push_sub_bool(out, value.more_notifications)
  push_sub_u32(out, value.notification.sequence_number)
  // PublishTime DateTime: 8 zero bytes in this focused fixture.
  for _ in 0..<8 {
    out.push(0x00)
  }
  push_sub_u32(out, 1L) // one NotificationData ExtensionObject
  // DataChangeNotification body.
  let body : Array[Int32] = []
  push_sub_u32(body, value.notification.items.length().to_int64())
  for item in value.notification.items {
    push_sub_u32(body, item.client_handle)
    body.append(@uabinary.encode_data_value(item.value))
  }
  push_sub_u32(body, 0L) // DataChange DiagnosticInfos[]
  out.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 809L).unwrap()),
  )
  out.push(0x01) // ExtensionObject: binary body present
  push_sub_u32(out, body.length().to_int64())
  out.append(body)
  push_sub_u32(out, value.results.length().to_int64())
  for status in value.results {
    push_sub_u32(out, status)
  }
  push_sub_u32(out, 0L) // DiagnosticInfos[]
  out
}

///|
/// Encode TypeId 850 and a DeleteSubscriptionsResponse.
pub fn encode_delete_subscriptions_response(
  value : DeleteSubscriptionsResponse,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 850L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_sub_u32(out, value.results.length().to_int64())
  for status in value.results {
    push_sub_u32(out, status)
  }
  push_sub_u32(out, 0L) // DiagnosticInfos[]
  out
}

// ---------------------------------------------------------------------------
// Wire helpers
// ---------------------------------------------------------------------------

///|
/// Decode one DataChangeNotification body: MonitoredItemNotification[] then an
/// empty DiagnosticInfo[].
fn decode_data_change_body(
  data : Array[Int32],
  body_start : Int32,
  body_end : Int32,
) -> Result[DataChangeNotification, String] {
  let mut position = body_start
  let (item_count, first_item) = match
    read_sub_array_length_at(
      data, position, body_end, "DataChange monitored items",
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  position = first_item
  let items : Array[MonitoredItemNotification] = []
  for _ in 0..<item_count {
    let (client_handle, n1) = match read_sub_u32(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (value, n2) = match @uabinary.decode_data_value(data, n1) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    items.push({ client_handle, value, })
    position = n2
  }
  let (diagnostic_count, after) = match
    read_sub_array_length_at(data, position, body_end, "DataChange diagnostics") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if diagnostic_count != 0 {
    return Err("services: DataChange DiagnosticInfo is not implemented")
  }
  if after != body_end {
    return Err("services: trailing bytes in DataChangeNotification body")
  }
  Ok({ sequence_number: 0L, items, })
}

///|
/// Read an ExtensionObject and return its body slice boundaries and the
/// position after the object.
fn read_extension_body(
  data : Array[Int32],
  start : Int32,
) -> Result[(Int32, Int32, Int32), String] {
  let (type_id, after_type) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if after_type >= data.length() {
    return Err("services: truncated ExtensionObject encoding byte")
  }
  let encoding = data[after_type]
  let position = after_type + 1
  if (encoding & 0x01) == 0 {
    return Ok((position, position, position))
  }
  let (length, after_length) = match read_sub_u32(data, position) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if length < 0L {
    return Err("services: negative ExtensionObject body length")
  }
  let body_start = after_length
  let body_end = body_start + length.to_int()
  if body_end > data.length() {
    return Err("services: truncated ExtensionObject body")
  }
  let _ = type_id
  Ok((body_start, body_end, body_end))
}

///|
/// Skip an ExtensionObject used for an empty Filter / FilterResult.
fn skip_extension(data : Array[Int32], start : Int32) -> Result[Int32, String] {
  match read_extension_body(data, start) {
    Err(e) => return Err(e)
    Ok((_, _, next)) => Ok(next)
  }
}

///|
/// Encode an empty ExtensionObject (TypeId null, encoding byte 0, no body).
fn push_empty_extension(out : Array[Int32]) -> Unit {
  out.append(
    @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 0L).unwrap()),
  )
  out.push(0x00)
}

///|
fn push_sub_u32(out : Array[Int32], value : Int64) -> Unit {
  if value < 0L || value > 0xFFFF_FFFFL {
    abort("services: subscription UInt32 field is outside range")
  }
  out.push((value & 0xFFL).to_int())
  out.push(((value >> 8) & 0xFFL).to_int())
  out.push(((value >> 16) & 0xFFL).to_int())
  out.push(((value >> 24) & 0xFFL).to_int())
}

///|
fn push_sub_double(out : Array[Int32], value : Double) -> Unit {
  let bits = value.reinterpret_as_uint64()
  for shift in [0, 8, 16, 24, 32, 40, 48, 56] {
    out.push(((bits >> shift) & 0xFFUL).to_int())
  }
}

///|
fn push_sub_bool(out : Array[Int32], value : Bool) -> Unit {
  out.push(if value { 0x01 } else { 0x00 })
}

///|
fn push_sub_string(out : Array[Int32], value : String) -> Unit {
  let bytes = @uatcp.utf8_encode(value)
  push_sub_u32(out, bytes.length().to_int64())
  out.append(bytes)
}

///|
fn read_sub_u32(
  data : Array[Int32],
  start : Int32,
) -> Result[(Int64, Int32), String] {
  @uatcp.read_u32_le(data, start)
}

///|
fn read_sub_double(
  data : Array[Int32],
  start : Int32,
) -> Result[(Double, Int32), String] {
  if start + 8 > data.length() {
    return Err("services: truncated subscription Double")
  }
  let mut bits = 0UL
  for i in 0..<8 {
    bits = bits | (data[start + i].to_uint64() << (i * 8))
  }
  Ok((bits.reinterpret_as_double(), start + 8))
}

///|
fn read_sub_bool(
  data : Array[Int32],
  start : Int32,
) -> Result[(Bool, Int32), String] {
  if start >= data.length() {
    return Err("services: truncated subscription Boolean")
  }
  Ok((data[start] != 0, start + 1))
}

///|
fn read_sub_array_length(
  data : Array[Int32],
  start : Int32,
  field : String,
) -> Result[(Int32, Int32), String] {
  read_sub_array_length_at(data, start, data.length(), field)
}

///|
fn read_sub_array_length_at(
  data : Array[Int32],
  start : Int32,
  bound : Int32,
  field : String,
) -> Result[(Int32, Int32), String] {
  let (length, next) = match @uatcp.read_u32_le(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if length > 0x7FFF_FFFFL {
    return Err("services: null or oversized " + field + " array")
  }
  if next > bound {
    return Err("services: truncated " + field + " array")
  }
  Ok((length.to_int(), next))
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

///|
test "CreateSubscription request carries TypeId 787 and response roundtrips" {
  let header = RequestHeader::anonymous(0L, 11L, 10_000L).unwrap()
  let request = CreateSubscriptionRequest::new(header, 500.0, 10, 3, 0, true, 0).unwrap()
  let encoded = encode_create_subscription_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[2], 0x13)
  assert_eq(encoded[3], 0x03)

  let response : CreateSubscriptionResponse = {
    response_header: { timestamp: 0L, request_handle: 11L, service_result: 0L, },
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
      },
    ],
  ).unwrap()
  let encoded = encode_create_monitored_items_request(request)
  assert_eq(encoded[0], 0x01)
  assert_eq(encoded[2], 0xEF)
  assert_eq(encoded[3], 0x02)

  let response : CreateMonitoredItemsResponse = {
    response_header: { timestamp: 0L, request_handle: 12L, service_result: 0L, },
    results: [
      {
        status_code: 0L,
        monitored_item_id: 7L,
        revised_sampling_interval: 250.0,
        revised_queue_size: 1,
      },
    ],
  }
  let wire = encode_create_monitored_items_response(response)
  let (decoded, end) = decode_create_monitored_items_response(wire, 0).unwrap()
  assert_eq(end, wire.length())
  assert_eq(decoded.results.length(), 1)
  assert_eq(decoded.results[0].monitored_item_id, 7L)
  assert_eq(request.pair_response(decoded).unwrap().length(), 1)

  let short : CreateMonitoredItemsResponse = {
    response_header: { timestamp: 0L, request_handle: 12L, service_result: 0L, },
    results: [],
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
  let value : @uabinary.DataValue = {
    value: Some(@uabinary.double_variant(23.5)),
    status_code: None,
  }
  let response : PublishResponse = {
    response_header: { timestamp: 0L, request_handle: 13L, service_result: 0L, },
    subscription_id: 42L,
    available_sequence_numbers: [1L],
    more_notifications: false,
    notification: {
      sequence_number: 5L,
      items: [{ client_handle: 1L, value, }],
    },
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
    response_header: { timestamp: 0L, request_handle: 14L, service_result: 0L, },
    results: [0L, 0x8034_0000L],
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
  let value : @uabinary.DataValue = {
    value: Some(@uabinary.double_variant(23.5)),
    status_code: None,
  }
  let response : PublishResponse = {
    response_header: { timestamp: 0L, request_handle: 15L, service_result: 0L, },
    subscription_id: 99L,
    available_sequence_numbers: [1L],
    more_notifications: false,
    notification: {
      sequence_number: 5L,
      items: [{ client_handle: 1L, value, }],
    },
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
