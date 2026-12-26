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
async test "run view --exit-status only signals failure outside JSON export" {
  let r = invoke(
    ["run", "view", "50938668647", "--json", "conclusion", "--exit-status"],
    replies=[ok({ "status": "completed", "conclusion": "failure" })],
  )
  assert_eq(r.code, 0)
  assert_eq(r.stderr, "")
  assert_true(@json.parse(r.text()) == { "conclusion": "failure" })
  let plain = invoke(argv("run view 7 --exit-status"), replies=[
    ok({ "status": "completed", "conclusion": "failure" }),
    ok({ "jobs": [] }),
  ])
  assert_eq(plain.code, 1)
  assert_eq(plain.stderr, "")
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
    {
      "ref": "fix/ci",
      "inputs": { "deploy": "false", "count": "2" },
      "return_run_details": true,
    },
  )
  let retry = invoke(["run", "rerun", "50938668647", "--failed", "-d"], replies=[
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
    assert_eq(r.code, 0)
    let plain = invoke(argv("pr checks 8 --required"), replies=[ok(response)])
    assert_eq(plain.code, code, msg=plain.stderr)
    assert_true(@json.parse(r.text()) is [{ "name": "build", .. }])
    assert_true(r.body(0) is { "variables": { "number": 8, .. }, .. })
  }
}

///|
async test "an unstarted rerun keeps a previously passing check pending" {
  let previous : Json = {
    "__typename": "CheckRun",
    "name": "ci",
    "startedAt": "2026-01-01T00:00:01Z",
    "status": "COMPLETED",
    "conclusion": "SUCCESS",
  }
  let queued : Json = {
    "__typename": "CheckRun",
    "name": "ci",
    "startedAt": null,
    "status": "QUEUED",
    "conclusion": null,
  }
  for nodes in [[previous, queued], [queued, previous]] {
    let contexts : Json = {
      "nodes": Json::array(nodes),
      "pageInfo": { "hasNextPage": false },
    }
    let commit : Json = {
      "commit": { "statusCheckRollup": { "contexts": contexts } },
    }
    let data = graph({
      "repository": { "pullRequest": { "commits": { "nodes": [commit] } } },
    })
    let r = invoke(argv("pr checks 1"), replies=[data])
    assert_eq(r.code, 8, msg=r.text())
    let json = invoke(argv("pr checks 1 --json state"), replies=[data])
    assert_true(@json.parse(json.text()) == [{ "state": "QUEUED" }])
  }
}

///|
async test "checks select latest run per event before applying the required filter" {
  let data = graph({
    "repository": {
      "pullRequest": {
        "headRefName": "topic",
        "commits": {
          "nodes": [
            {
              "commit": {
                "statusCheckRollup": {
                  "contexts": {
                    "pageInfo": { "hasNextPage": false },
                    "nodes": [
                      {
                        "__typename": "CheckRun",
                        "name": "ci",
                        "startedAt": "2026-01-01T00:00:01Z",
                        "status": "COMPLETED",
                        "conclusion": "FAILURE",
                        "isRequired": true,
                      },
                      {
                        "__typename": "CheckRun",
                        "name": "ci",
                        "startedAt": "2026-01-01T00:00:03Z",
                        "status": "COMPLETED",
                        "conclusion": "SUCCESS",
                        "isRequired": false,
                      },
                      {
                        "__typename": "CheckRun",
                        "name": "ci",
                        "startedAt": "2026-01-01T00:00:02Z",
                        "status": "COMPLETED",
                        "conclusion": "NEUTRAL",
                        "isRequired": false,
                        "checkSuite": { "workflowRun": { "event": "push" } },
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
    },
  })
  let r = invoke(argv("pr checks 1 --json bucket"), replies=[data])
  assert_true(
    @json.parse(r.text()) == [{ "bucket": "pass" }, { "bucket": "skipping" }],
  )
  let required = invoke(argv("pr checks 1 --required"), replies=[data])
  assert_eq(required.code, 1)
  assert_eq(
    required.stderr,
    "no required checks reported on the 'topic' branch\n",
  )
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
  assert_eq(
    r.stderr,
    "✓ Pull request owner/other#8 is marked as \"ready for review\"\n",
  )
  assert_true(r.body(1) is { "variables": { "id": "node8", .. }, .. })
}

///|
async test "run list uses the workflow's current name and measures from start to completion" {
  let r = invoke(["run", "ls", "--all", "--status", "failure", "-L", "1"], replies=[
    ok({
      "workflow_runs": [
        {
          "id": 50955985801,
          "workflow_id": 17,
          "status": "completed",
          "conclusion": "failure",
          "display_title": "Build",
          "name": "old",
          "head_branch": "main",
          "event": "push",
          "created_at": "2026-12-20T11:00:00Z",
          "run_started_at": "2026-12-20T11:00:24Z",
          "updated_at": "2026-12-20T12:00:25Z",
        },
      ],
    }),
    ok({
      "workflows": [{ "id": 17, "name": "CI", "state": "disabled_manually" }],
    }),
  ])
  assert_eq(r.code, 0)
  assert_eq(
    r.text(),
    "completed\tfailure\tBuild\tCI\tmain\tpush\t50955985801\t1h0m1s\t2026-12-20T11:00:24Z\n",
  )
}

///|
async test "workflow limits count disabled workflows before filtering" {
  let result = invoke(["workflow", "list", "-L", "2", "--json", "id"], replies=[
    page(
      {
        "workflows": [
          { "id": 5, "state": "disabled_manually" },
          { "id": 6, "state": "active" },
        ],
      },
      "https://api.github.com/repos/acme/widgets/actions/workflows?page=2",
    ),
  ])
  assert_true(@json.parse(result.text()) == [{ "id": 6 }])
}

///|
async test "job retries and forced cancellation target different Actions resources" {
  let job = invoke(["run", "rerun", "--job", "50955985801", "--debug"], replies=[
    ok({}),
  ])
  assert_true(
    job.requests[0].request.url.has_suffix("/actions/jobs/50955985801/rerun"),
  )
  assert_true(job.body(0) == { "enable_debug_logging": true })
  let cancel = invoke(["run", "cancel", "12", "--force"], replies=[ok({})])
  assert_true(
    cancel.requests[0].request.url.has_suffix("/actions/runs/12/force-cancel"),
  )
}

///|
async test "deleting all caches requires an explicit target and observes the empty policy" {
  for
    args in [
      ["cache", "delete", "1", "--all"],
      ["cache", "delete", "--succeed-on-no-caches"],
      ["cache", "delete"],
    ] {
    assert_eq(invoke(args).code, 1)
  }
  let empty = ok({ "actions_caches": [] })
  assert_eq(invoke(["cache", "delete", "-a"], replies=[empty]).code, 1)
  assert_eq(
    invoke(["cache", "delete", "-a", "--succeed-on-no-caches"], replies=[empty]).code,
    0,
  )
  let r = invoke(["cache", "delete", "--all"], replies=[
    ok({ "actions_caches": [{ "id": 77 }] }),
    ok({}),
  ])
  assert_true(r.requests[1].request.url.has_suffix("/actions/caches/77"))
}

///|
async test "dispatch reports the run URL and a denied deletion reports its REST endpoint" {
  let url = "https://github.com/acme/widgets/actions/runs/417"
  let run = invoke(["workflow", "run", "ci.yml", "--ref", "main"], replies=[
    ok({ "html_url": Json::string(url) }),
  ])
  assert_eq(run.code, 0, msg=run.stderr)
  assert_eq(run.text(), url + "\n")
  let denied = invoke(["run", "delete", "417"], replies=[
    @testing.Canned::bytes(403, body=b"{\"message\":\"Forbidden\"}"),
  ])
  assert_eq(denied.code, 1)
  assert_eq(
    denied.stderr,
    "HTTP 403: Forbidden (https://api.github.com/repos/acme/widgets/actions/runs/417)\n",
  )
}

///|
async test "run rerun checks credentials before requiring a job or run" {
  let args = ["run", "rerun", "-d"]
  let signed_out = invoke(args, env={ "GH_REPO": "acme/widgets" })
  assert_eq(signed_out.code, 4)
  let signed_in = invoke(args)
  assert_eq(signed_in.code, 1)
  assert_true(
    signed_in.stderr.has_prefix(
      "`<run-id>` or `--job` required when not running interactively\n\nUsage:  gh run rerun",
    ),
  )
  assert_true(signed_in.requests.is_empty())
}
