///|
async test "codespace output selects documented fields and excludes relay credentials" {
  let space : Json = {
    "name": "demo",
    "owner": { "login": "dev" },
    "repository": { "full_name": "acme/widgets" },
    "machine": { "name": "small" },
    "git_status": { "ref": "main", "has_uncommitted_changes": true },
    "retention_period_minutes": 2880,
    "connection": { "secret": "hidden" },
  }
  let list = invoke(
    ["cs", "list", "--json", "name,owner,repository,machineName,gitStatus"],
    replies=[ok({ "codespaces": [space] })],
  )
  assert_eq(list.code, 0, msg=list.stderr)
  assert_true(
    @json.parse(list.text())
    is [
      {
        "name": "demo",
        "owner": "dev",
        "repository": "acme/widgets",
        "machineName": "small",
        "gitStatus": { "ref": "main", "hasUncommittedChanges": true, .. },
        ..
      },
    ],
  )
  let days = invoke(
    ["cs", "view", "-c", "demo", "--json", "retentionPeriodDays"],
    replies=[ok(space)],
  )
  assert_eq(@json.parse(days.text()), { "retentionPeriodDays": 2 })
  let view = invoke(["cs", "view", "-c", "demo", "--json", "connection"])
  assert_eq(view.code, 1)
  assert_true(view.requests.is_empty())
  assert_true(
    view.stderr.has_prefix(
      "Unknown JSON field: \"connection\"\nAvailable fields:\n",
    ),
  )
  assert_false((view.text() + view.stderr).contains("hidden"))
  let urls = []
  let code = invoke(["cs", "code", "-c", "demo"], browser=urls, replies=[
    ok(space),
  ])
  assert_eq(code.code, 0, msg=code.stderr)
  assert_eq(urls, [
    "vscode://github.codespaces/connect?name=demo&windowId=_blank",
  ])
}

///|
async test "codespace mutations respect scope, time units and unsaved files" {
  let create = invoke(
    [
      "cs", "create", "-R", "acme/widgets", "--idle-timeout", "2h", "-m", "small",
    ],
    replies=[
      ok({ "full_name": "acme/widgets", "id": 12, "default_branch": "main" }),
      ok({ "name": "demo" }),
    ],
  )
  assert_eq(create.code, 0, msg=create.stderr)
  assert_eq(create.text(), "demo\n")
  assert_true(
    create.body(1)
    is {
      "repository_id": 12,
      "ref": "main",
      "machine": "small",
      "idle_timeout_minutes": 120,
      ..
    },
  )
  let edit = invoke(["cs", "edit", "-c", "demo", "-d", "Docs"], replies=[ok({})])
  assert_eq(edit.code, 0, msg=edit.stderr)
  assert_eq(edit.requests[0].request.meth.to_string(), "PATCH")
  assert_true(edit.body(0) is { "display_name": "Docs", .. })
  let base = "https://api.github.com/orgs/acme/members/dev/codespaces"
  let stop = invoke(["cs", "stop", "-o", "acme", "-u", "dev", "-c", "demo"], replies=[
    ok({}),
  ])
  assert_eq(stop.code, 0, msg=stop.stderr)
  assert_eq(stop.requests[0].request.url, base + "/demo/stop")
  let row : Json = {
    "name": "demo",
    "git_status": {
      "has_uncommitted_changes": true,
      "has_unpushed_changes": false,
    },
  }
  let denied = invoke(["cs", "delete", "-c", "demo"], replies=[ok(row)])
  assert_eq(denied.code, 1)
  assert_true(denied.stderr.contains("unsaved"))
  let deleted = invoke(
    ["cs", "delete", "-o", "acme", "-u", "dev", "-c", "demo", "--force"],
    replies=[ok({ "codespaces": [row] }), ok(null)],
  )
  assert_eq(deleted.code, 0, msg=deleted.stderr)
  assert_true(deleted.requests[0].request.url.has_prefix(base + "?"))
  assert_eq(deleted.requests[1].request.meth.to_string(), "DELETE")
  assert_eq(deleted.requests[1].request.url, base + "/demo")
}

///|
async test "codespace ports restrict the management origin and the forwarded entries" {
  fn workspace(service : String) -> Json {
    {
      "connection": {
        "tunnelProperties": {
          "serviceUri": Json::string(service),
          "clusterId": "use",
          "tunnelId": "demo",
          "managePortsAccessToken": "port-token",
        },
      },
      "runtime_constraints": {
        "allowed_port_privacy_settings": ["private", "org"],
      },
    }
  }
  let space = workspace("https://global.rel.tunnels.api.visualstudio.com/")
  let args = ["cs", "ports", "-c", "demo", "--json", "visibility,sourcePort"]
  let result = invoke(args, replies=[
    ok(space),
    ok({
      "value": [
        { "portNumber": 16634, "labels": ["InternalPort"] },
        {
          "portNumber": 8080,
          "accessControl": { "entries": [{ "type": "Anonymous" }] },
        },
      ],
    }),
  ])
  assert_eq(result.code, 0, msg=result.stderr)
  assert_true(
    @json.parse(result.text())
    is [{ "sourcePort": 8080, "visibility": "public", .. }],
  )
  let req = result.requests[1].request
  assert_true(
    req.url.has_prefix(
      "https://use.rel.tunnels.api.visualstudio.com/tunnels/demo/ports?",
    ),
  )
  assert_eq(req.headers.get("Authorization"), Some("Tunnel port-token"))
  let reject = invoke(args, replies=[ok(workspace("https://example.org"))])
  assert_eq(reject.code, 1)
  assert_false(reject.stderr.contains("port-token"))
  let change = ["cs", "ports", "visibility", "-c", "demo"]
  let denied = invoke([..change, "8080:public"], replies=[ok(space)])
  assert_eq(denied.code, 1)
  let updated = invoke([..change, "8080:private"], replies=[ok(space), ok({})])
  assert_eq(updated.code, 0, msg=updated.stderr)
  assert_eq(updated.requests[1].request.headers.get("If-Match"), Some("*"))
  assert_true(
    updated.body(1)
    is { "accessControl": { "entries": [{ "isDeny": true, .. }], .. }, .. },
  )
}

///|
async test "agent tasks resolve a trusted endpoint and collapse sessions for the same PR" {
  let env = { "GH_REPO": "acme/widgets" }
  let config = {
    "hosts.yml": "github.com:\n  user: alice\n  users:\n    alice:\n      oauth_token: gho_fixture\n",
  }
  fn endpoint(origin : String) -> @testing.Canned {
    ok({
      "data": {
        "viewer": { "copilotEndpoints": { "api": Json::string(origin) } },
      },
    })
  }
  let api = "https://api.githubcopilot.com"
  let rejected = invoke(["agent-task", "list"], env~, config~, replies=[
    endpoint(api + ".example.org"),
  ])
  assert_eq(rejected.code, 1)
  assert_false(rejected.stderr.contains("gho_fixture"))
  let id = "00000000-0000-0000-0000-000000000001"
  let result = invoke(
    ["agent-task", "create", "Fix", "--base", "main"],
    env~,
    config~,
    replies=[
      endpoint(api),
      ok({
        "job_id": "j",
        "pull_request": { "number": 2 },
        "session_id": Json::string(id),
      }),
    ],
  )
  assert_eq(result.code, 0, msg=result.stderr)
  assert_eq(
    result.text(),
    "https://github.com/acme/widgets/pull/2/agent-sessions/" + id + "\n",
  )
  assert_eq(
    result.requests[1].request.url,
    api + "/agents/swe/v1/jobs/acme/widgets",
  )
  assert_true(
    result.body(1)
    is {
      "problem_statement": "Fix",
      "pull_request": { "base_ref": "refs/heads/main", .. },
      ..
    },
  )
  let row : Json = {
    "id": Json::string(id),
    "name": "Fix",
    "state": "completed",
    "resource_id": 2,
    "resource_global_id": "PR_2",
  }
  let list = invoke(
    ["agent-task", "list", "--json", "name,pullRequestNumber"],
    env~,
    config~,
    replies=[
      endpoint(api),
      ok({ "sessions": [row, row] }),
      ok({ "data": { "nodes": [{ "number": 2 }] } }),
    ],
  )
  assert_eq(list.code, 0, msg=list.stderr)
  assert_true(
    @json.parse(list.text()) is [{ "name": "Fix", "pullRequestNumber": 2, .. }],
  )
  let log = invoke(["agent-task", "view", id, "--log"], env~, config~, replies=[
    endpoint(api),
    ok(row),
    @testing.Canned::bytes(200, body=b"done\n"),
  ])
  assert_eq(log.code, 0, msg=log.stderr)
  assert_eq(log.text(), "done\n")
}

///|
async test "attestation downloads bind to the artifact digest and reject malformed evidence" {
  let files = { "artifact": b"abc" }
  let result = invoke(
    ["attestation", "download", "artifact", "-R", "acme/widgets"],
    files~,
    replies=[ok({ "attestations": [{ "bundle": { "wrong": "format" } }] })],
  )
  assert_eq(result.code, 0, msg=result.stderr)
  let digest = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
  assert_true(result.requests[0].request.url.contains(digest))
  let bundle = files.keys().find_first(k => k.has_suffix(".jsonl")).unwrap()
  assert_true(bundle.contains(digest))
  assert_eq(result.stderr, "")
  assert_eq(
    result.text(),
    "Wrote attestations to file \{bundle}.\nAny previous content has been overwritten\n\nThe trusted metadata is now available at \{bundle}\n",
  )
  files["roots"] = @utf8.encode(
    @json.parse(@sigstore.github_trusted_root_json()).stringify(),
  )
  let invalid = invoke(
    [
      "attestation", "verify", "artifact", "-R", "acme/widgets", "--bundle", bundle,
      "--custom-trusted-root", "roots",
    ],
    files~,
    env={},
  )
  assert_eq(invalid.code, 1)
  assert_true(invalid.stderr.contains("no verified attestation"))
  assert_true(invalid.requests.is_empty())
  let roots = invoke(["attestation", "trusted-root"], replies=[ok({})])
  assert_eq(roots.code, 1)
  assert_true(roots.stderr.contains("root digest mismatch"))
  assert_true(roots.text().is_empty())
  assert_false(roots.requests[0].request.headers.contains("Authorization"))
}

///|
async test "local skills retain nested files, skip hidden directories and preserve provenance" {
  let files = {
    "sample/SKILL.md": b"---\nname: sample\ndescription: Example\n---\nText\n",
    "sample/scripts/run": b"test",
    "sample/.git/config": b"private",
  }
  let install = invoke(
    [
      "skill", "install", "sample", "sample", "--from-local", "--dir", "installed",
    ],
    env={},
    files~,
  )
  assert_eq(install.code, 0, msg=install.stderr)
  assert_eq(files["installed/sample/scripts/run"], b"test")
  assert_false(files.contains("installed/sample/.git/config"))
  let list = invoke(
    [
      "skill", "list", "--dir", "installed", "--json", "skillName,sourceURL,scope",
    ],
    env={},
    files~,
  )
  assert_eq(list.code, 0, msg=list.stderr)
  assert_true(
    @json.parse(list.text())
    is [{ "skillName": "sample", "sourceURL": "sample", "scope": "custom", .. }],
  )
  let publish = invoke(
    ["skill", "publish", "sample", "--dry-run"],
    env={},
    files~,
  )
  assert_eq(publish.code, 0, msg=publish.stderr)
  files["sample/SKILL.md"] = b"---\nname: ../invalid\ndescription: Example\n---\nText\n"
  let rejected = invoke(
    [
      "skill", "install", "sample", "--all", "--from-local", "--dir", "installed",
    ],
    env={},
    files~,
  )
  assert_eq(rejected.code, 1)
}

///|
async test "extension and Copilot dispatch preserve opaque arguments without shell expansion" {
  let env = {
    "GH_TOKEN": "fixture",
    "HOME": "/home/dev",
    "XDG_DATA_HOME": "/data",
  }
  let programs = []
  let path = "/data/gh/extensions/gh-demo/gh-demo.mbtx"
  let files = Map([(path, b"")])
  for args in [["extension", "exec", "demo"], ["demo"]] {
    let r = invoke([..args, "--help", "a b"], env~, files~, programs~)
    assert_eq(r.code, 0, msg=r.stderr)
  }
  let copilot = invoke(["copilot", "--", "--version"], env~, programs~)
  assert_eq(copilot.code, 0, msg=copilot.stderr)
  assert_eq(programs, [
    ["moonx", path, "--help", "a b"],
    ["moonx", path, "--help", "a b"],
    ["copilot", "--version"],
  ])
  let answer = invoke(["preview", "prompter", "input"], input=b"Toast", env={})
  assert_eq(answer.code, 0, msg=answer.stderr)
  assert_true(answer.text().contains("You typed: Toast"))
}

///|
async test "skill preview, installation and update use the same immutable archive" {
  let files = Map([])
  let doc = b"---\nname: demo\ndescription: Sample\n---\nText\n"
  fn source(version : String, text : Bytes) -> Array[@testing.Canned] raise {
    let archive = @zip.Archive()
    archive.insert("widgets-ref/skills/demo/SKILL.md", doc)
    archive.insert("widgets-ref/skills/demo/notes", text)
    archive.insert("widgets-ref/skills/demo/../escape", b"ignored")
    [
      ok({ "sha": Json::string(version.repeat(40)) }),
      @testing.Canned::bytes(200, body=@zip.write(archive)),
    ]
  }
  let tag = ok({ "tag_name": "v1" })
  let old = source("a", b"first")
  let preview = invoke(
    argv("skill preview acme/widgets demo"),
    files~,
    replies=[tag, ..old],
  )
  assert_eq(preview.code, 0, msg=preview.stderr)
  assert_true(preview.text().contains("first"))
  assert_true(files.is_empty())
  let install = invoke(
    argv("skill install acme/widgets demo --dir dest"),
    files~,
    replies=[tag, ..old],
  )
  assert_eq(install.code, 0, msg=install.stderr)
  assert_true(
    install.requests[2].request.url.has_suffix("/zipball/" + "a".repeat(40)),
  )
  assert_eq(files.length(), 2)
  let key = "dest/demo/notes"
  assert_eq(files[key], b"first")
  let newer = [ok({ "tag_name": "v2" }), ..source("b", b"second"), ..old]
  let args = argv("skill update demo --dir dest")
  files[key] = b"edited"
  let denied = invoke(args, files~, replies=newer)
  assert_eq(denied.code, 1)
  assert_true(denied.stderr.contains("local changes"))
  assert_eq(files[key], b"edited")
  files[key] = b"first"
  let unconfirmed = invoke(args, files~, replies=newer)
  assert_eq(unconfirmed.code, 1)
  assert_true(unconfirmed.stderr.contains("--all"))
  assert_eq(files[key], b"first")
  let update = invoke([..args, "--all"], files~, replies=newer)
  assert_eq(update.code, 0, msg=update.stderr)
  assert_eq(files[key], b"second")
}

///|
async test "skill search groups namespaced results without refetching repository metadata" {
  let first : Json = {
    "path": "skills/demo/SKILL.md",
    "repository": { "full_name": "acme/widgets" },
  }
  let second : Json = {
    "path": "plugins/tools/skills/demo/SKILL.md",
    "repository": { "full_name": "acme/widgets" },
  }
  let doc = @testing.Canned::bytes(
    200,
    body=b"---\nname: demo\ndescription: Sample\n---\nText\n",
  )
  let r = invoke(
    argv("skill search demo --owner acme --json skillName,namespace,stars"),
    replies=[
      ok({ "items": [first, first, second] }),
      ok({ "full_name": "acme/widgets", "stargazers_count": 12 }),
      doc,
      doc,
    ],
  )
  assert_eq(r.code, 0, msg=r.stderr)
  assert_eq(@json.parse(r.text()), [
    { "skillName": "demo", "namespace": "", "stars": 12 },
    { "skillName": "demo", "namespace": "tools", "stars": 12 },
  ])
}

///|
async test "extension search, browse and upgrades separate local state from repository metadata" {
  let env = {
    "GH_TOKEN": "fixture",
    "HOME": "/home/dev",
    "XDG_DATA_HOME": "/data",
  }
  let files = { "/data/gh/extensions/gh-demo/gh-demo": b"" }
  let row : Json = {
    "name": "gh-demo",
    "full_name": "acme/gh-demo",
    "description": "Demo",
  }
  let results = ok({ "items": [row] })
  let search = invoke(
    argv("extension search demo --json fullName"),
    env~,
    files~,
    replies=[results],
  )
  assert_eq(search.code, 0, msg=search.stderr)
  assert_eq(@json.parse(search.text()), [{ "fullName": "acme/gh-demo" }])
  let browse = invoke(argv("extension browse"), env~, files~, replies=[results])
  assert_eq(browse.code, 0, msg=browse.stderr)
  assert_true(browse.text().contains("installed"))
  let git = []
  let upgrade = invoke(
    argv("extension upgrade demo --dry-run"),
    env~,
    files~,
    git~,
  )
  assert_eq(upgrade.code, 0, msg=upgrade.stderr)
  assert_eq(git, [["-C", "/data/gh/extensions/gh-demo", "fetch", "--dry-run"]])
}

///|
async test "JSON field validation precedes data access, but follows the authentication check" {
  let args = ["issue", "view", "123", "--json", "number,missing"]
  let signed_out = invoke(args, env={})
  assert_eq(signed_out.code, 4)
  let result = invoke(args)
  assert_eq(result.code, 1)
  assert_true(
    result.stderr.has_prefix(
      "Unknown JSON field: \"missing\"\nAvailable fields:\n",
    ),
  )
  assert_true(result.requests.is_empty())
  let row = ok({ "number": 123, "title": "Title", "state": "open" })
  let filtered = invoke(
    [
      "issue", "view", "123", "--json", "title", "--template", "ignore", "--jq",
      ".title",
    ],
    replies=[row],
  )
  assert_eq(filtered.code, 0, msg=filtered.stderr)
  assert_eq(filtered.text(), "Title\n")
}

///|
async test "download accepts escaped file URLs and SHA-512 without writing an empty bundle" {
  let path = if @async.platform is Windows { "a b" } else { "/a b" }
  let files = Map([(path, b"abc")])
  let result = invoke(
    argv("attestation download file:///a%20b -R acme/widgets -d sha512"),
    files~,
    replies=[ok({ "attestations": [] })],
  )
  assert_eq(result.code, 0, msg=result.stderr)
  assert_true(
    result.requests[0].request.url.contains(
      "/attestations/sha512:ddaf35a193617abacc417349ae204131",
    ),
  )
  assert_eq(result.text(), "No attestations found for file:///a%20b\n")
  assert_eq(files.length(), 1)
}
