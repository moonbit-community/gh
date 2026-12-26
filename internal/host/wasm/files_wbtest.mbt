///|
async test "an interrupted replacement keeps the destination and removes partial files" {
  let dir = @fs.tmpdir(prefix="gh-download")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/asset"
  @fs.write_binary(path, b"original")
  for clobber in [false, true] {
    let ok = try {
      write_stream(path, clobber, write => {
        write(b"partial")
        if clobber {
          raise Failure("interrupted")
        }
      })
      true
    } catch {
      _ => false
    }
    assert_false(ok)
    assert_eq(@fs.read_binary(path), b"original")
    assert_true(@fs.readdir(dir, include_hidden=true) == ["asset"])
  }
  write_stream(path, true, write => {
    write(b"new")
    write(b" content")
  })
  assert_eq(@fs.read_binary(path), b"new content")
}
