///|
/// Negative-path probe driven by the programmable UA-TCP stub.
///
/// argv: <mode> <host> <port>
///   inbound-sequence      : a response with a skipped SequenceNumber and one
///                           with a replayed SequenceNumber must both be
///                           rejected without advancing the baseline, and the
///                           next in-order frame must still be accepted.
///   notification-sequence : Publish responses carrying an accepted, duplicate,
///                           stale, skipped-ahead and next notification
///                           sequence number must land on the tracker outcomes
///                           the rules define.
///   abort-chunk           : a `C` continuation chunk followed by an `A` abort
///                           chunk must release the partial buffer, and the
///                           channel must stay usable for the next request.
///   ack-invalid           : a Publish response whose per-acknowledgement result
///                           is Bad_SequenceNumberInvalid (0x80880000) must drop
///                           the pending entry and keep the high-water mark.
fn run(mode : String, host : String, port : Int32) -> Result[Unit, String] {
  let endpoint = "opc.tcp://" + host + ":" + port.to_string()
  let connection = match @transport.connect_with_timeout(host, port, 5_000) {
    Err(e) => return Err("stub guard: TCP connect failed: " + e)
    Ok(value) => value
  }
  let channel = @clientcore.ClientHandshake::new(endpoint)
  let result = match establish(connection, channel, endpoint) {
    Err(e) => Err(e)
    Ok(_) => {
      println(
        "Handshake complete: " +
        endpoint +
        " channel=" +
        channel.channel_token().unwrap().channel_id.to_string() +
        " token=" +
        channel.channel_token().unwrap().token_id.to_string(),
      )
      match mode {
        "inbound-sequence" => run_inbound_sequence(connection, channel)
        "notification-sequence" =>
          run_notification_sequence(connection, channel)
        "abort-chunk" => run_abort_chunk(connection, channel)
        "ack-invalid" => run_ack_invalid(connection, channel)
        _ => Err("stub guard: unknown mode " + mode)
      }
    }
  }
  connection.close()
  result
}

///|
/// HEL -> ACK, then OPN(SecurityPolicy None) -> OPN response, leaving the
/// handshake in ChannelOpen with a channel token.
fn establish(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  endpoint : String,
) -> Result[Unit, String] {
  let hello = match channel.start() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(hello) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let ack = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match channel.accept_transport_response(ack) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    1L,
    10_000L,
  ).unwrap()
  let request = match
    @services.OpenSecureChannelRequest::issue_none(header, 600_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let open = match channel.open_channel(request) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match connection.write_frame(open) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let response = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match channel.accept_open_response(response) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let _ = endpoint
  Ok(())
}

///|
/// Build and send one Read request, returning nothing; the caller reads the
/// response frames itself so a stub can answer with something malformed.
fn send_read(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  handle : Int64,
) -> Result[Unit, String] {
  let header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    handle,
    10_000L,
  ).unwrap()
  let node = @uabinary.string_node_id(2, "Demo.Temperature").unwrap()
  let request = match
    @services.ReadRequest::new(
      header,
      0.0,
      @services.TimestampsToReturn::Neither,
      [@services.read_value(node)],
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let frame = match
    channel.send_service(@services.encode_read_request(request)) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  connection.write_frame(frame)
}

///|
/// Build and send one Publish request carrying the given acknowledgements.
fn send_publish(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
  handle : Int64,
  acknowledgements : Array[@services.SubscriptionAcknowledgement],
) -> Result[Unit, String] {
  let header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    handle,
    10_000L,
  ).unwrap()
  let request : @services.PublishRequest = {
    request_header: header,
    acknowledgements,
  }
  let frame = match
    channel.send_service(@services.encode_publish_request(request)) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  connection.write_frame(frame)
}

///|
/// Accept one frame and decode the ReadResponse body inside it, proving the
/// frame was a well-formed service response and not just any bytes.
fn accept_read(
  channel : @clientcore.ClientHandshake,
  frame : Array[Int32],
) -> Result[Unit, String] {
  let body = match channel.accept_service_response(frame) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_read_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() || response.results.length() != 1 {
    return Err("stub guard: ReadResponse shape mismatch")
  }
  Ok(())
}

///|
/// Item 1: skipped and replayed inbound SequenceNumbers on real frames.
fn run_inbound_sequence(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
) -> Result[Unit, String] {
  match send_read(connection, channel, 2L) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let baseline = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match accept_read(channel, baseline) {
    Err(e) => return Err("stub guard: baseline response rejected: " + e)
    Ok(_) => ()
  }
  println("Sequence guard: baseline established at sequence 2 accepted PASS")

  match send_read(connection, channel, 3L) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let skipped = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let skipped_error = match channel.accept_service_response(skipped) {
    Ok(_) => return Err("stub guard: a skipped SequenceNumber was accepted")
    Err(e) => e
  }
  if !(skipped_error =~ re"expected 3 but received 4") {
    return Err("stub guard: unexpected skip error: " + skipped_error)
  }
  println(
    "Sequence guard: skipped sequence rejected (expected 3, received 4) PASS",
  )

  let replayed = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let replayed_error = match channel.accept_service_response(replayed) {
    Ok(_) => return Err("stub guard: a replayed SequenceNumber was accepted")
    Err(e) => e
  }
  if !(replayed_error =~ re"expected 3 but received 2") {
    return Err("stub guard: unexpected replay error: " + replayed_error)
  }
  println(
    "Sequence guard: replayed sequence rejected (expected 3, received 2) PASS",
  )
  let rejected = channel.rejected_inbound_count()
  if rejected != 2L {
    return Err(
      "stub guard: expected 2 rejected inbound sequences, got " +
      rejected.to_string(),
    )
  }
  println("Sequence guard: rejected inbound count=2 PASS")

  let in_order = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match accept_read(channel, in_order) {
    Err(e) => return Err("stub guard: in-order frame after rejections: " + e)
    Ok(_) => ()
  }
  println("Sequence guard: baseline not advanced, sequence 3 accepted PASS")

  match send_read(connection, channel, 4L) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let next = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match accept_read(channel, next) {
    Err(e) => return Err("stub guard: channel unusable after rejections: " + e)
    Ok(_) => ()
  }
  println("Sequence guard: channel usable after rejections PASS")
  let final_rejected = channel.rejected_inbound_count()
  if final_rejected != 2L {
    return Err(
      "stub guard: accepted frames changed the rejected count to " +
      final_rejected.to_string(),
    )
  }
  Ok(())
}

///|
/// Item 2: stale, duplicate and skipped notification sequence numbers on real
/// PublishResponse frames.
fn run_notification_sequence(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
) -> Result[Unit, String] {
  let tracker = match @clientcore.NotificationTracker::new(78L, 3_000L) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let cases : Array[Int64] = [5L, 5L, 4L, 8L, 9L]
  let labels : Array[String] = [
    "accepted", "duplicate", "stale", "skipped", "next",
  ]
  for index in 0..<cases.length() {
    let wanted = cases[index]
    let label = labels[index]
    match send_publish(connection, channel, 2L + index.to_int64(), []) {
      Err(e) => return Err(e)
      Ok(_) => ()
    }
    let frame = match connection.read_frame() {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let body = match channel.accept_service_response(frame) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    let (response, end) = match @services.decode_publish_response(body, 0) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    if end != body.length() {
      return Err("stub guard: trailing PublishResponse bytes")
    }
    let received = response.notification.sequence_number
    if received != wanted {
      return Err(
        "stub guard: expected notification sequence " +
        wanted.to_string() +
        " but decoded " +
        received.to_string(),
      )
    }
    let outcome = match tracker.record(received, @transport.now_ms()) {
      Err(e) => return Err(e)
      Ok(value) => value
    }
    match label {
      "accepted" =>
        match outcome {
          @clientcore.NotifyOutcome::Accepted => ()
          other =>
            return Err(
              "stub guard: sequence " +
              received.to_string() +
              " should be Accepted, got " +
              debug_outcome(other),
            )
        }
      "duplicate" =>
        match outcome {
          @clientcore.NotifyOutcome::Duplicate => ()
          other =>
            return Err(
              "stub guard: duplicate sequence should be Duplicate, got " +
              debug_outcome(other),
            )
        }
      "stale" =>
        match outcome {
          @clientcore.NotifyOutcome::Stale(last) =>
            if last != 5L || tracker.last_sequence() != Some(5L) {
              return Err("stub guard: stale handling changed the last sequence")
            }
          other =>
            return Err(
              "stub guard: stale sequence should be Stale(5), got " +
              debug_outcome(other),
            )
        }
      "skipped" =>
        match outcome {
          @clientcore.NotifyOutcome::SkippedAhead(missed) =>
            if missed != 2L || tracker.last_sequence() != Some(8L) {
              return Err(
                "stub guard: skipped handling expected 2 missed and last=8",
              )
            }
          other =>
            return Err(
              "stub guard: skipped sequence should be SkippedAhead(2), got " +
              debug_outcome(other),
            )
        }
      _ =>
        match outcome {
          @clientcore.NotifyOutcome::Accepted => ()
          other =>
            return Err(
              "stub guard: recovery sequence should be Accepted, got " +
              debug_outcome(other),
            )
        }
    }
    println(
      "Notification tracker: " +
      label +
      " sequence " +
      received.to_string() +
      " -> " +
      debug_outcome(outcome) +
      " PASS",
    )
  }
  Ok(())
}

///|
fn debug_outcome(outcome : @clientcore.NotifyOutcome) -> String {
  match outcome {
    @clientcore.NotifyOutcome::Accepted => "Accepted"
    @clientcore.NotifyOutcome::Duplicate => "Duplicate"
    @clientcore.NotifyOutcome::Stale(last) => "Stale(" + last.to_string() + ")"
    @clientcore.NotifyOutcome::SkippedAhead(missed) =>
      "SkippedAhead(" + missed.to_string() + ")"
  }
}

///|
/// Item 4: `C` continuation chunk followed by an `A` abort chunk on real frames.
fn run_abort_chunk(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
) -> Result[Unit, String] {
  let assembler = match @uatcp.ChunkAssembler::new(4, 65_535) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let token = match channel.channel_token() {
    None => return Err("stub guard: the SecureChannel token is missing")
    Some(value) => value
  }
  // This first request is wrapped by the probe itself instead of going through
  // `ClientHandshake::send_service`: the channel keeps one outstanding request
  // id, and an aborted exchange must not leave that slot occupied, otherwise
  // the point of the test (the channel is still usable afterwards) would be
  // masked by the outstanding guard. The frame itself is a normal
  // SecurityPolicy None MSG chunk with a fresh sequence/request id.
  let abort_outbound = @securechannel.SequenceState::new()
  let abort_header = @services.RequestHeader::anonymous(
    @services.ua_datetime_from_unix_millis(@transport.wall_clock_ms()),
    2L,
    10_000L,
  ).unwrap()
  let abort_node = @uabinary.string_node_id(2, "Demo.Temperature").unwrap()
  let abort_request = match
    @services.ReadRequest::new(
      abort_header,
      0.0,
      @services.TimestampsToReturn::Neither,
      [@services.read_value(abort_node)],
    ) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let abort_frame = @securechannel.encode_symmetric_chunk({
    message_type: "MSG",
    security_header: {
      secure_channel_id: token.channel_id,
      token_id: token.token_id,
    },
    sequence_header: {
      sequence_number: abort_outbound.allocate_sequence(),
      request_id: abort_outbound.allocate_request_id(),
    },
    body: @services.encode_read_request(abort_request),
  })
  match connection.write_frame(abort_frame) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let continuation = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let continuation_header = match @uatcp.decode_header(continuation) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if continuation_header.chunk_type != 0x43 {
    return Err("stub guard: expected a C continuation chunk from the stub")
  }
  let first = match assembler.push(continuation) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match first {
    @uatcp.AssemblyResult::Pending => ()
    _ => return Err("stub guard: C chunk did not leave the assembler Pending")
  }
  let buffered = assembler.buffered_bytes()
  if buffered != 40 {
    return Err(
      "stub guard: expected 40 buffered bytes after the C chunk, got " +
      buffered.to_string(),
    )
  }
  println(
    "Abort chunk: C chunk buffered " +
    buffered.to_string() +
    " bytes, assembler Pending PASS",
  )
  let abort = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let abort_header = match @uatcp.decode_header(abort) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if abort_header.chunk_type != 0x41 {
    return Err("stub guard: expected an A abort chunk from the stub")
  }
  let second = match assembler.push(abort) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match second {
    @uatcp.AssemblyResult::Aborted => ()
    _ => return Err("stub guard: A chunk was not surfaced as Aborted")
  }
  let remaining = assembler.buffered_bytes()
  if remaining != 0 {
    return Err(
      "stub guard: abort chunk left " +
      remaining.to_string() +
      " buffered bytes",
    )
  }
  println(
    "Abort chunk: A chunk (0x41) surfaced as Aborted, buffer released PASS",
  )

  match send_read(connection, channel, 3L) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let after = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match accept_read(channel, after) {
    Err(e) => return Err("stub guard: channel unusable after the abort: " + e)
    Ok(_) => ()
  }
  println("Abort chunk: next request accepted on the same channel PASS")
  Ok(())
}

///|
/// Item 5: Bad_SequenceNumberInvalid per-acknowledgement result drops the entry.
fn run_ack_invalid(
  connection : @transport.TcpConnection,
  channel : @clientcore.ClientHandshake,
) -> Result[Unit, String] {
  let ledger = match @clientcore.AcknowledgementLedger::new(78L, 16) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  match ledger.record_received(5L) {
    Err(e) => return Err(e)
    Ok(@clientcore.AcknowledgementOutcome::Recorded) => ()
    Ok(_) => return Err("stub guard: sequence 5 was not recorded as pending")
  }
  let acks = ledger.take_acknowledgements()
  if acks.length() != 1 {
    return Err("stub guard: expected one pending acknowledgement")
  }
  match send_publish(connection, channel, 2L, acks) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let frame = match connection.read_frame() {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let body = match channel.accept_service_response(frame) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  let (response, end) = match @services.decode_publish_response(body, 0) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if end != body.length() {
    return Err("stub guard: trailing PublishResponse bytes")
  }
  if response.results.length() != 1 || response.results[0] != 0x8088_0000L {
    return Err(
      "stub guard: expected one Bad_SequenceNumberInvalid result, got " +
      response.results.length().to_string() +
      " entries",
    )
  }
  match ledger.apply_results(response.results) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  if ledger.pending_count() != 0 {
    return Err(
      "stub guard: Bad_SequenceNumberInvalid did not drop the entry, pending=" +
      ledger.pending_count().to_string(),
    )
  }
  match ledger.acknowledged_through() {
    Some(_) =>
      return Err("stub guard: the high-water mark moved on a Bad result")
    None => ()
  }
  if !ledger.needs_delivery(5L) {
    return Err(
      "stub guard: sequence 5 no longer needs delivery after a Bad result",
    )
  }
  println(
    "Acknowledgement ledger: Bad_SequenceNumberInvalid (0x80880000) dropped the entry PASS",
  )
  println(
    "Acknowledgement ledger: acknowledged_through unset, sequence 5 still needs delivery PASS",
  )
  Ok(())
}

///|
fn main {
  let args = @env.args()
  if args.length() < 4 {
    println("usage: live_stub_guard <mode> <host> <port>")
    @env.exit(1)
  }
  let port : Int32 = @string.parse_int(args[3]) catch {
    _ => {
      println("stub guard: invalid port")
      @env.exit(1)
    }
  }
  match run(args[1], args[2], port) {
    Err(reason) => {
      println("live stub guard failed: " + reason)
      @env.exit(1)
    }
    Ok(_) => ()
  }
}
