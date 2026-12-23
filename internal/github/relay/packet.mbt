///|
/// RFC 4251 strings are length-prefixed binary fields, including mpints.
pub fn field(data : Bytes) -> Bytes {
  word(data.length()) + data
}

///|
pub fn word(n : Int32) -> Bytes {
  let buf = @buffer.Buffer()
  buf.write_int_be(n)
  buf.to_bytes()
}

///|
priv struct Reader {
  mut bytes : BytesView
}

///|
fn reader(bytes : Bytes) -> Reader {
  { bytes: bytes[:], }
}

///|
fn Reader::take(self : Reader, n : Int32) -> Bytes raise {
  guard n >= 0 && n <= self.bytes.length() else {
    raise Failure("invalid SSH field length")
  }
  let part = self.bytes[:n].to_owned()
  self.bytes = self.bytes[n:]
  part
}

///|
fn Reader::int(self : Reader) -> Int32 raise {
  let b = self.take(4)
  (b[0].to_int() << 24) |
  (b[1].to_int() << 16) |
  (b[2].to_int() << 8) |
  b[3].to_int()
}

///|
fn Reader::field(self : Reader) -> Bytes raise {
  self.take(self.int())
}

///|
fn random(size : Int32) -> Bytes raise {
  @env.rand(size).unwrap_or_error(Failure("no system entropy"))
}

///|
/// OpenSSH encrypt-then-MAC keeps the length outside the encrypted blocks.
priv struct Protection {
  cipher : @mode.Ctr
  mac : Bytes
}

///|
fn Protection::tag(self : Protection, seq : Int32, packet : Bytes) -> Bytes {
  @hmac.mac(self.mac, word(seq) + packet, () => @sha2.Hasher::new())
}

///|
priv struct Transport {
  read : async () -> Bytes
  write : async (Bytes) -> Unit
  mut pending : BytesView
  mut outgoing : Protection?
  mut incoming : Protection?
  mut sent : Int32
  mut received : Int32
}

///|
fn Transport::new(
  read : async () -> Bytes,
  write : async (Bytes) -> Unit,
) -> Transport {
  {
    read,
    write,
    pending: b"",
    outgoing: None,
    incoming: None,
    sent: 0,
    received: 0,
  }
}

///|
async fn Transport::exact(self : Transport, n : Int32) -> Bytes {
  let buf = @buffer.Buffer()
  while buf.length() < n {
    if self.pending.is_empty() {
      let chunk = (self.read)()
      guard !chunk.is_empty() else { raise Failure("relay closed") }
      self.pending = chunk[:]
    }
    let count = (n - buf.length()).min(self.pending.length())
    buf.write_bytesview(self.pending[:count])
    self.pending = self.pending[count:]
  }
  buf.to_bytes()
}

///|
async fn Transport::send(self : Transport, payload : Bytes) -> Unit {
  let (block, prefix) = if self.outgoing is Some(_) { (16, 1) } else { (8, 5) }
  let padding = block + 3 - (payload.length() + prefix + 3) % block
  let plain = Bytes::from_array([padding.to_byte()]) + payload + random(padding)
  let length = word(plain.length())
  let packet = match self.outgoing {
    None => length + plain
    Some(keys) => {
      let encrypted = length + keys.cipher.apply(plain)
      encrypted + keys.tag(self.sent, encrypted)
    }
  }
  self.sent += 1
  (self.write)(packet)
}

///|
async fn Transport::receive(self : Transport) -> Bytes {
  for ;; {
    let header = self.exact(4)
    let size = reader(header).int()
    guard size >= 6 && size <= 256 * 1024 else {
      raise Failure("invalid SSH packet length")
    }
    let body = self.exact(size)
    let plain = match self.incoming {
      None => body
      Some(keys) => {
        let tag = self.exact(32)
        let expected = keys.tag(self.received, header + body)
        let mut diff = 0
        for i in 0..<32 {
          diff = diff | (tag[i].to_int() ^ expected[i].to_int())
        }
        guard diff == 0 && size % 16 == 0 else {
          raise Failure("SSH packet authentication failed")
        }
        keys.cipher.apply(body)
      }
    }
    self.received += 1
    let pad = plain[0].to_int()
    guard pad >= 4 && pad + 1 < size else {
      raise Failure("invalid SSH padding")
    }
    match plain[1].to_int() {
      1 => raise Failure("SSH relay disconnected")
      2 | 4 => continue
      _ => break plain[1:size - pad].to_owned()
    }
  }
}
