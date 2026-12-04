///|
/// One logical UA Secure Conversation message after chunk reassembly.
#derive(Eq, Debug)
pub(all) struct AssembledMessage {
  message_type : String
  body : Array[Int32]
}

///|
/// Outcome of feeding one UA-TCP chunk.
#derive(Eq, Debug)
pub enum AssemblyResult {
  Pending
  Complete(AssembledMessage)
  Aborted
}

///|
/// Reassembles `C`/`F` chunks and handles `A` abort chunks.
pub struct ChunkAssembler {
  message_type : Array[String?]
  body : Array[Int32]
  chunk_count : Array[Int32]
  max_chunks : Int32
  max_message_size : Int32
}

///|
/// Create an assembler with negotiated resource limits.
pub fn ChunkAssembler::new(
  max_chunks : Int32,
  max_message_size : Int32,
) -> Result[ChunkAssembler, String] {
  if max_chunks < 1 {
    return Err("uatcp: maximum chunk count must be positive")
  }
  if max_message_size < 1 {
    return Err("uatcp: maximum assembled message size must be positive")
  }
  Ok({
    message_type: [None],
    body: [],
    chunk_count: [0],
    max_chunks,
    max_message_size,
  })
}

///|
/// Discard all chunks, for example after reconnecting the transport.
pub fn ChunkAssembler::reset(self : ChunkAssembler) -> Unit {
  self.message_type[0] = None
  self.body.clear()
  self.chunk_count[0] = 0
}

///|
/// Number of payload bytes retained for the current logical message.
pub fn ChunkAssembler::buffered_bytes(self : ChunkAssembler) -> Int32 {
  self.body.length()
}

///|
/// Feed one complete UA-TCP frame.
pub fn ChunkAssembler::push(
  self : ChunkAssembler,
  frame : Array[Int32],
) -> Result[AssemblyResult, String] {
  let header = match decode_header(frame) {
    Err(e) => return Err(e)
    Ok(value) => value
  }
  if header.message_size != frame.length().to_int64() {
    return Err("uatcp: chunk length does not match its header")
  }
  if header.message_type != "OPN" &&
    header.message_type != "MSG" &&
    header.message_type != "CLO" {
    return Err("uatcp: only secure-conversation messages may be chunked")
  }
  if header.chunk_type == 0x41 {
    self.reset()
    return Ok(AssemblyResult::Aborted)
  }
  match self.message_type[0] {
    None => self.message_type[0] = Some(header.message_type)
    Some(active) =>
      if active != header.message_type {
        self.reset()
        return Err("uatcp: message type changed before final chunk")
      }
  }
  let next_count = self.chunk_count[0] + 1
  if next_count > self.max_chunks {
    self.reset()
    return Err("uatcp: maximum chunk count exceeded")
  }
  let payload_size = frame.length() - 8
  if self.body.length() + payload_size > self.max_message_size {
    self.reset()
    return Err("uatcp: assembled message size limit exceeded")
  }
  for i in 8..<frame.length() {
    self.body.push(frame[i])
  }
  self.chunk_count[0] = next_count
  if header.chunk_type == 0x43 {
    return Ok(AssemblyResult::Pending)
  }
  let completed : Array[Int32] = []
  completed.append(self.body)
  let message_type = match self.message_type[0] {
    Some(value) => value
    None => abort("uatcp: internal assembler state is empty")
  }
  self.reset()
  Ok(AssemblyResult::Complete({ message_type, body: completed, }))
}

///|
fn test_chunk(
  message_type : String,
  chunk_type : Int32,
  body : Array[Int32],
) -> Array[Int32] {
  let header = MessageHeader::new(
    message_type,
    chunk_type,
    body.length().to_int64() + 8L,
  ).unwrap()
  let frame = ByteWriter::new()
  frame.append(encode_header(header))
  frame.append(body)
  frame.finish()
}

///|
test "chunk assembler joins continuation and final payloads" {
  let assembler = ChunkAssembler::new(4, 32).unwrap()
  assert_eq(
    assembler.push(test_chunk("MSG", 0x43, [1, 2])),
    Ok(AssemblyResult::Pending),
  )
  assert_eq(assembler.buffered_bytes(), 2)
  assert_eq(
    assembler.push(test_chunk("MSG", 0x46, [3, 4])),
    Ok(AssemblyResult::Complete({ message_type: "MSG", body: [1, 2, 3, 4], })),
  )
  assert_eq(assembler.buffered_bytes(), 0)
}

///|
test "chunk assembler abort clears partial state" {
  let assembler = ChunkAssembler::new(4, 32).unwrap()
  ignore(assembler.push(test_chunk("OPN", 0x43, [1])).unwrap())
  assert_eq(
    assembler.push(test_chunk("OPN", 0x41, [])),
    Ok(AssemblyResult::Aborted),
  )
  assert_eq(assembler.buffered_bytes(), 0)
}

///|
test "chunk assembler enforces type, count, and size consistency" {
  let assembler = ChunkAssembler::new(1, 2).unwrap()
  ignore(assembler.push(test_chunk("MSG", 0x43, [1, 2])).unwrap())
  assert_eq(
    assembler.push(test_chunk("MSG", 0x46, [])),
    Err("uatcp: maximum chunk count exceeded"),
  )
  ignore(assembler.push(test_chunk("MSG", 0x43, [1])).unwrap())
  assert_eq(
    assembler.push(test_chunk("CLO", 0x46, [2])),
    Err("uatcp: message type changed before final chunk"),
  )
}
