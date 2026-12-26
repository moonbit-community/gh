///|
async test "PR and issue status group the selected fields by role" {
  let r = invoke(["pr", "status", "--json", "number"], replies=[
    ok([{ "number": 4 }]),
    ok({ "items": [{ "number": 5 }] }),
    ok({ "items": [] }),
  ])
  assert_true(
    @json.parse(r.text()) ==
    {
      "currentBranch": { "number": 4 },
      "createdBy": [{ "number": 5 }],
      "needsReview": [],
    },
  )
  let issues = invoke(
    ["issue", "status", "--json", "number", "-q", ".mentioned[].number"],
    replies=[
      ok({ "items": [] }),
      ok({ "items": [{ "number": 8 }] }),
      ok({ "items": [] }),
    ],
  )
  assert_eq(issues.text(), "8\n")
}

///|
async test "explicit false filters before counting and searchable PR heads cost one request per batch" {
  let draft : Json = { "number": 7, "draft": true }
  let ready : Json = { "number": 8, "draft": false }
  for (flag, expected) in [("--draft", 7), ("--draft=false", 8)] {
    let replies = if expected == 7 {
      [ok([draft, ready])]
    } else {
      [
        page([draft], "https://api.github.com/repos/acme/widgets/pulls?page=2"),
        ok([ready]),
      ]
    }
    let r = invoke(
      argv("pr list -L 1 --json number --jq .[0].number " + flag),
      replies~,
    )
    assert_eq(r.text(), expected.to_string() + "\n", msg=r.stderr)
  }
  let simple = invoke(
    argv("pr list --author alice --draft=false --json number"),
    replies=[ok({ "items": [ready] })],
  )
  assert_eq(simple.requests.length(), 1)
  assert_true(simple.requests[0].request.url.contains("draft%3Afalse"))
  assert_true(@json.parse(simple.text()) == [{ "number": 8 }])
  let items : Array[Json] = []
  let details : Map[String, Json] = Map([])
  for n in 0..<5 {
    items.push({
      "number": Json(n + 1),
      "title": "fix",
      "state": "open",
      "pull_request": {},
      "created_at": "today",
    })
    details[if n == 0 { "pullRequest" } else { "item\{n}" }] = {
      "isCrossRepository": Json::boolean(n == 1),
      "headRepositoryOwner": { "login": "alice" },
      "headRefName": Json::string("topic-\{n}"),
    }
  }
  let r = invoke(argv("pr list -L 5 --author alice"), replies=[
    ok({ "items": Json::array(items) }),
    graph({ "repository": Json::object(details) }),
  ])
  assert_eq(r.code, 0, msg=r.stderr)
  assert_eq(r.requests.length(), 2)
  assert_true(r.body(1) is { "variables": { "n0": 1, "n4": 5, .. }, .. })
  assert_true(r.text().contains("2\tfix\talice:topic-1\tOPEN\ttoday"))
  assert_true(r.text().has_suffix("5\tfix\ttopic-4\tOPEN\ttoday\n"))
}

///|
async test "pull request list batches detail fields" {
  let rows = ok([{ "number": 3, "title": "a" }, { "number": 8, "title": "b" }])
  let r = invoke(["pr", "list", "--json", "number,additions,reviewDecision"], replies=[
    rows,
    ok({
      "data": {
        "repository": {
          "pullRequest": { "reviewDecision": null, "additions": 2 },
          "item1": { "reviewDecision": "APPROVED", "additions": 4 },
        },
      },
    }),
  ])
  assert_eq(r.code, 0)
  assert_true(
    @json.parse(r.text()) ==
    [
      { "number": 3, "reviewDecision": "", "additions": 2 },
      { "number": 8, "reviewDecision": "APPROVED", "additions": 4 },
    ],
  )
  assert_true(r.body(1) is { "variables": { "n0": 3, "n1": 8, .. }, .. })
}

///|
async test "create pull request fills commit text locally and issue create resolves @me" {
  let r = invoke(["pr", "create", "-B", "main", "--fill", "--dry-run"])
  assert_eq(r.code, 0)
  assert_true(
    @json.parse(r.text())
    is {
      "head": "fix/docs",
      "base": "main",
      "title": "Fix docs",
      "body": "Fix links",
      ..
    },
  )
  assert_true(r.requests.is_empty())
  let issue = invoke(
    ["issue", "create", "-t", "Fix docs", "-a", "@me", "-l", "doc"],
    replies=[ok({ "login": "alice" }), ok({ "html_url": "link" })],
  )
  assert_true(
    issue.body(1) ==
    { "title": "Fix docs", "assignees": ["alice"], "labels": ["doc"] },
  )
}

///|
async test "merge and revert enforce pull identity, head guard and draft state" {
  let row = ok({ "number": 9, "title": "fix", "node_id": "pr", "merged": true })
  let r = invoke(
    ["pr", "merge", "9", "--auto", "--squash", "--match-head-commit", HEAD_OID],
    replies=[
      merge_policy(false),
      ok({ "data": { "result": { "pullRequest": { "id": "pr" } } } }),
    ],
  )
  assert_eq(r.code, 0)
  assert_true(
    r.body(1)
    is {
      "variables": {
        "input": {
          "mergeMethod": "SQUASH",
          "expectedHeadOid": String(HEAD_OID),
          "pullRequestId": "pr",
          ..
        },
        ..
      },
      ..
    },
  )
  let revert = invoke(["pr", "revert", "9", "-d"], replies=[
    row,
    ok({
      "data": {
        "revertPullRequest": { "revertPullRequest": { "url": "reverted" } },
      },
    }),
  ])
  assert_eq(revert.text(), "reverted\n")
  assert_true(
    revert.body(1)
    is {
      "variables": { "input": { "draft": true, "pullRequestId": "pr", .. }, .. },
      ..
    },
  )
  let denied = invoke(["pr", "merge", "9", "--merge", "-d"], replies=[row])
  assert_eq(denied.code, 1)
  assert_eq(denied.requests.length(), 1)
}

///|
async test "issue development links to the exact base revision" {
  let r = invoke(["issue", "develop", "5", "-b", "trunk", "-n", "fix"], replies=[
    ok({ "number": 5, "title": "repair", "node_id": "issue" }),
    ok({ "object": { "sha": "base" } }),
    ok({
      "data": {
        "createLinkedBranch": { "linkedBranch": { "ref": { "name": "fix" } } },
      },
    }),
  ])
  assert_eq(r.text(), "fix\n")
  assert_true(
    r.body(2)
    is {
      "variables": {
        "input": { "issueId": "issue", "oid": "base", "name": "fix", .. },
        ..
      },
      ..
    },
  )
}

///|
async test "project edits use the requested value type and distinguish clearing a field" {
  let cmd = [
    "project", "item-edit", "--project-id", "proj", "--field-id", "size", "--id",
    "item", "--format", "json",
  ]
  let response = ok({ "data": { "result": { "value": { "id": "item" } } } })
  let n = invoke([..cmd, "--number", "-1.5"], replies=[response])
  assert_eq(n.code, 0)
  assert_true(
    n.body(0)
    is {
      "variables": {
        "input": { "value": { "number": -1.5, .. }, "fieldId": "size", .. },
        ..
      },
      ..
    },
  )
  let clear = invoke([..cmd, "--clear"], replies=[response])
  assert_eq(clear.code, 0)
  assert_true(
    clear.body(0)
    is {
      "variables": {
        "input": {
          "projectId": "proj",
          "fieldId": "size",
          "itemId": "item",
          ..
        },
        ..
      },
      ..
    },
  )
  assert_eq(invoke([..cmd, "--number", "9", "--clear"]).code, 1)
}

///|
async test "repo nested commands enforce deploy key permissions and template selection" {
  let r = invoke(
    ["repo", "deploy-key", "add", "-", "-t", "ci"],
    input=b"ssh-ed25519 test\n",
    replies=[ok({ "id": 1 })],
  )
  assert_true(
    r.body(0) == { "title": "ci", "key": "ssh-ed25519 test", "read_only": true },
  )
  let template = invoke(["repo", "license", "view", "MIT"], replies=[
    ok({ "body": "license text" }),
  ])
  assert_true(template.requests[0].request.url.has_suffix("/licenses/mit"))
  assert_eq(template.text(), "license text")
}

///|
async test "verification never accepts an absent or malformed signature" {
  let ref_data = ok({
    "object": { "sha": "63837fb778d6a39f02be0ce76ff89f2bc8d74bdc" },
  })
  for
    response in [
      ok({ "attestations": [] }),
      ok({ "attestations": [{ "bundle": {} }] }),
    ] {
    for line in ["release verify v1", "release verify-asset v1 file.txt"] {
      let r = invoke(argv(line), files={ "file.txt": b"example" }, replies=[
        ref_data, response,
      ])
      assert_eq(r.code, 1)
      assert_true(r.stdout.is_empty())
      assert_true(r.requests[1].request.url.contains("predicate_type=release"))
    }
  }
}

///|
async test "browser targets use the explicit GitHub URL and leave git untouched" {
  let browser = []
  let r = invoke(
    ["pr", "view", "https://github.com/repo/other/pull/9", "-w"],
    browser~,
  )
  assert_eq(r.code, 0)
  assert_eq(browser[0], "https://github.com/repo/other/pull/9")
  assert_true(r.requests.is_empty())
}
