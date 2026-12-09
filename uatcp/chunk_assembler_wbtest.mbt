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
