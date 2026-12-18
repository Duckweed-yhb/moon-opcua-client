///|
/// Build one UA-TCP frame of the given message and chunk type around `body`.
/// The public header encoder is enough: a frame is the 8-byte common header
/// followed by the chunk payload.
fn test_chunk(
  message_type : String,
  chunk_type : Int32,
  body : Array[Int32],
) -> Array[Int32] {
  let header = @uatcp.MessageHeader::new(
    message_type,
    chunk_type,
    body.length().to_int64() + 8L,
  ).unwrap()
  let frame = @uatcp.encode_header(header)
  frame.append(body)
  frame
}

///|
fn test_le32(value : Int32) -> Array[Int32] {
  [
    value & 0xFF,
    (value >> 8) & 0xFF,
    (value >> 16) & 0xFF,
    (value >> 24) & 0xFF,
  ]
}

///|
fn test_ascii(text : String) -> Array[Int32] {
  let out : Array[Int32] = []
  for index in 0..<text.length() {
    match text.get_char(index) {
      Some(c) => out.push(c.to_int())
      None => ()
    }
  }
  out
}

///|
/// Render the assembly result for exact assertions on the enum value.
fn result_name(result : @uatcp.AssemblyResult) -> String {
  match result {
    @uatcp.AssemblyResult::Pending => "Pending"
    @uatcp.AssemblyResult::Aborted => "Aborted"
    @uatcp.AssemblyResult::Complete(message) =>
      "Complete:" +
      message.message_type +
      ":" +
      message.body.map(item => item.to_string()).join(",")
  }
}

///|
/// `A` abort chunk mid-reassembly, matching docs/evidence/2026-12-15-abort-chunk/:
/// the stub sends a `C` chunk (24 body bytes), then an `A` chunk (`0x41`) whose
/// body carries BadCommunicationError `0x80050000` and a reason string. The
/// partial buffer must be released, and the next message on the same channel
/// must assemble from its own bytes only.
test "abort chunk after a continuation releases the partial buffer and the next message still assembles" {
  let assembler = @uatcp.ChunkAssembler::new(4, 256).unwrap()
  let partial : Array[Int32] = []
  for index in 0..<24 {
    partial.push(index)
  }
  assert_eq(
    result_name(assembler.push(test_chunk("MSG", 0x43, partial)).unwrap()),
    "Pending",
  )
  assert_eq(assembler.buffered_bytes(), 24)

  // Abort payload: StatusCode 0x80050000 then a length-prefixed reason string.
  let reason = test_ascii("stub abort: partial message discarded")
  let abort_body : Array[Int32] = [0x00, 0x00, 0x05, 0x80]
  abort_body.append(test_le32(reason.length()))
  abort_body.append(reason)
  assert_eq(
    result_name(assembler.push(test_chunk("MSG", 0x41, abort_body)).unwrap()),
    "Aborted",
  )
  assert_eq(assembler.buffered_bytes(), 0)

  // The next request on the same channel: C then F, and the completed body
  // carries none of the aborted bytes.
  assert_eq(
    result_name(assembler.push(test_chunk("MSG", 0x43, [7, 8])).unwrap()),
    "Pending",
  )
  assert_eq(
    result_name(assembler.push(test_chunk("MSG", 0x46, [9])).unwrap()),
    "Complete:MSG:7,8,9",
  )
  assert_eq(assembler.buffered_bytes(), 0)
}

///|
/// A lone `A` chunk on an idle assembler is a clean no-op: it reports Aborted
/// with nothing buffered, and the channel keeps working afterwards.
test "abort chunk on an idle assembler leaves no state behind" {
  let assembler = @uatcp.ChunkAssembler::new(4, 256).unwrap()
  assert_eq(
    result_name(assembler.push(test_chunk("MSG", 0x41, [])).unwrap()),
    "Aborted",
  )
  assert_eq(assembler.buffered_bytes(), 0)
  assert_eq(
    result_name(assembler.push(test_chunk("MSG", 0x46, [1, 2, 3])).unwrap()),
    "Complete:MSG:1,2,3",
  )
}

///|
/// A transport reset after a pending continuation chunk is how a mid-message
/// connection drop is surfaced. The partial message must never reach the
/// upper layer, and the next message must assemble from its own bytes only.
test "reset after a pending continuation discards the partial message" {
  let assembler = @uatcp.ChunkAssembler::new(4, 256).unwrap()
  assert_eq(
    result_name(assembler.push(test_chunk("MSG", 0x43, [1, 2, 3])).unwrap()),
    "Pending",
  )
  assert_eq(assembler.buffered_bytes(), 3)
  assembler.reset()
  assert_eq(assembler.buffered_bytes(), 0)
  assert_eq(
    result_name(assembler.push(test_chunk("MSG", 0x46, [9, 8])).unwrap()),
    "Complete:MSG:9,8",
  )
  assert_eq(assembler.buffered_bytes(), 0)
}
