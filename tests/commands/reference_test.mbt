///|
let gpg_keys : Json = [{ "id": 7, "key_id": "ABC123" }]

///|
/// gh uses plain HTTP for github.localhost. The loopback proxy only returns
/// synthetic data. It never connects to a destination in the request.
async fn reference_request(
  binary : String,
  args : Array[String],
  verb : String,
  path : String,
  data : Json,
  expected : String,
) -> Bytes {
  let work = @fs.realpath(@fs.tmpdir(prefix="gh-reference"))
  defer @fs.remove(work, recursive=true)
  let server = @server.Server(@socket.Addr::parse("127.0.0.1:0"))
  defer server.close()
  let base = "http://127.0.0.1:\{server.local_addr().port}"
  let env = {
    "HOME": work,
    "GH_CONFIG_DIR": work + "/config",
    "GH_CACHE_DIR": work + "/cache",
    "GH_PROMPT_DISABLED": "1",
    "GH_NO_UPDATE_NOTIFIER": "1",
    "GH_TOKEN": "fixture",
    "GH_ENTERPRISE_TOKEN": "fixture",
    "GH_HOST": "github.localhost",
    "GH_REPO": "github.localhost/acme/widgets",
    "HTTP_PROXY": base,
    "HTTPS_PROXY": base,
    "PATH": @env.get_env_var("PATH").unwrap_or(""),
  }
  let writes = []
  let bodies = []
  @async.with_timeout(10000, () => {
    @async.with_task_group(group => {
      group.spawn_bg(
        () => {
          server.run_forever((req, conn) => {
            let url = req.path
              .strip_prefix("http://api.github.localhost")
              .unwrap_or(req.path[:])
            let endpoint = url.before("?").unwrap_or(url).to_owned()
            let payload = conn.read_all()
            let content : Json = if path == endpoint + "/jobs" {
              {
                "id": 7,
                "workflow_id": 8,
                "jobs_url": Json::string("http://api.github.localhost" + path),
              }
            } else if endpoint.contains("/workflows/") &&
              path.contains("/actions/runs/") {
              { "id": 8, "name": "CI", "state": "active" }
            } else if req.meth is Get && verb != "GET" {
              if endpoint == "/user/gpg_keys" {
                gpg_keys
              } else if endpoint.has_prefix("/gists/") {
                { "id": "abc123", "files": {} }
              } else if endpoint.contains("/workflows/") {
                { "id": 8, "name": "CI", "state": "active" }
              } else {
                { "id": 7, "workflow_id": 8, "key_prefix": "EX-" }
              }
            } else {
              writes.push((req.meth.to_string(), endpoint))
              bodies.push(payload)
              data
            }
            conn.send_response(200, "OK", extra_headers={
              "Content-Type": "application/json",
            })
            conn.write(@utf8.encode(content.stringify()))
            conn.end_response()
          })
        },
        no_wait=true,
      )
      let r = @process.run(
        binary,
        args,
        cwd=work,
        inherit_env=false,
        extra_env=env,
        stdin=Empty,
        stdout=Collect,
        stderr=Collect,
        accepted_exit_code=_ => true,
      )
      assert_eq(r.exit_code, 0, msg=args.join(" ") + " " + r.stderr_text())
      assert_eq(r.stdout_text(), expected, msg=args.join(" "))
      assert_eq(r.stderr_text(), "")
      assert_true(
        writes == [(verb, path)],
        msg=args.join(" ") + " " + writes.map(p => p.0 + " " + p.1).join(","),
      )
    })
  })
  bodies[0]
}

///|
async test "watchers is a count object in both clients" {
  let args = argv(
    "repo view acme/widgets --json watchers --jq .watchers.totalCount",
  )
  let data : Json = {
    "data": { "repository": { "watchers": { "totalCount": 11 } } },
  }
  let r = invoke(args, replies=[ok(data)])
  assert_eq(r.code, 0, msg=r.stderr)
  assert_eq(r.text(), "11\n")
  assert_true(
    r.body(0) is { "query": String(query), .. } &&
    query.contains("watchers{totalCount}"),
  )
  if @env.get_env_var("GH_REFERENCE") is Some(binary) {
    ignore(reference_request(binary, args, "POST", "/graphql", data, r.text()))
  }
}

///|
async test "a step timestamp survives export and jq in both clients" {
  let args = argv("run view 7 --json jobs --jq .jobs[0].steps[0].startedAt")
  let jobs : Json = {
    "jobs": [
      {
        "id": 8,
        "name": "build",
        "steps": [{ "number": 1, "started_at": "2026-10-10T03:09:27Z" }],
      },
    ],
  }
  let r = invoke(args, replies=[ok({ "id": 7 }), ok(jobs)])
  assert_eq(r.code, 0, msg=r.stderr)
  assert_eq(r.text(), "2026-10-10T03:09:27Z\n")
  if @env.get_env_var("GH_REFERENCE") is Some(binary) {
    ignore(
      reference_request(
        binary,
        args,
        "GET",
        "/repos/acme/widgets/actions/runs/7/jobs",
        jobs,
        r.text(),
      ),
    )
  }
}

///|
async test "REST resource commands agree with GitHub CLI on the requested target and piped output" {
  let repo = "/repos/acme/widgets"
  for
    (line, verb, path, data, output) in [
      (
        "run view 7 --json conclusion --exit-status",
        "GET",
        repo + "/actions/runs/7",
        (
          {
            "id": 7,
            "workflow_id": 8,
            "status": "completed",
            "conclusion": "failure",
          } : Json),
        "{\"conclusion\":\"failure\"}\n",
      ),
      (
        "variable get SAMPLE",
        "GET",
        repo + "/actions/variables/SAMPLE",
        ({ "name": "SAMPLE", "value": "ok" } : Json),
        "ok\n",
      ),
      (
        "variable delete SAMPLE",
        "DELETE",
        repo + "/actions/variables/SAMPLE",
        Json::null(),
        "",
      ),
      (
        "secret delete SAMPLE",
        "DELETE",
        repo + "/actions/secrets/SAMPLE",
        Json::null(),
        "",
      ),
      (
        "secret delete SAMPLE --app dependabot",
        "DELETE",
        repo + "/dependabot/secrets/SAMPLE",
        Json::null(),
        "",
      ),
      ("repo deploy-key delete 7", "DELETE", repo + "/keys/7", Json::null(), ""),
      (
        "repo autolink delete 7 --yes",
        "DELETE",
        repo + "/autolinks/7",
        Json::null(),
        "",
      ),
      (
        "workflow disable 8",
        "PUT",
        repo + "/actions/workflows/8/disable",
        Json::null(),
        "",
      ),
      (
        "workflow enable 8",
        "PUT",
        repo + "/actions/workflows/8/enable",
        Json::null(),
        "",
      ),
      (
        "run delete 7",
        "DELETE",
        repo + "/actions/runs/7",
        Json::null(),
        "✓ Request to delete workflow run submitted.\n",
      ),
      (
        "run cancel 7",
        "POST",
        repo + "/actions/runs/7/cancel",
        Json::null(),
        "✓ Request to cancel workflow 7 submitted.\n",
      ),
      (
        "run cancel 7 --force",
        "POST",
        repo + "/actions/runs/7/force-cancel",
        Json::null(),
        "✓ Request to force cancel workflow 7 submitted.\n",
      ),
      (
        "run rerun 7 --failed",
        "POST",
        repo + "/actions/runs/7/rerun-failed-jobs",
        Json::null(),
        "",
      ),
      ("run rerun 7 --debug", "POST", repo + "/actions/runs/7/rerun", null, ""),
      ("run rerun --job 7", "POST", repo + "/actions/jobs/7/rerun", null, ""),
      ("gist delete abc123 --yes", "DELETE", "/gists/abc123", {}, ""),
      ("label delete bug --yes", "DELETE", repo + "/labels/bug", {}, ""),
      ("label edit bug -n defect", "PATCH", repo + "/labels/bug", {}, ""),
      (
        "repo autolink create T- https://example.org/<num>",
        "POST",
        repo + "/autolinks",
        { "id": 7 },
        "✓ Created repository autolink 7 on acme/widgets\n",
      ),
      ("ssh-key delete 7 --yes", "DELETE", "/user/keys/7", {}, ""),
      ("gpg-key delete ABC123 --yes", "DELETE", "/user/gpg_keys/7", {}, ""),
      (
        "repo delete acme/widgets --yes",
        "DELETE",
        "/repos/acme/widgets",
        {},
        "",
      ),
      (
        "variable list --json name,value",
        "GET",
        repo + "/actions/variables",
        { "total_count": 1, "variables": [{ "name": "SAMPLE", "value": "ok" }] },
        "[{\"name\":\"SAMPLE\",\"value\":\"ok\"}]\n",
      ),
      (
        "repo autolink list --json id,keyPrefix",
        "GET",
        repo + "/autolinks",
        [{ "id": 7, "key_prefix": "EX-" }],
        "[{\"id\":7,\"keyPrefix\":\"EX-\"}]\n",
      ),
      (
        "repo autolink view 7 --json id,keyPrefix",
        "GET",
        repo + "/autolinks/7",
        { "id": 7, "key_prefix": "EX-" },
        "{\"id\":7,\"keyPrefix\":\"EX-\"}\n",
      ),
      (
        "repo deploy-key list --json id,title",
        "GET",
        repo + "/keys",
        [
          {
            "id": 7,
            "key": "ssh-ed25519 example",
            "title": "build",
            "created_at": "2025-01-01T00:00:00Z",
            "read_only": true,
          },
        ],
        "[{\"id\":7,\"key\":\"ssh-ed25519 example\",\"title\":\"build\",\"created_at\":\"2025-01-01T00:00:00Z\",\"read_only\":true}]\n",
      ),
    ] {
    let args = argv(line)
    let result = invoke(
      args,
      replies=if args[0] == "gpg-key" {
        [ok(gpg_keys), ok(data)]
      } else {
        [ok(data)]
      },
    )
    assert_eq(result.code, 0, msg=line + " " + result.stderr)
    assert_eq(result.stderr, "")
    assert_eq(result.text(), output, msg=line)
    let req = result.requests.last().unwrap().request
    if @env.get_env_var("GH_REFERENCE") is Some(binary) {
      let payload = reference_request(binary, args, verb, path, data, output)
      if payload.is_empty() {
        assert_true(
          result.requests.last().unwrap().body.unwrap_or(b"").is_empty(),
          msg=line,
        )
      } else {
        assert_eq(
          result.body(result.requests.length() - 1),
          @json.parse(@utf8.decode(payload)),
          msg=line,
        )
      }
    }
    assert_eq(req.meth.to_string(), verb)
    assert_eq(
      req.url.split("?").next().unwrap().to_owned(),
      "https://api.github.com" + path,
    )
  }
}
