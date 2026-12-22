///|
async test "Actions run IDs keep their original precision, even above 32 bits" {
  let r = invoke(
    [
      "run", "list", "--workflow", "ci.yml", "-b", "main", "-s", "failure", "--json",
      "databaseId,headBranch,conclusion",
    ],
    replies=[
      ok({
        "workflow_runs": [
          { "id": 50938668647, "head_branch": "main", "conclusion": "failure" },
        ],
      }),
    ],
  )
  assert_eq(r.code, 0)
  let url = r.requests[0].request.url
  assert_true(url.contains("/actions/workflows/ci.yml/runs?"))
  assert_true(url.contains("branch=main"))
  assert_true(url.contains("status=failure"))
  assert_true(
    @json.parse(r.text()) ==
    [
      {
        "databaseId": 50938668647,
        "headBranch": "main",
        "conclusion": "failure",
      },
    ],
  )
}

///|
async test "run view --exit-status writes JSON before signaling failure" {
  let r = invoke(
    ["run", "view", "50938668647", "--json", "conclusion", "--exit-status"],
    replies=[ok({ "status": "completed", "conclusion": "failure" })],
  )
  assert_eq(r.code, 1)
  assert_eq(r.stderr, "")
  assert_true(@json.parse(r.text()) == { "conclusion": "failure" })
}

///|
async test "dispatch inputs remain strings and rerun accepts 201 without a body" {
  let r = invoke(
    [
      "workflow", "run", "ci.yml", "--ref", "fix/ci", "-f", "deploy=false", "-F",
      "count=2",
    ],
    replies=[@testing.Canned::bytes(204)],
  )
  assert_eq(r.code, 0)
  assert_true(
    r.requests[0].request.url.has_suffix("/actions/workflows/ci.yml/dispatches"),
  )
  assert_true(
    r.body(0) ==
    { "ref": "fix/ci", "inputs": { "deploy": "false", "count": "2" } },
  )
  let retry = invoke(["run", "rerun", "50938668647", "--failed", "--debug"], replies=[
    @testing.Canned::bytes(201),
  ])
  assert_eq(retry.code, 0)
  assert_true(
    retry.requests[0].request.url.has_suffix("/50938668647/rerun-failed-jobs"),
  )
  assert_true(retry.body(0) == { "enable_debug_logging": true })
}

///|
async test "PR checks distinguish pending from failed and skipped checks" {
  for
    (state, code) in [
      ("IN_PROGRESS", 8),
      ("FAILURE", 1),
      ("SKIPPED", 0),
      ("SUCCESS", 0),
    ] {
    let check : Json = {
      "__typename": "CheckRun",
      "name": "build",
      "status": Json::string(state),
      "isRequired": true,
    }
    let contexts : Json = {
      "nodes": [check],
      "pageInfo": { "hasNextPage": false },
    }
    let commit : Json = {
      "commit": { "statusCheckRollup": { "contexts": contexts } },
    }
    let response : Json = {
      "data": {
        "repository": { "pullRequest": { "commits": { "nodes": [commit] } } },
      },
    }
    let r = invoke(
      ["pr", "checks", "8", "--json", "name,bucket", "--required"],
      replies=[ok(response)],
    )
    assert_eq(r.code, code)
    assert_true(@json.parse(r.text()) is [{ "name": "build", .. }])
    assert_true(r.body(0) is { "variables": { "number": 8, .. }, .. })
  }
}

///|
async test "ready mutation uses the actual node id" {
  let r = invoke(["pr", "ready", "https://github.com/owner/other/pull/8"], replies=[
    ok({ "number": 8, "title": "title", "node_id": "node8" }),
    ok({
      "data": {
        "markPullRequestReadyForReview": { "pullRequest": { "isDraft": false } },
      },
    }),
  ])
  assert_eq(r.code, 0)
  assert_true(r.requests[0].request.url.has_suffix("/owner/other/pulls/8"))
  assert_true(r.body(1) is { "variables": { "id": "node8", .. }, .. })
}
