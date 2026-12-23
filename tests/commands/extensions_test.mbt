///|
fn binary_release(tag : String, digest : Json) -> @testing.Canned {
  ok({
    "tag_name": Json::string(tag),
    "assets": [
      { "name": "tool-windows-amd64.exe", "id": 12 },
      {
        "name": "tool-linux-amd64",
        "id": 34,
        "url": "https://untrusted.invalid/file",
        "digest": digest,
      },
    ],
  })
}

///|
async test "binary extension pin, upgrade, dispatch and removal use one manifest" {
  let files = Map([])
  let env = { "GH_TOKEN": "fixture", "XDG_DATA_HOME": "/data" }
  let dir = "/data/gh/extensions/gh-tool/"
  let latest = binary_release("v2", null)
  let pin = binary_release(
    "v1", "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  let install = invoke(
    argv("extension install acme/gh-tool --pin v1"),
    env~,
    files~,
    replies=[latest, pin, @testing.Canned::bytes(200, body=b"abc")],
  )
  assert_eq(install.code, 0, msg=install.stderr)
  assert_eq(
    install.requests[1].request.url,
    "https://api.github.com/repos/acme/gh-tool/releases/tags/v1",
  )
  assert_eq(
    install.requests[2].request.url,
    "https://api.github.com/repos/acme/gh-tool/releases/assets/34",
  )
  assert_eq(
    install.requests[2].request.headers.get("Accept"),
    Some("application/octet-stream"),
  )
  assert_eq(files[dir + "gh-tool"], b"abc")
  let manifest = files[dir + "manifest.yml"]
  assert_eq(
    invoke(argv("extension list"), env~, files~).text(),
    "gh tool\tacme/gh-tool\tv1\n",
  )
  let pinned = invoke(argv("extension upgrade --all"), env~, files~)
  assert_eq(pinned.text(), "[tool]: pinned extensions can not be upgraded\n")
  assert_true(pinned.requests.is_empty())
  let dry = invoke(
    argv("extension upgrade tool --force --dry-run"),
    env~,
    files~,
    replies=[latest],
  )
  assert_eq(dry.text(), "[tool]: would have upgraded from v1 to v2\n")
  assert_eq(files[dir + "manifest.yml"], manifest)
  let mismatch = invoke(argv("extension upgrade tool --force"), env~, files~, replies=[
    binary_release("v2", "sha256:bad"),
    @testing.Canned::bytes(200, body=b"wrong"),
  ])
  assert_eq(mismatch.code, 1)
  assert_true(mismatch.stderr.contains("digest mismatch"))
  assert_eq(files[dir + "gh-tool"], b"abc")
  assert_eq(files[dir + "manifest.yml"], manifest)
  let updated = invoke(argv("extension upgrade tool --force"), env~, files~, replies=[
    latest,
    @testing.Canned::bytes(200, body=b"new"),
  ])
  assert_eq(
    updated.text(),
    "[tool]: upgraded from v1 to v2\n",
    msg=updated.stderr,
  )
  let programs = []
  assert_eq(invoke(["tool", "--name", "a b"], env~, files~, programs~).code, 0)
  assert_eq(programs, [[dir + "gh-tool", "--name", "a b"]])
  assert_eq(invoke(argv("extension remove tool"), env~, files~).code, 0)
  assert_true(files.is_empty())
}

///|
async test "extension assets cannot redirect credentials or fall back after an API failure" {
  let files = Map([])
  let env = { "GH_TOKEN": "fixture", "XDG_DATA_HOME": "/data" }
  let args = argv("extension install acme/gh-tool")
  for
    result in [
      invoke(args, env~, files~, target="darwin-arm64", replies=[
        binary_release("v1", null),
      ]),
      invoke(args, env~, files~, replies=[@testing.Canned::bytes(403)]),
      invoke(args, env~, files~, replies=[
        binary_release("v1", null),
        @testing.Canned::bytes(
          302,
          headers=@http.Headers::of([
            ("Location", "https://bad.example/download"),
          ]),
        ),
      ]),
      invoke(
        argv("extension install https://other.example/acme/gh-tool"),
        env~,
        files~,
      ),
    ] {
    assert_eq(result.code, 1)
    assert_false(result.stderr.contains("fixture"))
    assert_true(files.is_empty())
  }
  let win = invoke(args, env~, files~, target="windows-amd64.exe", replies=[
    binary_release("v1", null),
    @testing.Canned::bytes(200, body=b"exe"),
  ])
  assert_eq(win.code, 0, msg=win.stderr)
  assert_true(win.requests[1].request.url.has_suffix("/assets/12"))
  assert_eq(files["/data/gh/extensions/gh-tool/gh-tool.exe"], b"exe")
}

///|
async test "Apple Silicon prefers native releases and only falls back with Rosetta" {
  let args = argv("extension install acme/gh-tool")
  let env = { "GH_TOKEN": "fixture", "XDG_DATA_HOME": "/data" }
  let intel : Json = { "name": "tool-darwin-amd64", "id": 1 }
  let arm : Json = { "name": "tool-darwin-arm64", "id": 2 }
  let release = ok({ "tag_name": "v1", "assets": [intel] })
  let files = Map([])
  let missing = invoke(args, env~, files~, target="darwin-arm64", replies=[
    release,
  ])
  assert_eq(missing.code, 1)
  assert_true(missing.stderr.contains("softwareupdate --install-rosetta"))
  assert_eq(missing.requests.length(), 1)
  for id, assets in [[intel], [intel, arm]] {
    let files = { "/Library/Apple/usr/libexec/oah/libRosettaRuntime": b"" }
    let installs = []
    let result = invoke(args, env~, files~, installs~, target="darwin-arm64", replies=[
      ok({ "tag_name": "v1", "assets": Json::array(assets) }),
      @testing.Canned::bytes(200, body=b"binary"),
    ])
    assert_eq(result.code, 0, msg=result.stderr)
    guard installs is [Extension("gh-tool", sign~)] else {
      fail("missing extension")
    }
    assert_eq(sign, id == 1)
    assert_eq(result.text().contains("Falling back"), id == 0)
    assert_true(result.requests[1].request.url.has_suffix("/assets/\{id+1}"))
  }
}

///|
async test "extension browser isolates README content and installs only on confirmation" {
  let files = Map([])
  let env = { "GH_TOKEN": "fixture", "XDG_DATA_HOME": "/data" }
  let search = ok({
    "items": [
      { "name": "gh-other", "full_name": "someone/gh-other" },
      { "name": "gh-tool", "full_name": "acme/gh-tool" },
      { "name": "gh-tool", "full_name": "../gh-tool" },
    ],
  })
  let args = argv("extension browse")
  let result = invoke(
    args,
    env~,
    files~,
    terminal=true,
    input=b"acme/gh-tool\n2\n4\nn\nQuit\n",
    replies=[search, @testing.Canned::bytes(200, body=b"README\n\x1b[31mtest")],
  )
  assert_eq(result.code, 0, msg=result.stderr)
  assert_true(result.requests[1].request.url.has_suffix("/acme/gh-tool/readme"))
  assert_true(result.text().contains("README"))
  assert_false(result.text().contains("\u001b"))
  assert_false(result.stderr.contains("../gh-tool"))
  assert_true(files.is_empty())
  let confirmed = invoke(
    args,
    env~,
    files~,
    terminal=true,
    input=b"acme/gh-tool\nInstall\ny\n",
    replies=[
      search,
      binary_release("v2", null),
      @testing.Canned::bytes(200, body=b"binary"),
    ],
  )
  assert_eq(confirmed.code, 0, msg=confirmed.stderr)
  assert_eq(files["/data/gh/extensions/gh-tool/gh-tool"], b"binary")
}
