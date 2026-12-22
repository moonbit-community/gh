///|
/// GitHub accepts libsodium crypto_box_seal. Never reuse an ephemeral key.
pub fn secret(public_key : String, message : Bytes) -> String raise {
  let peer = @base64.decode(public_key) catch {
    _ => raise Failure("invalid GitHub public key")
  }
  guard @env.rand(32) is Some(seed) else {
    raise Failure("secure randomness is unavailable")
  }
  box(peer, message, seed) catch {
    _ => raise Failure("could not encrypt the secret")
  }
}

///|
fn box(peer : Bytes, message : Bytes, seed : Bytes) -> String raise {
  let ephemeral = @x25519.public(seed)
  let shared = @x25519.shared(seed, peer)
  let nonce = @blake2.hash(ephemeral + peer, kind=Blake2b, len=24)
  let key = hsalsa20(shared, Bytes::make(16, b'\x00'))
  let subkey = hsalsa20(key, nonce[:16])
  let stream = @salsa20.stream(subkey, nonce[16:], 32 + message.length())
  let cipher = Bytes::makei(message.length(), i => message[i] ^ stream[32 + i])
  let tag = @poly1305.mac(stream[:32], cipher)
  @base64.encode(ephemeral + tag + cipher)
}

///|
/// HSalsa20 uses the Salsa20 core without the final addition on the eight
/// output words. mooncrypt exposes complete blocks. See the XSalsa20 spec,
/// https://cr.yp.to.org/snuffle/xsalsa-20081128.pdf, section 2.
fn hsalsa20(key : Bytes, input : BytesView) -> Bytes raise {
  let counter = match input {
    [u64le(_), u64le(n)] => n
    _ => raise Failure("invalid nonce")
  }
  let block = @salsa20.Cipher::new(key).block(counter, input[:8])
  let initial = b"expand 32-byte k" + input.to_owned()
  let output = @buffer.Buffer()
  for i, word in [0, 5, 10, 15, 6, 7, 8, 9] {
    guard block[word * 4:] is [u32le(v), ..] &&
      initial[i * 4:] is [u32le(w), ..] else {
      raise Failure("invalid block")
    }
    output.write_uint_le(v - w)
  }
  output.to_bytes()
}
