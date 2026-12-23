///|
async test "issue limit excludes pull requests and continues to second page" {
  let r = invoke(
    [
      "issue", "list", "-R", "org/test", "--json", "number,state,title", "--limit",
      "1",
    ],
    replies=[
      page(
        [{ "number": 1, "pull_request": {} }],
        "https://api.github.com/repos/org/test/issues?page=2",
      ),
      ok([{ "number": 2, "title": "bug", "state": "open" }, { "number": 3 }]),
    ],
  )
  assert_eq(r.code, 0)
  assert_true(
    r.requests[0].request.url.has_prefix(
      "https://api.github.com/repos/org/test/issues?",
    ),
  )
  assert_true(
    @json.parse(r.text()) == [{ "number": 2, "title": "bug", "state": "OPEN" }],
  )
}

///|
async test "PR creation and comments use different endpoints" {
  let r = invoke(
    ["pr", "create", "--draft", "-t", "T", "-F", "-", "--base", "main"],
    input=b"details",
    replies=[ok({ "html_url": "https://github.com/acme/widgets/pull/1" })],
  )
  assert_eq(r.code, 0)
  assert_eq(
    r.requests[0].request.url,
    "https://api.github.com/repos/acme/widgets/pulls",
  )
  assert_true(
    r.body(0) ==
    {
      "title": "T",
      "body": "details",
      "head": "fix/docs",
      "base": "main",
      "draft": true,
    },
  )
  assert_eq(r.text(), "https://github.com/acme/widgets/pull/1\n")
  let c = invoke(["pr", "comment", "1", "-b", "hello"], replies=[
    ok({ "html_url": "url" }),
  ])
  assert_eq(
    c.requests[0].request.url,
    "https://api.github.com/repos/acme/widgets/issues/1/comments",
  )
  assert_true(c.body(0) == { "body": "hello" })
}

///|
async test "PR merge verifies the server receipt and forwards the expected commit" {
  let r = invoke(
    ["pr", "merge", "33", "--match-head-commit", "abc", "--squash"],
    replies=[ok({ "merged": false })],
  )
  assert_eq(r.code, 1)
  assert_true(r.body(0) == { "sha": "abc", "merge_method": "squash" })
  assert_eq(r.requests[0].request.meth.to_string(), "PUT")
}

///|
async test "pull list displays the fork owner and creation time while JSON retains the plain ref" {
  let row : Json = {
    "number": 4,
    "title": "docs",
    "state": "open",
    "head": {
      "ref": "draft",
      "label": "author:draft",
      "repo": { "full_name": "author/widgets" },
    },
    "base": { "repo": { "full_name": "acme/widgets" } },
    "created_at": "2026-10-10T10:11:12Z",
    "updated_at": "2026-11-11T11:11:11Z",
  }
  let r = invoke(["pr", "ls"], replies=[ok([row])])
  assert_eq(r.text(), "4\tdocs\tauthor:draft\tOPEN\t2026-10-10T10:11:12Z\n")
  let data = invoke(["pr", "list", "--json", "headRefName"], replies=[ok([row])])
  assert_true(@json.parse(data.text()) == [{ "headRefName": "draft" }])
}

///|
async test "authors retain GitHub node IDs and distinguish app logins" {
  let data = invoke(["pr", "list", "--json", "author,labels"], replies=[
    ok([{ "number": 1, "user": { "id": 5 } }, { "number": 2 }]),
    ok({
      "data": {
        "repository": {
          "pullRequest": {
            "author": {
              "__typename": "User",
              "login": "user",
              "id": "U_1",
              "name": null,
            },
            "labels": {
              "nodes": [
                {
                  "id": "LA_1",
                  "name": "bug",
                  "description": null,
                  "color": "ffeeaa",
                },
              ],
            },
          },
          "item1": {
            "author": { "__typename": "Bot", "login": "dependabot" },
            "labels": { "nodes": [] },
          },
        },
      },
    }),
  ])
  assert_true(
    @json.parse(data.text()) ==
    [
      {
        "author": { "login": "user", "name": "", "id": "U_1", "is_bot": false },
        "labels": [
          { "name": "bug", "id": "LA_1", "description": "", "color": "ffeeaa" },
        ],
      },
      { "author": { "login": "app/dependabot", "is_bot": true }, "labels": [] },
    ],
  )
}

///|
async test "issue view accepts a pull request number without allowing issue mutations on PRs" {
  let row = ok({
    "number": 1,
    "title": "first",
    "state": "closed",
    "pull_request": { "merged_at": "2026-01-02T00:00:00Z" },
  })
  let r = invoke(["issue", "view", "1", "--json", "number,state"], replies=[row])
  assert_true(@json.parse(r.text()) == { "number": 1, "state": "MERGED" })
  assert_eq(
    invoke(["issue", "develop", "1", "--base", "main"], replies=[row]).code,
    1,
  )
}

///|
async test "edit last selects the signed-in user's most recent comment" {
  let result = invoke(["pr", "comment", "4", "--edit-last", "-b", "new"], replies=[
    ok({ "login": "alice" }),
    ok([
      { "id": 1, "user": { "login": "alice" } },
      { "id": 2, "user": { "login": "alice" } },
      { "id": 3, "user": { "login": "bob" } },
    ]),
    ok({ "html_url": "https://github.com/acme/widgets/pull/4#issuecomment-2" }),
  ])
  assert_true(result.requests[2].request.url.has_suffix("/issues/comments/2"))
  assert_true(result.body(2) == { "body": "new" })
  assert_eq(invoke(["issue", "comment", "1", "--delete-last"]).code, 1)
}

///|
async test "issue edit reverses the blocking relationship for --add-blocking" {
  let r = invoke(["issue", "edit", "1", "--add-blocking", "2"], replies=[
    ok({ "number": 1, "title": "first", "html_url": "one" }),
    ok({ "number": 1, "title": "first", "node_id": "a" }),
    ok({ "number": 2, "title": "second", "node_id": "b" }),
    ok({ "data": { "addBlockedBy": { "clientMutationId": null } } }),
  ])
  assert_eq(r.code, 0)
  assert_true(
    r.body(3)
    is {
      "variables": {
        "input": { "issueId": "b", "blockingIssueId": "a", .. },
        ..
      },
      ..
    },
  )
}

///|
async test "attaching to an existing issue preserves its body and uses the upload origin" {
  let r = invoke(
    ["issue", "edit", "1", "--attach", "test.png#example"],
    env={ "GH_REPO": "acme/widgets", "GH_TOKEN": "ghp_example" },
    files={ "test.png": b"image" },
    replies=[
      ok({ "number": 1, "title": "title", "body": "previous text" }),
      ok({
        "id": 7,
        "full_name": "acme/widgets",
        "permissions": { "push": true },
      }),
      ok({ "url": "https://github.com/user-attachments/assets/example" }),
      ok({ "html_url": "https://github.com/acme/widgets/issues/1" }),
    ],
  )
  assert_eq(r.code, 0)
  assert_true(
    r.requests[2].request.url.has_prefix(
      "https://uploads.github.com/user-attachments/assets?",
    ),
  )
  assert_true(
    r.body(3) ==
    {
      "body": "previous text\n\n![example](https://github.com/user-attachments/assets/example)",
    },
  )
}

///|
async test "ticket prompts cancel before writes and never consume redirected input" {
  let args = ["issue", "create"]
  let input = b"\nTitle\nBody\n3\n"
  for
    result in [
      invoke(args, input~, terminal=true),
      invoke(
        ["pr", "create", "--base", "main", "--head", "branch"],
        input~,
        terminal=true,
      ),
      invoke(["issue", "comment", "1"], input=b"test\nCancel\n", terminal=true),
      invoke(
        ["issue", "comment", "1", "--delete-last"],
        input=b"no\n",
        terminal=true,
      ),
    ] {
    assert_eq(result.code, 2, msg=result.stderr)
    assert_true(result.requests.is_empty())
  }
  let offline = invoke(args, input~)
  assert_eq(offline.code, 1)
  assert_false(offline.stderr.contains("? Title"))
  let result = invoke(args, terminal=true, input=b"Title\nBody\nSubmit\n", replies=[
    ok({ "html_url": "https://github.com/acme/widgets/issues/1" }),
  ])
  assert_eq(result.code, 0, msg=result.stderr)
  assert_true(result.body(0) is { "title": "Title", "body": "Body", .. })
  assert_eq(result.text(), "https://github.com/acme/widgets/issues/1\n")
}

///|
async test "interactive editor can revise a body before submission" {
  let r = invoke(
    ["issue", "create", "-t", "Title"],
    terminal=true,
    input=b"Draft\n2\n1\n",
    env={
      "GH_REPO": "acme/widgets",
      "GH_TOKEN": "fixture",
      "GH_EDITOR": "test-editor",
    },
    on_edit=(cmd, content) => {
      assert_eq(cmd, "test-editor")
      assert_eq(content, "Draft")
      "Revised\nbody"
    },
    replies=[ok({ "html_url": "https://github.com/acme/widgets/issues/2" })],
  )
  assert_eq(r.code, 0, msg=r.stderr)
  assert_true(r.body(0) is { "body": "Revised\nbody", .. })
}
