///|
async test "download a matching asset over a credential-free redirect" {
  let headers = @http.Headers::of([
    (
      "Location", "https://release-assets.githubusercontent.com/data?sig=fixture",
    ),
  ])
  let r = invoke(
    [
      "release", "download", "v1", "-p", "*.zip", "-O", "-", "--allow-escape-sequences",
    ],
    replies=[
      ok({
        "tag_name": "v1",
        "assets": [
          { "id": 8, "name": "data.zip" },
          { "id": 9, "name": "skip.txt" },
        ],
      }),
      @testing.Canned::bytes(302, headers~),
      @testing.Canned::bytes(200, body=b"\x00\xff\x1b"),
    ],
  )
  assert_eq(r.code, 0)
  assert_eq(r.stdout, b"\x00\xff\x1b")
  assert_true(r.requests[1].request.url.has_suffix("/releases/assets/8"))
  assert_true(r.requests[1].request.headers.contains("Authorization"))
  assert_false(r.requests[2].request.headers.contains("Authorization"))
}

///|
async test "archive extraction is bounded to relative paths" {
  for
    name in [
      "nested/test.txt", "../outside", "dir/../../x", "/absolute", "nested\\bad",
      "C:/escape",
    ] {
    let archive = @zip.Archive()
    archive.insert(name, b"data")
    let files : Map[String, Bytes] = Map([])
    let r = invoke(["run", "download", "4400000000", "-D", "out"], files~, replies=[
      ok({ "artifacts": [{ "id": 7, "name": "report" }] }),
      @testing.Canned::bytes(200, body=@zip.write(archive)),
    ])
    if name == "nested/test.txt" {
      assert_eq(r.code, 0)
      assert_eq(files["out/nested/test.txt"], b"data")
    } else {
      assert_eq(r.code, 1)
      assert_true(files.is_empty())
    }
  }
}

///|
async test "artifact requests reject unsigned changes to other hosts" {
  let headers = @http.Headers::of([("Location", "https://wrong.test/data")])
  let r = invoke(["run", "view", "42", "--log"], replies=[
    @testing.Canned::bytes(302, headers~),
  ])
  assert_eq(r.code, 1)
  assert_eq(r.requests.length(), 1)
}

///|
async test "PR details and metadata changes request only the selected operations" {
  let view = ok({
    "number": 4,
    "title": "Title",
    "html_url": "https://github.com/acme/widgets/pull/4",
  })
  let r = invoke(["pr", "view", "4", "--json", "number,reviewDecision,files"], replies=[
    view,
    ok({
      "data": {
        "repository": {
          "pullRequest": {
            "reviewDecision": "APPROVED",
            "files": { "nodes": [{ "path": "main.mbt" }] },
          },
        },
      },
    }),
  ])
  assert_eq(r.code, 0)
  assert_true(
    @json.parse(r.text()) ==
    {
      "number": 4,
      "reviewDecision": "APPROVED",
      "files": [{ "path": "main.mbt" }],
    },
  )
  let change = invoke(
    [
      "pr", "edit", "4", "--add-label", "ready", "--remove-reviewer", "owner/team",
    ],
    replies=[view, ok([]), ok({})],
  )
  assert_eq(change.code, 0)
  assert_true(change.requests[1].request.url.has_suffix("/issues/4/labels"))
  assert_true(change.body(1) == { "labels": ["ready"] })
  assert_true(
    change.requests[2].request.url.has_suffix("/pulls/4/requested_reviewers"),
  )
  assert_true(change.body(2) == { "reviewers": [], "team_reviewers": ["team"] })
}
