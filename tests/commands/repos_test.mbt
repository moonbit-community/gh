///|
async test "config and browse work without an account" {
  let r = invoke(["config", "list"], env=Map([]))
  assert_eq(r.code, 0)
  assert_true(r.text().contains("git_protocol=https"))
  let link = invoke(
    ["browse", "-n", "-R", "org/repo", "--actions"],
    env=Map([]),
  )
  assert_eq(link.text(), "https://github.com/org/repo/actions\n")
  let aliases = invoke(["alias", "list"], env=Map([]))
  assert_eq(aliases.text(), "")
}

///|
async test "repo view maps the public fields and skips README when selecting JSON" {
  let r = invoke(
    [
      "repo", "view", "cli/cli", "--json", "nameWithOwner,visibility,defaultBranchRef",
      "--jq", ".defaultBranchRef.name",
    ],
    replies=[
      ok({
        "full_name": "cli/cli",
        "visibility": "public",
        "default_branch": "trunk",
      }),
    ],
  )
  assert_eq(r.code, 0)
  assert_eq(r.text(), "trunk\n")
  assert_eq(r.requests.length(), 1)
}

///|
async test "repo read-file preserves binary files and rejects terminal escapes" {
  let r = invoke(["repo", "read-file", "a/b.bin", "--ref", "main"], replies=[
    @testing.Canned::bytes(200, body=b"\xff\x00"),
  ])
  assert_eq(r.code, 0)
  assert_true(
    r.requests[0].request.url.has_suffix("/contents/a/b.bin?ref=main"),
  )
  assert_eq(r.stdout, b"\xff\x00")
  let unsafe_file = invoke(["repo", "read-file", "a"], replies=[
    @testing.Canned::bytes(200, body=b"a\x1bb"),
  ])
  assert_eq(unsafe_file.code, 1)
  assert_true(unsafe_file.stdout.is_empty())
}

///|
async test "repository creation requires explicit visibility and deletes require confirmation" {
  for
    args in [
      ["repo", "create", "demo"],
      ["repo", "delete", "org/project"],
      ["repo", "archive"],
      ["repo", "edit", "--visibility", "public"],
    ] {
    let r = invoke(args)
    assert_eq(r.code, 1)
    assert_true(r.requests.is_empty())
  }
  let r = invoke(
    ["repo", "create", "org/project", "--private", "--add-readme"],
    replies=[ok({ "html_url": "https://github.com/org/project" })],
  )
  assert_eq(r.code, 0)
  assert_true(r.requests[0].request.url.has_suffix("/orgs/org/repos"))
  assert_true(
    r.body(0) ==
    { "name": "project", "visibility": "private", "auto_init": true },
  )
}

///|
async test "release field names, draft state and search results" {
  let r = invoke(
    ["release", "create", "v1", "--draft", "--notes-file", "-"],
    input=b"some notes",
    replies=[ok({ "html_url": "https://github.com/org/repo/releases/tag/v1" })],
  )
  assert_eq(r.code, 0)
  assert_true(
    r.body(0) == { "tag_name": "v1", "draft": true, "body": "some notes" },
  )
  let search = invoke(
    ["search", "repos", "moonbit", "--json", "fullName,isFork"],
    replies=[ok({ "items": [{ "full_name": "o/r", "fork": false }] })],
  )
  assert_eq(search.code, 0)
  assert_true(
    @json.parse(search.text()) == [{ "fullName": "o/r", "isFork": false }],
  )
}
