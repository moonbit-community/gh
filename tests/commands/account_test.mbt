///|
async test "token login validates the token before save and supports switching and revocation" {
  let config = Map([])
  let env = Map([])
  let args = ["auth", "login", "--with-token", "--insecure-storage"]
  let denied = invoke(args, env~, config~, input=b"bad", replies=[
    @testing.Canned::bytes(401),
  ])
  assert_eq(denied.code, 1)
  assert_true(config.is_empty())
  for (login, token) in [("alice", "first"), ("bob", "second")] {
    let result = invoke(args, env~, config~, input=@utf8.encode(token + "\n"), replies=[
      ok({ "login": Json::string(login) }),
    ])
    assert_eq(result.code, 0)
    assert_eq(result.text(), "")
    assert_false(result.stderr.contains(token))
  }
  assert_eq(invoke(["auth", "token"], env~, config~).text(), "second\n")
  let all = invoke(["auth", "status", "--json", "hosts"], env~, config~, replies=[
    ok({ "login": "bob" }),
    ok({ "login": "alice" }),
  ])
  assert_eq(all.code, 0)
  assert_true(
    @json.parse(all.text())
    is {
      "hosts": {
        "github.com": [
          { "active": true, "login": "bob", .. },
          { "active": false, "login": "alice", .. },
        ],
        ..
      },
      ..
    },
  )
  assert_false(all.text().contains("first"))
  assert_false(all.text().contains("second"))
  let active = invoke(
    ["auth", "status", "-a", "--json", "hosts", "--template", "{{.hosts}}"],
    env~,
    config~,
    replies=[ok({ "login": "bob" })],
  )
  assert_eq(active.code, 0)
  assert_eq(active.requests.length(), 1)
  assert_eq(
    invoke(["auth", "switch", "--user", "alice"], env~, config~).code,
    0,
  )
  assert_eq(invoke(["auth", "token"], env~, config~).text(), "first\n")
  assert_eq(invoke(["auth", "logout", "-u", "bob"], env~, config~).code, 0)
  assert_eq(invoke(["auth", "token", "--anonymous"], env~, config~).code, 1)
  assert_false(config["hosts.yml"].contains("second"))
}

///|
async test "device OAuth checks the verification host and waits for authorization" {
  let config = Map([])
  let env = { "GH_OAUTH_CLIENT_ID": "fixture-app" }
  let browser = []
  let args = ["auth", "login", "--web", "--insecure-storage", "-s", "workflow"]
  let response = fn(host) {
    ok({
      "user_code": "ONE-TIME",
      "verification_uri": Json::string("https://" + host + "/login/device"),
      "device_code": "device-fixture",
      "interval": 1,
      "expires_in": 12,
    })
  }
  assert_eq(
    invoke(args, env~, config~, browser~, replies=[response("elsewhere.test")]).code,
    1,
  )
  assert_true(browser.is_empty())
  let r = invoke(args, env~, config~, browser~, replies=[
    response("github.com"),
    ok({ "access_token": "new-token" }),
    ok({ "login": "alice" }),
  ])
  assert_eq(r.code, 0)
  assert_eq(browser[0], "https://github.com/login/device")
  assert_eq(r.requests[0].request.url, "https://github.com/login/device/code")
  assert_false(r.requests[1].request.headers.contains("Authorization"))
  assert_true(
    r.requests[2].request.headers.get("Authorization") ==
    Some("Bearer new-token"),
  )
  assert_false(r.stderr.contains("device-fixture"))
  assert_false(r.stderr.contains("new-token"))
  let refresh = invoke(
    [
      "auth", "refresh", "--hostname", "github.com", "--insecure-storage", "--remove-scopes",
      "workflow", "--scopes", "project",
    ],
    env~,
    config~,
    browser~,
    replies=[
      @testing.Canned::bytes(
        200,
        headers=@http.Headers::of([("X-OAuth-Scopes", "workflow, read:user")]),
      ),
      response("github.com"),
      ok({ "access_token": "refreshed-token" }),
      ok({ "login": "alice" }),
    ],
  )
  assert_eq(refresh.code, 0, msg=refresh.stderr)
  let scopes = @utf8.decode(refresh.requests[1].body.unwrap())
  assert_true(
    scopes.contains("project") &&
    scopes.contains("read") &&
    !scopes.contains("workflow"),
  )
  assert_true(config["hosts.yml"].contains("refreshed-token"))
  assert_false(refresh.stderr.contains("refreshed-token"))
}

///|
async test "git helper is scoped to the requested HTTPS host" {
  let git = []
  let setup = invoke(["auth", "setup-git", "--hostname", "github.com"], git~)
  assert_eq(setup.code, 0)
  assert_eq(git.last().unwrap()[3], "credential.https://github.com.helper")
  assert_false(git.last().unwrap()[4].contains("fixture-token"))
  let args = ["auth", "git-credential", "--hostname", "github.com", "get"]
  let denied = invoke(args, input=b"protocol=https\nhost=other.example\n\n")
  assert_eq(denied.text(), "")
  let r = invoke(args, input=b"protocol=https\nhost=github.com\n\n")
  assert_eq(r.text(), "username=x-access-token\npassword=fixture-token\n\n")
}

///|
async test "alias import validates the whole file before committing" {
  let config = Map([])
  let args = ["alias", "import", "-"]
  assert_eq(invoke(args, config~, input=b"bad: [1]\n").code, 1)
  assert_true(config.is_empty())
  assert_eq(invoke(args, config~, input=b"bugs: issue list -l bug\n").code, 0)
  let r = invoke(["bugs", "--json", "title"], config~, replies=[
    ok({ "items": [{ "title": "hello" }] }),
  ])
  assert_eq(r.text(), "[{\"title\":\"hello\"}]\n")
  let old = config["config.yml"]
  assert_eq(
    invoke(args, config~, input=b"new: pr view\nbugs: issue list\n").code,
    1,
  )
  assert_eq(config["config.yml"], old)
}

///|
async test "HTTP cache is account-bound and verbose messages omit credentials and query" {
  let cache = Map([])
  let args = ["api", "user?filter=private", "--cache", "5m", "--verbose"]
  let first = invoke(args, cache~, replies=[ok({ "login": "alice" })])
  assert_eq(first.code, 0)
  assert_false(first.stderr.contains("private"))
  assert_false(first.stderr.contains("fixture-token"))
  let hit = invoke(args, cache~)
  assert_true(@json.parse(hit.text()) == { "login": "alice" })
  assert_true(hit.requests.is_empty())
  let second = invoke(args, cache~, env={ "GH_TOKEN": "different" }, replies=[
    ok({ "login": "bob" }),
  ])
  assert_true(@json.parse(second.text()) == { "login": "bob" })
  assert_eq(cache.length(), 2)
  assert_eq(invoke(["config", "clear-cache"], cache~).code, 0)
  assert_true(cache.is_empty())
}

///|
async test "secret set encrypts locally and no-store performs only the public key lookup" {
  let args = ["secret", "set", "CI_SECRET", "-e", "test"]
  let key = ok({
    "key_id": "fixture-id",
    "key": "CQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
  })
  let r = invoke(args, input=b"fixture-secret\n", replies=[
    key,
    @testing.Canned::bytes(204),
  ])
  assert_eq(r.code, 0)
  assert_eq(
    r.requests[1].request.url,
    "https://api.github.com/repos/acme/widgets/environments/test/secrets/CI_SECRET",
  )
  assert_true(
    r.body(1) is { "key_id": "fixture-id", "encrypted_value": String(_), .. },
  )
  assert_false(r.body(1).stringify().contains("fixture-secret"))
  let dry = invoke([..args, "--no-store"], input=b"fixture-secret", replies=[
    key,
  ])
  assert_eq(dry.code, 0)
  assert_eq(dry.requests.length(), 1)
  assert_false(dry.text().contains("fixture-secret"))
}

///|
async test "auth status short host flag fetches scopes and keeps tokens masked" {
  let r = invoke(
    ["auth", "status", "-h", "github.com"],
    env={ "GH_TOKEN": "ghp_fixture" },
    replies=[
      @testing.Canned::bytes(
        200,
        body=b"{\"login\":\"octocat\"}",
        headers=@http.Headers::of([("X-OAuth-Scopes", "repo, read:org")]),
      ),
    ],
  )
  assert_eq(r.code, 0)
  assert_true(r.text().contains("Token scopes: 'repo', 'read:org'"))
  assert_true(r.text().contains("ghp_*******"))
  assert_false(r.text().contains("fixture"))
}

///|
async test "host config overrides do not change the default editor or other aliases" {
  let config = Map([])
  let env : Map[String, String] = Map([])
  assert_eq(invoke(["config", "set", "editor", "vi"], env~, config~).code, 0)
  assert_eq(
    invoke(
      ["config", "set", "editor", "nano", "-h", "example.com"],
      env~,
      config~,
    ).code,
    0,
  )
  assert_eq(
    invoke(["config", "get", "editor", "-h", "example.com"], env~, config~).text(),
    "nano\n",
  )
  assert_eq(invoke(["config", "get", "editor"], env~, config~).text(), "vi\n")
  assert_eq(invoke(["alias", "set", "prs", "pr list"], env~, config~).code, 0)
  assert_eq(invoke(["prs"], env~, config~).code, 4)
  assert_true(
    invoke(["co", "--help"], env~, config~).text().contains("--detach"),
  )
  assert_eq(invoke(["alias", "delete", "--all"], env~, config~).code, 0)
  assert_eq(invoke(["co", "--help"], env~, config~).code, 1)
}
