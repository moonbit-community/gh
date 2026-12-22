///|
test "libsodium sealed box interoperability with the repository fixture" {
  let peer = @x25519.public(Bytes::makei(32, i => i.to_byte()))
  let seed = Bytes::makei(32, i => (i + 32).to_byte())
  assert_eq(
    box(peer, b"fixture-secret", seed),
    "NYBy1jZYgNGu6jKa35EhODhR7SGijjt16WXQ0s0WYlS5QyXE4g7pi1DaZ1PVAHDO4zao6qWoSUOmL6oCp3U=",
  )
  let first = secret(@base64.encode(peer), b"same")
  let second = secret(@base64.encode(peer), b"same")
  assert_false(first == second)
  assert_eq(@base64.decode(first).length(), 52)
}
