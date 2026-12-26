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
async test "bulk issue edits validate the entire target list and report partial failures" {
  let args = argv(
    "issue edit 7 https://github.com/acme/widgets/issues/8 9 --body-file -",
  )
  let result = invoke(args, input=b"multi", replies=[
    ok({ "html_url": "https://github.com/acme/widgets/issues/7" }),
    @testing.Canned::bytes(403, body=b"{\"message\":\"denied\"}"),
    ok({ "html_url": "https://github.com/acme/widgets/issues/9" }),
  ])
  assert_eq(result.code, 1, msg=result.stderr)
  assert_eq(result.requests.length(), 3, msg=result.stderr)
  for i, req in result.requests {
    assert_true(req.request.url.has_suffix("/acme/widgets/issues/\{7+i}"))
    assert_eq(result.body(i), { "body": "multi" })
  }
  assert_true(result.stderr.contains("#8"))
  assert_true(result.text().contains("/issues/9"))
  let urls = invoke(
    argv(
      "issue edit https://github.com/acme/widgets/issues/7 https://github.com/acme/widgets/issues/8 --title Batch",
    ),
    replies=[ok({ "html_url": "seven" }), ok({ "html_url": "eight" })],
  )
  assert_eq(urls.code, 0, msg=urls.stderr)
  assert_eq(urls.text(), "seven\neight\n")
  assert_eq(urls.body(0), { "title": "Batch" })
  assert_eq(urls.body(1), urls.body(0))
  for
    bad in [
      "7 0", "https://github.com/a/b/issues/1 https://github.com/a/c/issues/1", "-R acme/widgets 7 https://github.com/other/widgets/issues/8",
    ] {
    let r = invoke(argv("issue edit " + bad + " --title T"))
    assert_eq(r.code, 1)
    assert_true(r.requests.is_empty())
  }
}

///|
async test "PR creation and comments use different endpoints" {
  let r = invoke(
    [
      "pr", "create", "--draft", "-t", "T", "-F", "-", "--base", "main", "--head",
      "fix/docs",
    ],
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
const HEAD_OID = "0123456789abcdef0123456789abcdef01234567"

///|
fn merge_policy(queue : Bool, queued~ : Bool = false) -> @testing.Canned {
  graph({
    "repository": {
      "pullRequest": {
        "id": "pr",
        "state": "OPEN",
        "headRefOid": Json::string(HEAD_OID),
        "isMergeQueueEnabled": Json::boolean(queue),
        "isInMergeQueue": Json::boolean(queued),
        "mergeStateStatus": "BLOCKED",
      },
    },
  })
}

///|
async test "already queued PRs issue a warning without merging or cleaning up" {
  for
    line in [
      "pr merge 7", "pr merge 7 --admin --squash --delete-branch", "pr merge 7 --disable-auto",
    ] {
    let git = []
    let r = invoke(argv(line), replies=[merge_policy(true, queued=true)], git~)
    assert_eq(r.code, 0, msg=r.stderr)
    assert_eq(
      r.stderr,
      "! Pull request acme/widgets#7 is already queued to merge\n",
    )
    assert_eq(r.requests.length(), 1)
    assert_true(git.is_empty())
  }
}

///|
async test "only a merge queue permits omitting the strategy without prompting" {
  let blocked = invoke(argv("pr merge 7"), replies=[merge_policy(false)])
  assert_eq(blocked.code, 1)
  assert_eq(blocked.requests.length(), 1)
  let r = invoke(argv("pr merge 7"), replies=[
    merge_policy(true),
    graph({ "result": { "pullRequest": { "id": "pr" } } }),
  ])
  assert_eq(r.code, 0, msg=r.stderr)
  assert_true(r.body(1).stringify().contains("enablePullRequestAutoMerge"))
  assert_true(
    r.body(1) is { "variables": { "input": input, .. }, .. } &&
    input ==
    { "pullRequestId": "pr", "expectedHeadOid": Json::string(HEAD_OID) },
  )
  let direct = invoke(argv("pr merge 7 --admin --squash"), replies=[
    merge_policy(true),
    graph({ "result": { "pullRequest": { "id": "pr", "merged": true } } }),
  ])
  assert_eq(direct.code, 0, msg=direct.stderr)
  assert_true(direct.body(1).stringify().contains("mergePullRequest("))
  for
    line in ["pr merge 7 --delete-branch", "pr merge 7 --match-head-commit abc"] {
    let denied = invoke(argv(line), replies=[merge_policy(true)])
    assert_eq(denied.code, 1)
    assert_eq(denied.requests.length(), 1)
  }
}

///|
async test "PR merge verifies the server receipt and forwards the expected commit" {
  let r = invoke(
    ["pr", "merge", "33", "--match-head-commit", HEAD_OID, "--squash"],
    replies=[merge_policy(false), ok({ "merged": false })],
  )
  assert_eq(r.code, 1)
  assert_true(
    r.body(1) == { "sha": Json::string(HEAD_OID), "merge_method": "squash" },
  )
  assert_eq(r.requests[1].request.meth.to_string(), "PUT")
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
async test "comment IDs, reaction counts and commit authors survive nested projection and pagination" {
  let row = ok({ "number": 1, "title": "fix" })
  let details = graph({
    "repository": {
      "pullRequest": {
        "mergedBy": { "id": "U", "login": "alice", "name": null },
        "commits": {
          "nodes": [
            {
              "commit": {
                "authors": {
                  "nodes": [
                    {
                      "name": "Alice",
                      "email": "a@example.org",
                      "user": { "id": "U", "login": "alice" },
                    },
                  ],
                },
              },
            },
          ],
        },
        "comments": {
          "nodes": [
            {
              "id": "IC_1",
              "minimizedReason": null,
              "reactionGroups": [
                { "users": { "totalCount": 0 } },
                { "content": "HEART", "users": { "totalCount": 1 } },
              ],
            },
          ],
          "pageInfo": { "endCursor": "next", "hasNextPage": true },
        },
      },
    },
  })
  let more = graph({
    "repository": {
      "ticket": {
        "comments": {
          "nodes": [{ "id": "IC_2" }],
          "pageInfo": { "hasNextPage": false },
        },
      },
    },
  })
  let r = invoke(argv("pr view 1 --json comments,commits,mergedBy"), replies=[
    row, details, more,
  ])
  assert_eq(r.code, 0, msg=r.stderr)
  assert_true(r.body(2) is { "variables": { "after": "next", .. }, .. })
  assert_true(
    @json.parse(r.text())
    is {
      "comments": [
        {
          "id": "IC_1",
          "minimizedReason": "",
          "reactionGroups": [{ "content": "HEART", .. }],
          ..
        },
        { "id": "IC_2", .. },
      ],
      "commits": [{ "authors": [{ "id": "U", "login": "alice", .. }], .. }],
      "mergedBy": { "id": "U", "name": "", "is_bot": false, .. },
      ..
    },
  )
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
