///|
async test "only local config and alias operations work without an account" {
  let r = invoke(["config", "list"], env=Map([]))
  assert_eq(r.code, 0)
  assert_true(r.text().contains("git_protocol=https"))
  let link = invoke(
    ["browse", "-n", "-R", "org/repo", "--actions"],
    env=Map([]),
  )
  assert_eq(link.code, 4)
  let aliases = invoke(["alias", "list"], env=Map([]))
  assert_eq(aliases.text(), "co: pr checkout\n")
}

///|
async test "repo view maps the public fields and skips README when selecting JSON" {
  let r = invoke(
    [
      "repo", "view", "cli/cli", "--json", "nameWithOwner,visibility,defaultBranchRef",
      "--jq", ".defaultBranchRef.name",
    ],
    replies=[
      graph({
        "repository": {
          "nameWithOwner": "cli/cli",
          "visibility": "PUBLIC",
          "defaultBranchRef": { "name": "trunk" },
        },
      }),
    ],
  )
  assert_eq(r.code, 0)
  assert_eq(r.text(), "trunk\n")
  assert_eq(r.requests.length(), 1)
}

///|
async test "repository selections preserve counts, nullable topics and owner node IDs" {
  let r = invoke(
    argv(
      "repo view --json issues,pullRequests,owner,repositoryTopics,description,licenseInfo,languages",
    ),
    replies=[
      graph({
        "repository": {
          "issues": { "totalCount": 2 },
          "pullRequests": { "totalCount": 1 },
          "owner": { "id": "O_123", "login": "acme" },
          "repositoryTopics": { "nodes": [] },
          "description": null,
          "licenseInfo": { "name": "MIT", "nickname": null },
          "languages": {
            "edges": [{ "size": 120, "node": { "name": "MoonBit" } }],
          },
        },
      }),
    ],
  )
  assert_eq(r.code, 0, msg=r.stderr)
  assert_eq(@json.parse(r.text()), {
    "issues": { "totalCount": 2 },
    "pullRequests": { "totalCount": 1 },
    "owner": { "id": "O_123", "login": "acme" },
    "repositoryTopics": null,
    "description": "",
    "licenseInfo": { "name": "MIT", "nickname": "" },
    "languages": [{ "size": 120, "node": { "name": "MoonBit" } }],
  })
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
      ["repo", "delete", "org/project", "--yes=false"],
      ["repo", "archive"],
      ["repo", "edit", "--visibility", "public"],
    ] {
    let r = invoke(args)
    assert_eq(r.code, 1)
    assert_true(r.requests.is_empty())
  }
  let r = invoke(
    [
      "repo", "create", "org/project", "--private=true", "--add-readme", "-h", "https://example.com/",
    ],
    replies=[ok({ "html_url": "https://github.com/org/project" })],
  )
  assert_eq(r.code, 0)
  assert_true(r.requests[0].request.url.has_suffix("/orgs/org/repos"))
  assert_true(
    r.body(0) ==
    {
      "name": "project",
      "visibility": "private",
      "auto_init": true,
      "homepage": "https://example.com/",
    },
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

///|
async test "browse checks the repo before printing URLs and opens the browser directly" {
  let args = ["browse", "-n", "--actions"]
  let found = invoke(args, replies=[@testing.Canned::bytes(200)])
  assert_eq(found.code, 0, msg=found.stderr)
  assert_eq(found.requests[0].request.meth.to_string(), "HEAD")
  assert_eq(
    found.requests[0].request.url,
    "https://api.github.com/repos/acme/widgets",
  )
  assert_eq(found.text(), "https://github.com/acme/widgets/actions\n")
  let missing = invoke(args, replies=[@testing.Canned::bytes(404)])
  assert_eq(missing.code, 1)
  assert_true(missing.stdout.is_empty())
  let browser = []
  let open = invoke(["browse", "42"], browser~)
  assert_eq(open.code, 0, msg=open.stderr)
  assert_eq(browser, ["https://github.com/acme/widgets/issues/42"])
}

///|
async test "browse path selection uses the remote default branch and escapes line anchors" {
  let info = ok({ "full_name": "acme/widgets", "default_branch": "stable" })
  let exists = @testing.Canned::bytes(200)
  let r = invoke(["browse", "-n", "docs/file name.md:2-5"], replies=[
    info, exists,
  ])
  assert_eq(r.code, 0, msg=r.stderr)
  assert_eq(
    r.text(),
    "https://github.com/acme/widgets/blob/stable/docs/file%20name.md?plain=1#L2-L5\n",
  )
  let commit = invoke(["browse", "docs", "--commit=abcdef1", "-n"], replies=[
    exists,
  ])
  assert_eq(commit.code, 0, msg=commit.stderr)
  assert_eq(
    commit.text(),
    "https://github.com/acme/widgets/tree/abcdef1/docs\n",
  )
}
