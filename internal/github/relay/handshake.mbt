///|
/// Dev Tunnels v1 is an SSH transport inside the authenticated WebSocket.
/// Use the algorithms supported by both Microsoft relay hosts and OpenSSH.
let algorithms : Array[Bytes] = [
  b"ecdh-sha2-nistp256", b"ecdsa-sha2-nistp384,ecdsa-sha2-nistp256", b"aes256-ctr",
  b"aes256-ctr", b"hmac-sha2-256-etm@openssh.com", b"hmac-sha2-256-etm@openssh.com",
  b"none", b"none",
]

///|
fn proposal() -> Bytes raise {
  let init = @buffer.Buffer()
  init.write_byte(b'\x14')
  init.write_bytesview(random(16))
  for list in algorithms {
    init.write_bytesview(field(list))
  }
  init.write_bytesview(Bytes::make(13, b'\x00'))
  init.to_bytes()
}

///|
fn mpint(bytes : Bytes) -> Bytes {
  let mut i = 0
  while i < bytes.length() && bytes[i] == 0 {
    i += 1
  }
  let data = bytes[i:].to_owned()
  if !data.is_empty() && data[0] >= 128 {
    field(b"\x00" + data)
  } else {
    field(data)
  }
}

///|
fn signature_part(r : Reader, width : Int32) -> Bytes raise {
  let n = r.field()
  guard !n.is_empty() && n[0] < 128 else {
    raise Failure("invalid SSH signature")
  }
  let value = if n[0] == 0 { n[1:] } else { n[:] }
  guard value.length() <= width else { raise Failure("invalid SSH signature") }
  Bytes::make(width - value.length(), b'\x00') + value.to_owned()
}

///|
fn verify_host(
  host : Bytes,
  signed : Bytes,
  digest : Bytes,
  algorithm : String,
  pins : Array[String],
) -> Unit raise {
  guard pins.is_empty() || pins.contains(@base64.encode(host)) else {
    raise Failure("Dev Tunnels host key mismatch")
  }
  let key = reader(host)
  let sig = reader(signed)
  let curve : @ecdsa.Curve = if algorithm == "ecdsa-sha2-nistp384" {
    P384
  } else {
    P256
  }
  guard key.field() == @utf8.encode(algorithm) &&
    sig.field() == @utf8.encode(algorithm) &&
    key.field() == (if curve is P384 { b"nistp384" } else { b"nistp256" }) else {
    raise Failure("unexpected relay host algorithm")
  }
  let public_key = @ecdsa.PublicKey::new(key.field(), curve~)
  let parts = reader(sig.field())
  let raw = signature_part(parts, curve.size()) +
    signature_part(parts, curve.size())
  guard parts.bytes.is_empty() &&
    sig.bytes.is_empty() &&
    key.bytes.is_empty() &&
    public_key.verify(digest, raw) else {
    raise Failure("invalid SSH host signature")
  }
}

///|
fn protection(
  secret : Bytes,
  hash : Bytes,
  session : Bytes,
  direction : Int32,
) -> Protection raise {
  fn expand_key(label : Int32) -> Bytes {
    @sha2.hash(
      secret +
      hash +
      Bytes::from_array([(label + direction).to_byte()]) +
      session,
    )
  }
  let cipher = @mode.Ctr::new(
    @aes.Cipher::new(expand_key(67)),
    expand_key(65)[:16],
  )
  { cipher, mac: expand_key(69), }
}

///|
priv struct Handshake {
  versions : Bytes
  pins : Array[String]
  mut session : Bytes?
}

///|
/// RFC 5656 section 4. Preserve the first exchange hash across server rekeys.
async fn Transport::exchange(
  self : Transport,
  state : Handshake,
  peer? : Bytes,
) -> Unit {
  let init = proposal()
  self.send(init)
  let remote = match peer {
    Some(data) => data
    None => self.receive()
  }
  let r = reader(remote)
  guard r.take(1) == b"\x14" else { raise Failure("expected SSH key exchange") }
  ignore(r.take(16))
  let mut host_alg = ""
  let mut guessed = true
  for i, list in algorithms {
    let offered = @utf8.decode(r.field()).split(",").collect()
    guard @utf8.decode(list)
      .split(",")
      .filter(alg => offered.contains(alg))
      .next()
      is Some(selected) else {
      raise Failure("no matching SSH algorithm for relay")
    }
    if i == 1 {
      host_alg = selected.to_owned()
    }
    if i < 2 && selected != offered[0] {
      guessed = false
    }
  }
  ignore(r.field())
  ignore(r.field())
  if r.take(1) != b"\x00" && !guessed {
    ignore(self.receive())
  }
  let private_key = @ecdh.generate(@moonseed.Replay::new(random(64)))
  let point = @ecdh.public(private_key)
  self.send(b"\x1e" + field(point))
  let reply = reader(self.receive())
  guard reply.take(1) == b"\x1f" else {
    raise Failure("invalid SSH key exchange")
  }
  let host = reply.field()
  let server = reply.field()
  let signed = reply.field()
  let secret = mpint(@ecdh.shared(private_key, server))
  let hash = @sha2.hash(
    state.versions +
    field(init) +
    field(remote) +
    field(host) +
    field(point) +
    field(server) +
    secret,
  )
  verify_host(host, signed, hash, host_alg, state.pins)
  let session = state.session.unwrap_or(hash)
  state.session = Some(session)
  self.send(b"\x15")
  self.outgoing = Some(protection(secret, hash, session, 0))
  guard self.receive() == b"\x15" else { raise Failure("missing SSH NEWKEYS") }
  self.incoming = Some(protection(secret, hash, session, 1))
}

///|
async fn Transport::login(self : Transport, pins : Array[String]) -> Handshake {
  let client = b"SSH-2.0-MoonBit_gh"
  (self.write)(client + b"\r\n")
  let ident = @buffer.Buffer()
  for ;; {
    guard ident.length() < 255 else { raise Failure("invalid relay version") }
    let b = self.exact(1)[0]
    if b == b'\n' {
      break
    }
    if b != b'\r' {
      ident.write_byte(b)
    }
  }
  let server = ident.to_bytes()
  guard server is [b'S', b'S', b'H', b'-', b'2', b'.', b'0', b'-', ..] else {
    raise Failure("invalid SSH relay identification")
  }
  let state = { versions: field(client) + field(server), pins, session: None, }
  self.exchange(state)
  self.send(b"\x05" + field(b"ssh-userauth"))
  guard self.receive() == b"\x06" + field(b"ssh-userauth") else {
    raise Failure("relay rejected SSH authentication service")
  }
  // The relay authenticates the connect token during the WebSocket upgrade.
  self.send(
    b"\x32" + field(b"tunnel") + field(b"ssh-connection") + field(b"none"),
  )
  for ;; {
    match self.receive() {
      [b'\x34'] => break
      [b'\x35', ..] => continue
      _ => raise Failure("Dev Tunnels rejected the connection")
    }
  }
  state
}
