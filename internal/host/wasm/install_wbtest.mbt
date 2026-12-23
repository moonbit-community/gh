///|
async test "failed signing keeps staged updates out of the active directory" {
  if !(@async.platform is MacOS) {
    return
  }
  let dir = @fs.tmpdir(prefix="gh-stage-test")
  defer @fs.remove(dir, recursive=true)
  let dest = dir + "/gh-demo"
  install(
    dest,
    { "gh-demo": b"old", "manifest.yml": b"metadata" },
    false,
    Extension("gh-demo", sign=false),
  )
  // arm64 Mach-O header with a truncated LC_SEGMENT_64 command.
  let binary = b"\xcf\xfa\xed\xfe\x0c\x00\x00\x01\x00\x00\x00\x00\x02\x00\x00\x00\x01\x00\x00\x00\x48\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x19\x00\x00\x00\x48\x00\x00\x00"
  let failure = try {
    install(
      dest,
      { "gh-demo": binary, "manifest.yml": b"replaced" },
      true,
      Extension("gh-demo", sign=true),
    )
    ""
  } catch {
    Failure(message) => message
    e => raise e
  }
  assert_eq(failure, "failed to codesign downloaded binary")
  assert_eq(@fs.readdir(dir), ["gh-demo"])
  assert_eq(@fs.read_binary(dest + "/manifest.yml"), b"metadata")
  assert_eq(@fs.read_binary(dest + "/gh-demo"), b"old")
}
