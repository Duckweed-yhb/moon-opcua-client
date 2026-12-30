///|
/// Subscription closed loop: CreateSubscription, CreateMonitoredItems,
/// DeleteMonitoredItems, Publish (DataChange, Event, and StatusChange
/// notifications, with sequence acknowledgements), Republish,
/// TransferSubscriptions, and DeleteSubscriptions.
///
/// Binary TypeIds below are from OPC UA Part 5 ObjectIds (asyncua
/// `ua/object_ids.py`, node-opcua `opcua_node_ids`):
///   CreateSubscriptionRequest 787 / Response 790
///   CreateMonitoredItemsRequest 751 / Response 754
///   DeleteMonitoredItemsRequest 781 / Response 784
///   PublishRequest 826 / Response 829
///   RepublishRequest 832 / Response 835
///   TransferSubscriptionsRequest 841 / Response 844
///   DeleteSubscriptionsRequest 847 / Response 850
/// NotificationData bodies carry the DefaultBinary encoding ids, not the data
/// type ids: DataChangeNotification 811, StatusChangeNotification 820,
/// EventNotificationList 916. Every response this module decodes exposes its
/// DiagnosticInfo array, so a server diagnostic is never dropped on the floor.

///|
/// One monitored item requested by CreateMonitoredItems.
#derive(Eq, Debug)
pub(all) struct MonitoredItem {
  client_handle : Int64
  node_id : @uabinary.NodeId
  sampling_interval : Double
  queue_size : Int64
  discard_oldest : Bool
  /// Attribute to monitor: 13 (Value) for data changes, 12 (EventNotifier) for
  /// events.
  attribute_id : Int64
  /// Present for an event monitored item; selects the event fields to return.
  event_filter : EventFilter?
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
  diagnostics : Array[@uabinary.DiagnosticInfo]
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
/// Decoded DataChangeNotification (NotificationData TypeId 811).
#derive(Eq, Debug)
pub(all) struct DataChangeNotification {
  sequence_number : Int64
  items : Array[MonitoredItemNotification]
  diagnostics : Array[@uabinary.DiagnosticInfo]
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
  /// NotificationMessage PublishTime (UA DateTime ticks).
  publish_time : Int64
  /// Ordered per-body view of everything this response carried.
  notifications : Array[SubscriptionNotification]
  /// Aggregated DataChange view: the response sequence number plus the
  /// monitored-item notifications of every DataChange body in order.
  notification : DataChangeNotification
  results : Array[Int64]
  diagnostics : Array[@uabinary.DiagnosticInfo]
}

///|
/// NotificationMessage carried by Publish and Republish responses.
#derive(Eq, Debug)
pub(all) struct NotificationMessage {
  sequence_number : Int64
  publish_time : Int64
  notifications : Array[SubscriptionNotification]
  /// Aggregated DataChange view across all DataChange bodies in order.
  notification : DataChangeNotification
}

///|
/// Republish request model: asks one Subscription to retransmit one already
/// sent NotificationMessage (OPC 10000-4 §5.14.6).
#derive(Eq, Debug)
pub(all) struct RepublishRequest {
  request_header : RequestHeader
  subscription_id : Int64
  retransmit_sequence_number : Int64
}

///|
/// Republish response model: ResponseHeader plus the requested
/// NotificationMessage. A bad ServiceResult (for example
/// Bad_MessageNotAvailable 0x807B0000) is preserved on the header.
#derive(Eq, Debug)
pub(all) struct RepublishResponse {
  response_header : ResponseHeader
  notification_message : NotificationMessage
}

///|
/// DeleteMonitoredItems request model.
#derive(Eq, Debug)
pub(all) struct DeleteMonitoredItemsRequest {
  request_header : RequestHeader
  subscription_id : Int64
  monitored_item_ids : Array[Int64]
}

///|
/// DeleteMonitoredItems response model.
#derive(Eq, Debug)
pub(all) struct DeleteMonitoredItemsResponse {
  response_header : ResponseHeader
  results : Array[Int64]
  diagnostics : Array[@uabinary.DiagnosticInfo]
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
  diagnostics : Array[@uabinary.DiagnosticInfo]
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
/// Validate a DeleteMonitoredItems request: at least one id must be supplied
/// and no id may be negative.
pub fn DeleteMonitoredItemsRequest::new(
  request_header : RequestHeader,
  subscription_id : Int64,
  monitored_item_ids : Array[Int64],
) -> Result[DeleteMonitoredItemsRequest, String] {
  if subscription_id < 0L {
    return Err("services: subscription id cannot be negative")
  }
  if monitored_item_ids.length() == 0 {
    return Err("services: DeleteMonitoredItems requires at least one id")
  }
  for id in monitored_item_ids {
    if id < 0L {
      return Err("services: monitored item id cannot be negative")
    }
  }
  Ok({ request_header, subscription_id, monitored_item_ids, })
}

///|
/// Validate a Republish request: subscription id and retransmit sequence
/// number must be non-negative.
pub fn RepublishRequest::new(
  request_header : RequestHeader,
  subscription_id : Int64,
  retransmit_sequence_number : Int64,
) -> Result[RepublishRequest, String] {
  if subscription_id < 0L {
    return Err("services: subscription id cannot be negative")
  }
  if retransmit_sequence_number < 0L {
    return Err("services: retransmit sequence number cannot be negative")
  }
  Ok({ request_header, subscription_id, retransmit_sequence_number, })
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
/// Encode TypeId 751 and CreateMonitoredItemsRequest without a DataChangeFilter.
/// The signature is unchanged; callers that need a DataChangeFilter use
/// `encode_create_monitored_items_request_with_data_change_filters`.
pub fn encode_create_monitored_items_request(
  value : CreateMonitoredItemsRequest,
) -> Array[Int32] {
  let filters : Array[DataChangeFilter?] = []
  for _ in value.items {
    filters.push(None)
  }
  match
    encode_create_monitored_items_request_with_data_change_filters(
      value, filters,
    ) {
    Ok(out) => out
    Err(reason) => abort(reason)
  }
}

///|
/// Encode TypeId 751 and CreateMonitoredItemsRequest with one optional
/// DataChangeFilter per monitored item (MonitoringFilter binary encoding id
/// 724). The filters array must align positionally with the request items, and
/// an item cannot carry both an EventFilter and a DataChangeFilter.
pub fn encode_create_monitored_items_request_with_data_change_filters(
  value : CreateMonitoredItemsRequest,
  data_change_filters : Array[DataChangeFilter?],
) -> Result[Array[Int32], String] {
  if data_change_filters.length() != value.items.length() {
    return Err(
      "services: data change filter count " +
      data_change_filters.length().to_string() +
      " does not match monitored item count " +
      value.items.length().to_string(),
    )
  }
  for i in 0..<value.items.length() {
    match (value.items[i].event_filter, data_change_filters[i]) {
      (Some(_), Some(_)) =>
        return Err(
          "services: monitored item " +
          i.to_string() +
          " cannot carry both EventFilter and DataChangeFilter",
        )
      _ => ()
    }
  }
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
  for i, item in value.items {
    // ItemToMonitor: the configured attribute (13 Value, 12 EventNotifier).
    out.append(@uabinary.encode_node_id(item.node_id))
    push_sub_u32(out, item.attribute_id)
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
    push_monitoring_filter(out, item.event_filter, data_change_filters[i])
    push_sub_u32(out, item.queue_size)
    push_sub_bool(out, item.discard_oldest)
  }
  Ok(out)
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
  let (diagnostic_count, diagnostic_start) = match
    read_sub_array_length(data, position, "MonitoredItems diagnostics") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (diagnostics, response_end) = match
    decode_diagnostic_info_array(data, diagnostic_start, diagnostic_count) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(({ response_header, results, diagnostics, }, response_end))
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
  let (message, p6) = match decode_notification_message(data, p5) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (result_count, p8) = match
    read_sub_array_length(data, p6, "Publish results") {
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
  let diagnostics = match
    decode_diagnostic_info_array(data, end, diagnostic_count) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (diagnostics, diagnostic_end) = diagnostics
  Ok(
    (
      {
        response_header,
        subscription_id,
        available_sequence_numbers,
        more_notifications,
        publish_time: message.publish_time,
        notifications: message.notifications,
        notification: message.notification,
        results,
        diagnostics,
      },
      diagnostic_end,
    ),
  )
}

///|
/// Decode one NotificationMessage: SequenceNumber (UInt32), PublishTime
/// (DateTime, 8 bytes), then an array of ExtensionObject NotificationData.
fn decode_notification_message(
  data : Array[Int32],
  start : Int32,
) -> Result[(NotificationMessage, Int32), String] {
  let (message_sequence, p1) = match read_sub_u32(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (publish_time, p2) = match read_sub_datetime(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (notification_count, p3) = match
    read_sub_array_length(data, p2, "NotificationData") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut position = p3
  let notifications : Array[SubscriptionNotification] = []
  for _ in 0..<notification_count {
    let (body_type, body_start, body_end, next) = match
      read_extension_object(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if body_type == data_change_notification_body_id() {
      let change = match decode_data_change_body(data, body_start, body_end) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      notifications.push(SubscriptionNotification::DataChange(change))
    } else if body_type == event_notification_list_body_id() {
      let events = match
        decode_event_notification_list_body(data, body_start, body_end) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      notifications.push(SubscriptionNotification::Events(events))
    } else if body_type == status_change_notification_body_id() {
      let change = match decode_status_change_body(data, body_start, body_end) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      notifications.push(SubscriptionNotification::StatusChange(change))
    } else {
      return Err(
        "services: unsupported NotificationData type " +
        describe_type_id(body_type),
      )
    }
    position = next
  }
  let notification : DataChangeNotification = {
    sequence_number: message_sequence,
    items: aggregated_data_change_items(notifications),
    diagnostics: [],
  }
  Ok(
    (
      {
        sequence_number: message_sequence,
        publish_time,
        notifications,
        notification,
      },
      position,
    ),
  )
}

// ---------------------------------------------------------------------------
// Republish
// ---------------------------------------------------------------------------

///|
/// Encode TypeId 832 and RepublishRequest.
pub fn encode_republish_request(value : RepublishRequest) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 832L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  push_sub_u32(out, value.subscription_id)
  push_sub_u32(out, value.retransmit_sequence_number)
  out
}

///|
/// Decode TypeId 835 and RepublishResponse. The ResponseHeader ServiceResult
/// is preserved verbatim; Bad_MessageNotAvailable (0x807B0000) and
/// Bad_SubscriptionIdInvalid (0x80280000) are not rejected by the decoder.
pub fn decode_republish_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(RepublishResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 835L).unwrap() {
    return Err("services: expected RepublishResponse TypeId 835")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (notification_message, end) = match
    decode_notification_message(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(({ response_header, notification_message, }, end))
}

// ---------------------------------------------------------------------------
// DeleteMonitoredItems
// ---------------------------------------------------------------------------

///|
/// Encode TypeId 781 and DeleteMonitoredItemsRequest.
pub fn encode_delete_monitored_items_request(
  value : DeleteMonitoredItemsRequest,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 781L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  push_sub_u32(out, value.subscription_id)
  push_sub_u32(out, value.monitored_item_ids.length().to_int64())
  for id in value.monitored_item_ids {
    push_sub_u32(out, id)
  }
  out
}

///|
/// Decode TypeId 784 and DeleteMonitoredItemsResponse.
pub fn decode_delete_monitored_items_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(DeleteMonitoredItemsResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 784L).unwrap() {
    return Err("services: expected DeleteMonitoredItemsResponse TypeId 784")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (result_count, first_result) = match
    read_sub_array_length(data, p2, "DeleteMonitoredItems results") {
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
  let (diagnostic_count, diagnostic_start) = match
    read_sub_array_length(data, position, "DeleteMonitoredItems diagnostics") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (diagnostics, response_end) = match
    decode_diagnostic_info_array(data, diagnostic_start, diagnostic_count) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(({ response_header, results, diagnostics, }, response_end))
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
  let (diagnostic_count, diagnostic_start) = match
    read_sub_array_length(data, position, "DeleteSubscriptions diagnostics") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (diagnostics, response_end) = match
    decode_diagnostic_info_array(data, diagnostic_start, diagnostic_count) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(({ response_header, results, diagnostics, }, response_end))
}

// ---------------------------------------------------------------------------
// TransferSubscriptions
// ---------------------------------------------------------------------------

///|
/// One entry in TransferSubscriptionsResponse.results: the transfer status of
/// one Subscription plus the sequence numbers still available for
/// retransmission (OPC 10000-4 §5.14.7 Table 94).
#derive(Eq, Debug)
pub(all) struct TransferResult {
  status_code : Int64
  available_sequence_numbers : Array[Int64]
}

///|
/// TransferSubscriptions request model: moves Subscriptions and their
/// MonitoredItems to the Session named by the RequestHeader token
/// (OPC 10000-4 §5.14.7).
#derive(Eq, Debug)
pub(all) struct TransferSubscriptionsRequest {
  request_header : RequestHeader
  subscription_ids : Array[Int64]
  send_initial_values : Bool
}

///|
/// TransferSubscriptions response model: per-subscription TransferResult in
/// request order plus DiagnosticInfo.
#derive(Eq, Debug)
pub(all) struct TransferSubscriptionsResponse {
  response_header : ResponseHeader
  results : Array[TransferResult]
  diagnostics : Array[@uabinary.DiagnosticInfo]
}

///|
/// Validate a TransferSubscriptions request: at least one id must be supplied
/// and no id may be negative.
pub fn TransferSubscriptionsRequest::new(
  request_header : RequestHeader,
  subscription_ids : Array[Int64],
  send_initial_values : Bool,
) -> Result[TransferSubscriptionsRequest, String] {
  if subscription_ids.length() == 0 {
    return Err("services: TransferSubscriptions requires at least one id")
  }
  for id in subscription_ids {
    if id < 0L {
      return Err("services: subscription id cannot be negative")
    }
  }
  Ok({ request_header, subscription_ids, send_initial_values, })
}

///|
/// Encode TypeId 841 and TransferSubscriptionsRequest.
pub fn encode_transfer_subscriptions_request(
  value : TransferSubscriptionsRequest,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 841L).unwrap(),
  )
  out.append(encode_request_header(value.request_header))
  push_sub_u32(out, value.subscription_ids.length().to_int64())
  for id in value.subscription_ids {
    push_sub_u32(out, id)
  }
  push_sub_bool(out, value.send_initial_values)
  out
}

///|
/// Decode TypeId 844 and TransferSubscriptionsResponse. The ResponseHeader
/// ServiceResult is preserved verbatim; per-subscription status codes
/// (Bad_SubscriptionIdInvalid 0x80280000, Bad_UserAccessDenied 0x801F0000,
/// Bad_NothingToDo 0x80340000) stay on each TransferResult.
pub fn decode_transfer_subscriptions_response(
  data : Array[Int32],
  start : Int32,
) -> Result[(TransferSubscriptionsResponse, Int32), String] {
  let (type_id, p1) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 844L).unwrap() {
    return Err("services: expected TransferSubscriptionsResponse TypeId 844")
  }
  let (response_header, p2) = match decode_response_header(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (result_count, first_result) = match
    read_sub_array_length(data, p2, "TransferSubscriptions results") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut position = first_result
  let results : Array[TransferResult] = []
  for _ in 0..<result_count {
    let (status_code, n1) = match read_sub_u32(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (sequence_count, sequence_start) = match
      read_sub_array_length(data, n1, "TransferResult availableSequenceNumbers") {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let mut cursor = sequence_start
    let sequence_numbers : Array[Int64] = []
    for _ in 0..<sequence_count {
      let (number, next) = match read_sub_u32(data, cursor) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      sequence_numbers.push(number)
      cursor = next
    }
    results.push({ status_code, available_sequence_numbers: sequence_numbers, })
    position = cursor
  }
  let (diagnostic_count, diagnostic_start) = match
    read_sub_array_length(data, position, "TransferSubscriptions diagnostics") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (diagnostics, response_end) = match
    decode_diagnostic_info_array(data, diagnostic_start, diagnostic_count) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok(({ response_header, results, diagnostics, }, response_end))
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
  out.append(@uabinary.encode_diagnostic_info_array(value.diagnostics))
  out
}

///|
/// Encode TypeId 829 and a PublishResponse. Bodies come from `notifications`
/// when it is non-empty, otherwise from the aggregated `notification`; that
/// keeps a DataChange-only fixture working.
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
  push_notification_message(out, {
    sequence_number: value.notification.sequence_number,
    publish_time: value.publish_time,
    notifications: value.notifications,
    notification: value.notification,
  })
  push_sub_u32(out, value.results.length().to_int64())
  for status in value.results {
    push_sub_u32(out, status)
  }
  push_sub_u32(out, value.diagnostics.length().to_int64())
  for diagnostic in value.diagnostics {
    out.append(@uabinary.encode_diagnostic_info(diagnostic))
  }
  out
}

///|
/// Encode one NotificationMessage body inside a fixture response: sequence
/// number, PublishTime (8 bytes), then NotificationData ExtensionObjects.
fn push_notification_message(
  out : Array[Int32],
  message : NotificationMessage,
) -> Unit {
  push_sub_u32(out, message.sequence_number)
  push_sub_datetime(out, message.publish_time)
  let bodies = notification_fixture_bodies(
    message.notifications,
    message.notification,
  )
  push_sub_u32(out, bodies.length().to_int64())
  for body_info in bodies {
    let (body_type, body) = body_info
    out.append(@uabinary.encode_node_id(body_type))
    out.push(0x01) // ExtensionObject: binary body present
    push_sub_u32(out, body.length().to_int64())
    out.append(body)
  }
}

///|
/// Encode TypeId 835 and a RepublishResponse fixture.
pub fn encode_republish_response(value : RepublishResponse) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 835L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_notification_message(out, value.notification_message)
  out
}

///|
/// Encode the NotificationData bodies of one NotificationMessage fixture.
fn notification_fixture_bodies(
  notifications : Array[SubscriptionNotification],
  notification : DataChangeNotification,
) -> Array[(@uabinary.NodeId, Array[Int32])] {
  let bodies : Array[(@uabinary.NodeId, Array[Int32])] = []
  for item in notifications {
    match item {
      DataChange(change) =>
        bodies.push(
          (data_change_notification_body_id(), push_data_change_body(change)),
        )
      Events(list) =>
        bodies.push(
          (event_notification_list_body_id(), push_event_list_body(list)),
        )
      StatusChange(change) =>
        bodies.push(
          (
            status_change_notification_body_id(),
            push_status_change_body(change),
          ),
        )
    }
  }
  if bodies.length() == 0 && notification.items.length() > 0 {
    bodies.push(
      (data_change_notification_body_id(), push_data_change_body(notification)),
    )
  }
  bodies
}

///|
fn push_data_change_body(change : DataChangeNotification) -> Array[Int32] {
  let body : Array[Int32] = []
  push_sub_u32(body, change.items.length().to_int64())
  for item in change.items {
    push_sub_u32(body, item.client_handle)
    body.append(@uabinary.encode_data_value(item.value))
  }
  push_sub_u32(body, change.diagnostics.length().to_int64())
  for diagnostic in change.diagnostics {
    body.append(@uabinary.encode_diagnostic_info(diagnostic))
  }
  body
}

///|
fn push_event_list_body(list : EventNotificationList) -> Array[Int32] {
  let body : Array[Int32] = []
  push_sub_u32(body, list.events.length().to_int64())
  for event in list.events {
    push_sub_u32(body, event.client_handle)
    push_sub_u32(body, event.event_fields.length().to_int64())
    for field in event.event_fields {
      body.append(@uabinary.encode_variant(field))
    }
  }
  // EventNotificationList has no trailing DiagnosticInfos array, matching the
  // decoder above.
  body
}

///|
fn push_status_change_body(change : StatusChangeNotification) -> Array[Int32] {
  let body : Array[Int32] = []
  push_sub_u32(body, change.status)
  body.append(@uabinary.encode_diagnostic_info(change.diagnostic))
  body
}

///|
/// Encode TypeId 784 and a DeleteMonitoredItemsResponse.
pub fn encode_delete_monitored_items_response(
  value : DeleteMonitoredItemsResponse,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 784L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_sub_u32(out, value.results.length().to_int64())
  for status in value.results {
    push_sub_u32(out, status)
  }
  out.append(@uabinary.encode_diagnostic_info_array(value.diagnostics))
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
  out.append(@uabinary.encode_diagnostic_info_array(value.diagnostics))
  out
}

///|
/// Encode TypeId 844 and a TransferSubscriptionsResponse fixture.
pub fn encode_transfer_subscriptions_response(
  value : TransferSubscriptionsResponse,
) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 844L).unwrap(),
  )
  out.append(encode_response_header(value.response_header))
  push_sub_u32(out, value.results.length().to_int64())
  for result in value.results {
    push_sub_u32(out, result.status_code)
    push_sub_u32(out, result.available_sequence_numbers.length().to_int64())
    for number in result.available_sequence_numbers {
      push_sub_u32(out, number)
    }
  }
  out.append(@uabinary.encode_diagnostic_info_array(value.diagnostics))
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
  let diagnostics = match
    decode_diagnostic_info_array(data, after, diagnostic_count) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (diagnostics, end) = diagnostics
  if end != body_end {
    return Err("services: trailing bytes in DataChangeNotification body")
  }
  Ok({ sequence_number: 0L, items, diagnostics, })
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
fn push_sub_datetime(out : Array[Int32], value : Int64) -> Unit {
  let bits = value.reinterpret_as_uint64()
  for shift in [0, 8, 16, 24, 32, 40, 48, 56] {
    out.push(((bits >> shift) & 0xFFUL).to_int())
  }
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
fn read_sub_datetime(
  data : Array[Int32],
  start : Int32,
) -> Result[(Int64, Int32), String] {
  if start + 8 > data.length() {
    return Err("services: truncated PublishNotification PublishTime")
  }
  let mut bits = 0UL
  for i in 0..<8 {
    bits = bits | (data[start + i].to_uint64() << (i * 8))
  }
  Ok((bits.reinterpret_as_int64(), start + 8))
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
  if length == 0xFFFF_FFFFL {
    // A null array is the spec's encoding of "no elements"; open62541 uses it
    // where asyncua and node-opcua send an explicit zero length.
    return Ok((0, next))
  }
  if length > 0x7FFF_FFFFL {
    return Err("services: oversized " + field + " array")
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
/// One event notification: the client handle it belongs to plus the field
/// values in select-clause order. The raw Variants are kept so no
/// select-clause interpretation is lost.
#derive(Eq, Debug)
pub(all) struct EventNotification {
  client_handle : Int64
  event_fields : Array[@uabinary.Variant]
}

///|
/// Decoded EventNotificationList (NotificationData TypeId 916).
#derive(Eq, Debug)
pub(all) struct EventNotificationList {
  events : Array[EventNotification]
  diagnostics : Array[@uabinary.DiagnosticInfo]
}

///|
/// Decoded StatusChangeNotification (NotificationData TypeId 820). This body
/// carries one DiagnosticInfo, not an array.
#derive(Eq, Debug)
pub(all) struct StatusChangeNotification {
  status : Int64
  diagnostic : @uabinary.DiagnosticInfo
}

///|
/// One decoded NotificationData body, in the order the server sent it. A single
/// Publish response may carry several bodies, so this ordered list is the
/// authoritative view; `PublishResponse::notification` keeps the aggregated
/// DataChange view for callers that only read value changes.
#derive(Eq, Debug)
pub(all) enum SubscriptionNotification {
  DataChange(DataChangeNotification)
  Events(EventNotificationList)
  StatusChange(StatusChangeNotification)
}

///|
/// The sequence number of this Publish response's NotificationMessage, which is
/// the number a Publish acknowledgement refers to.
pub fn PublishResponse::sequence_number(self : PublishResponse) -> Int64 {
  self.notification.sequence_number
}

///|
/// Every event of this response, flattened in body order.
pub fn PublishResponse::events(
  self : PublishResponse,
) -> Array[EventNotification] {
  let out : Array[EventNotification] = []
  for notification in self.notifications {
    match notification {
      Events(list) =>
        for event in list.events {
          out.push(event)
        }
      _ => ()
    }
  }
  out
}

///|
/// The first StatusChange body of this response, if it carried one.
pub fn PublishResponse::status_change(
  self : PublishResponse,
) -> StatusChangeNotification? {
  for notification in self.notifications {
    match notification {
      StatusChange(change) => return Some(change)
      _ => ()
    }
  }
  None
}

///|
/// Upper bound on decoded DiagnosticInfo entries in one subscription response,
/// so a hostile response cannot drive unbounded decoding work.
const MAX_SUBSCRIPTION_DIAGNOSTICS : Int32 = 4096

///|
/// DefaultBinary encoding id of DataChangeNotification.
fn data_change_notification_body_id() -> @uabinary.NodeId {
  @uabinary.numeric_node_id(0, 811L).unwrap()
}

///|
/// DefaultBinary encoding id of EventNotificationList.
fn event_notification_list_body_id() -> @uabinary.NodeId {
  @uabinary.numeric_node_id(0, 916L).unwrap()
}

///|
/// DefaultBinary encoding id of StatusChangeNotification.
fn status_change_notification_body_id() -> @uabinary.NodeId {
  @uabinary.numeric_node_id(0, 820L).unwrap()
}

///|
/// Flatten the monitored-item notifications of every DataChange body, keeping
/// body order, for the aggregated `PublishResponse::notification` view.
fn aggregated_data_change_items(
  notifications : Array[SubscriptionNotification],
) -> Array[MonitoredItemNotification] {
  let items : Array[MonitoredItemNotification] = []
  for entry in notifications {
    match entry {
      DataChange(change) =>
        for item in change.items {
          items.push(item)
        }
      _ => ()
    }
  }
  items
}

///|
/// Decode `count` DiagnosticInfo entries starting at `start`.
fn decode_diagnostic_info_array(
  data : Array[Int32],
  start : Int32,
  count : Int32,
) -> Result[(Array[@uabinary.DiagnosticInfo], Int32), String] {
  if count > MAX_SUBSCRIPTION_DIAGNOSTICS {
    return Err("services: diagnostic array exceeds the decode cap")
  }
  let mut position = start
  let diagnostics : Array[@uabinary.DiagnosticInfo] = []
  for _ in 0..<count {
    let (diagnostic, next) = match
      @uabinary.decode_diagnostic_info(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    diagnostics.push(diagnostic)
    position = next
  }
  Ok((diagnostics, position))
}

///|
/// Read an ExtensionObject and return its body TypeId, body slice boundaries,
/// and the position after it. The TypeId is what tells the NotificationData
/// kinds apart, so it must not be discarded.
fn read_extension_object(
  data : Array[Int32],
  start : Int32,
) -> Result[(@uabinary.NodeId, Int32, Int32, Int32), String] {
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
    return Ok((type_id, position, position, position))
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
  Ok((type_id, body_start, body_end, body_end))
}

///|
/// Decode one EventNotificationList body: EventNotification[] then
/// DiagnosticInfo[]. Each EventNotification is ClientHandle + EventFields[].
fn decode_event_notification_list_body(
  data : Array[Int32],
  body_start : Int32,
  body_end : Int32,
) -> Result[EventNotificationList, String] {
  let (event_count, first_event) = match
    read_sub_array_length_at(data, body_start, body_end, "EventNotifications") {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let mut position = first_event
  let events : Array[EventNotification] = []
  for _ in 0..<event_count {
    let (client_handle, next) = match read_sub_u32(data, position) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (field_count, first_field) = match
      read_sub_array_length_at(data, next, body_end, "EventFields") {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let mut field_position = first_field
    let event_fields : Array[@uabinary.Variant] = []
    for _ in 0..<field_count {
      let (field, after) = match
        @uabinary.decode_variant(data, field_position) {
        Err(e) => return Err(e)
        Ok(value) => value
      }
      event_fields.push(field)
      field_position = after
    }
    events.push({ client_handle, event_fields, })
    position = field_position
  }
  // EventNotificationList carries only the Events array; DataChangeNotification
  // is the only notification body with a trailing DiagnosticInfos array.
  if position != body_end {
    return Err("services: trailing bytes in EventNotificationList body")
  }
  Ok({ events, diagnostics: [], })
}

///|
/// Decode one StatusChangeNotification body: StatusCode then one
/// DiagnosticInfo.
fn decode_status_change_body(
  data : Array[Int32],
  body_start : Int32,
  body_end : Int32,
) -> Result[StatusChangeNotification, String] {
  let (status, next) = match read_sub_u32(data, body_start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (diagnostic, end) = match @uabinary.decode_diagnostic_info(data, next) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body_end {
    return Err("services: trailing bytes in StatusChangeNotification body")
  }
  Ok({ status, diagnostic, })
}

///|
/// DataChangeTrigger selection for a DataChangeFilter (Part 4).
#derive(Eq, Debug)
pub(all) enum DataChangeTrigger {
  Status
  StatusValue
  StatusValueTimestamp
}

///|
/// DeadbandType selection for a DataChangeFilter (Part 4).
#derive(Eq, Debug)
pub(all) enum DeadbandType {
  NoDeadband
  Absolute
  Percent
}

///|
/// DataChangeFilter for a value monitored item: what change triggers a
/// notification and which deadband suppresses small changes.
#derive(Eq, Debug)
pub(all) struct DataChangeFilter {
  trigger : DataChangeTrigger
  deadband_type : DeadbandType
  deadband_value : Double
}

///|
/// Validate a DataChangeFilter. The value must be finite and non-negative;
/// Percent is restricted to 0..100 and NoDeadband requires zero.
pub fn DataChangeFilter::new(
  trigger : DataChangeTrigger,
  deadband_type : DeadbandType,
  deadband_value : Double,
) -> Result[DataChangeFilter, String] {
  if !deadband_value.is_finite() {
    return Err("services: deadband value must be finite")
  }
  if deadband_value < 0.0 {
    return Err("services: deadband value cannot be negative")
  }
  match deadband_type {
    DeadbandType::NoDeadband =>
      if deadband_value != 0.0 {
        return Err(
          "services: deadband value must be zero when deadband type is None",
        )
      }
    DeadbandType::Absolute => ()
    DeadbandType::Percent =>
      if deadband_value > 100.0 {
        return Err("services: percent deadband value must be in 0..100")
      }
  }
  Ok({ trigger, deadband_type, deadband_value, })
}

///|
fn data_change_trigger_code(trigger : DataChangeTrigger) -> Int64 {
  match trigger {
    DataChangeTrigger::Status => 0L
    DataChangeTrigger::StatusValue => 1L
    DataChangeTrigger::StatusValueTimestamp => 2L
  }
}

///|
fn data_change_trigger_from_code(
  code : Int64,
) -> Result[DataChangeTrigger, String] {
  match code {
    0L => Ok(DataChangeTrigger::Status)
    1L => Ok(DataChangeTrigger::StatusValue)
    2L => Ok(DataChangeTrigger::StatusValueTimestamp)
    _ => Err("services: unknown DataChangeTrigger " + code.to_string())
  }
}

///|
fn deadband_type_code(deadband_type : DeadbandType) -> Int64 {
  match deadband_type {
    DeadbandType::NoDeadband => 0L
    DeadbandType::Absolute => 1L
    DeadbandType::Percent => 2L
  }
}

///|
fn deadband_type_from_code(code : Int64) -> Result[DeadbandType, String] {
  match code {
    0L => Ok(DeadbandType::NoDeadband)
    1L => Ok(DeadbandType::Absolute)
    2L => Ok(DeadbandType::Percent)
    _ => Err("services: unknown DeadbandType " + code.to_string())
  }
}

///|
/// Encode a DataChangeFilter ExtensionObject (binary encoding id 724).
pub fn encode_data_change_filter(value : DataChangeFilter) -> Array[Int32] {
  let out = @uabinary.encode_node_id(
    @uabinary.numeric_node_id(0, 724L).unwrap(),
  )
  out.push(0x01)
  push_sub_u32(out, 16L)
  push_sub_u32(out, data_change_trigger_code(value.trigger))
  push_sub_u32(out, deadband_type_code(value.deadband_type))
  push_sub_double(out, value.deadband_value)
  out
}

///|
/// Decode a DataChangeFilter ExtensionObject and validate its fields.
pub fn decode_data_change_filter(
  data : Array[Int32],
  start : Int32,
) -> Result[(DataChangeFilter, Int32), String] {
  let (type_id, after_type) = match @uabinary.decode_node_id(data, start) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if type_id != @uabinary.numeric_node_id(0, 724L).unwrap() {
    return Err("services: expected DataChangeFilter encoding id 724")
  }
  if after_type >= data.length() {
    return Err("services: truncated DataChangeFilter encoding byte")
  }
  let encoding = data[after_type]
  let position = after_type + 1
  if (encoding & 0x01) == 0 {
    return Err("services: DataChangeFilter body is not binary encoded")
  }
  let (length, after_length) = match read_sub_u32(data, position) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if length != 16L {
    return Err("services: DataChangeFilter body length must be 16")
  }
  if after_length + 16 > data.length() {
    return Err("services: truncated DataChangeFilter body")
  }
  let (trigger_code, p1) = match read_sub_u32(data, after_length) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (deadband_code, p2) = match read_sub_u32(data, p1) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (deadband_value, end) = match read_sub_double(data, p2) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let trigger = match data_change_trigger_from_code(trigger_code) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let deadband_type = match deadband_type_from_code(deadband_code) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let filter = match
    DataChangeFilter::new(trigger, deadband_type, deadband_value) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  Ok((filter, end))
}

///|
/// One field selection inside an EventFilter: which event type to evaluate,
/// the browse path to the field, and the attribute to read from it.
#derive(Eq, Debug)
pub(all) struct SimpleAttributeOperand {
  type_definition_id : @uabinary.NodeId
  browse_path : Array[QualifiedName]
  attribute_id : Int64
  index_range : String
}

///|
/// EventFilter: the select clauses an event monitored item asks the server to
/// evaluate. Fields come back in this order inside the EventNotificationList.
#derive(Eq, Debug)
pub(all) struct EventFilter {
  select_clauses : Array[SimpleAttributeOperand]
}

///|
/// Encode the MonitoringParameters filter: a null ExtensionObject for a plain
/// data change item, an EventFilter (binary encoding id 727) for an event item,
/// or a DataChangeFilter (binary encoding id 724) for a value item.
fn push_monitoring_filter(
  out : Array[Int32],
  event_filter : EventFilter?,
  data_change_filter : DataChangeFilter?,
) -> Unit {
  match (event_filter, data_change_filter) {
    (Some(value), _) => {
      let body : Array[Int32] = []
      push_sub_u32(body, value.select_clauses.length().to_int64())
      for clause in value.select_clauses {
        // SelectClauses is an array of SimpleAttributeOperand *structures*, not
        // ExtensionObjects, so the clause body follows the count directly.
        body.append(@uabinary.encode_node_id(clause.type_definition_id))
        push_sub_u32(body, clause.browse_path.length().to_int64())
        for item in clause.browse_path {
          if item.namespace_index < 0 || item.namespace_index > 0xFFFF {
            abort(
              "services: EventFilter browse path namespace index is outside UInt16",
            )
          }
          body.push(item.namespace_index & 0xFF)
          body.push((item.namespace_index >> 8) & 0xFF)
          push_sub_string(body, item.name)
        }
        push_sub_u32(body, clause.attribute_id)
        push_sub_string(body, clause.index_range)
      }
      // WhereClause is an inline ContentFilter structure; an empty element array
      // accepts every event of the selected type.
      push_sub_u32(body, 0L)
      out.append(
        @uabinary.encode_node_id(@uabinary.numeric_node_id(0, 727L).unwrap()),
      )
      out.push(0x01)
      push_sub_u32(out, body.length().to_int64())
      out.append(body)
    }
    (None, Some(value)) => out.append(encode_data_change_filter(value))
    (None, None) => push_empty_extension(out)
  }
}
