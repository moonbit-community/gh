///|
/// OpenSSH PROTOCOL.key, one Ed25519 identity. The caller creates the
/// private file exclusively with mode 0600. Only the public line goes to RPC.
pub fn automatic_key() -> (Bytes, Bytes) raise {
  let seed = @env.rand(32).unwrap_or_error(Failure("missing system entropy"))
  let pubkey = @ed25519.PrivateKey::new(seed).public().bytes()
  let public_blob = @relay.field(b"ssh-ed25519") + @relay.field(pubkey)
  let check = @env.rand(4).unwrap_or_error(Failure("missing system entropy"))
  let secret = check +
    check +
    public_blob +
    @relay.field(seed + pubkey) +
    @relay.field(b"codespaces.auto")
  let pad = Bytes::makei((8 - secret.length() % 8) % 8, i => (i + 1).to_byte())
  let blob = b"openssh-key-v1\x00" +
    @relay.field(b"none") +
    @relay.field(b"none") +
    @relay.word(0) +
    @relay.word(1) +
    @relay.field(public_blob) +
    @relay.field(secret + pad)
  let body = @base64.encode(blob)
  let pem = StringBuilder()
  pem.write_string("-----BEGIN OPENSSH PRIVATE KEY-----\n")
  for off = 0; off < body.length(); off = off + 70 {
    pem.write_string(body[off:(off + 70).min(body.length())].to_owned())
    pem.write_string("\n")
  }
  pem.write_string("-----END OPENSSH PRIVATE KEY-----\n")
  (
    @utf8.encode(pem.to_string()),
    @utf8.encode(
      "ssh-ed25519 " + @base64.encode(public_blob) + " codespaces.auto\n",
    ),
  )
}
