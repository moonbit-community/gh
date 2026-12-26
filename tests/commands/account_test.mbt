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
  assert_true(browser.is_empty())
  assert_true(r.stderr.contains("https://github.com/login/device"))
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
      "workflow,repo", "--scopes", "project,workflow",
    ],
    env={},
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
  assert_true(scopes.contains("fixture-app"))
  assert_true(
    scopes.contains("project") &&
    scopes.contains("repo") &&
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
  let prompts = []
  let interactive = invoke(
    args,
    terminal=true,
    on_secret=prompt => {
      prompts.push(prompt)
      Some("fixture-secret")
    },
    replies=[key, @testing.Canned::bytes(204)],
  )
  assert_eq(interactive.code, 0, msg=interactive.stderr)
  assert_eq(prompts.length(), 1)
  assert_false(
    (interactive.text() + interactive.stderr + interactive.body(1).stringify()).contains(
      "fixture-secret",
    ),
  )
  let cancelled = invoke(args, terminal=true, on_secret=_ => None)
  assert_eq(cancelled.code, 2)
  assert_true(cancelled.requests.is_empty())
  let unavailable = invoke(args, terminal=true, input=b"must not fall back", on_secret=_ => {
    raise Failure("hidden input unavailable")
  })
  assert_eq(unavailable.code, 1)
  assert_true(unavailable.requests.is_empty())
  assert_false(unavailable.stderr.contains("must not fall back"))
  let disabled = invoke(args, terminal=true, env={
    "GH_TOKEN": "fixture",
    "GH_REPO": "acme/widgets",
    "GH_PROMPT_DISABLED": "1",
  })
  assert_eq(disabled.code, 1)
  assert_true(disabled.requests.is_empty())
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

///|
async test "device failures never persist partial credentials or disclose the response" {
  let env = { "GH_OAUTH_CLIENT_ID": "test" }
  let config = Map([])
  let args = ["auth", "login", "--insecure-storage"]
  let device : Json = {
    "user_code": "ABC-123",
    "device_code": "device-secret",
    "verification_uri": "https://github.com/login/device",
    "interval": 1,
    "expires_in": 15,
  }
  for
    (reason, diagnostic) in [
      ("access_denied", "denied"),
      ("expired_token", "expired"),
      ("bad_code", "failed"),
    ] {
    let result = invoke(args, env~, config~, replies=[
      ok(device),
      ok({
        "error": Json::string(reason),
        "error_description": "device-secret",
        "access_token": "hidden",
      }),
    ])
    assert_eq(result.code, 1)
    assert_true(result.stderr.contains(diagnostic))
    assert_false(
      result.stderr.contains("device-secret") ||
      result.stderr.contains("hidden"),
    )
    assert_true(config.is_empty())
  }
  let expires = invoke(args, env~, config~, replies=[
    ok({
      "user_code": "ABC-123",
      "device_code": "secret",
      "verification_uri": "https://github.com/login/device",
      "expires_in": 1,
    }),
  ])
  assert_true(expires.stderr.contains("expired"))
  assert_eq(expires.requests.length(), 1)
  let browser = []
  let logged = invoke(
    args,
    env~,
    config~,
    terminal=true,
    browser~,
    input=b"1\n2\n\n\n",
    replies=[
      ok(device),
      ok({ "error": "authorization_pending" }),
      ok({ "access_token": "first" }),
      ok({ "login": "alice" }),
    ],
  )
  assert_eq(logged.code, 0, msg=logged.stderr)
  assert_eq(browser, ["https://github.com/login/device"])
  assert_true(config["hosts.yml"].contains("ssh"))
  let saved = config["hosts.yml"]
  let changed = invoke(
    ["auth", "refresh", "--reset-scopes", "--insecure-storage"],
    env~,
    config~,
    terminal=true,
    browser~,
    input=b"\n",
    replies=[
      ok(device),
      ok({ "access_token": "second" }),
      ok({ "login": "bob" }),
    ],
  )
  assert_eq(changed.code, 1)
  assert_true(
    changed.stderr.contains("alice") && changed.stderr.contains("bob"),
  )
  assert_eq(config["hosts.yml"], saved)
}

///|
async test "account selection switches pairs and protects ambiguous logout" {
  let env = Map([])
  let config = Map([])
  let args = ["auth", "login", "--with-token", "--insecure-storage"]
  let insufficient = invoke(args, env~, config~, input=b"secret", replies=[
    @testing.Canned::bytes(
      200,
      headers=@http.Headers::of([("X-OAuth-Scopes", "gist")]),
    ),
  ])
  assert_true(
    insufficient.stderr.contains("missing required scopes 'repo', 'read:org'"),
  )
  assert_true(config.is_empty())
  for user in ["alice", "bob"] {
    assert_eq(
      invoke(args, env~, config~, input=@utf8.encode("token-" + user), replies=[
        ok({ "login": Json::string(user) }),
      ]).code,
      0,
    )
  }
  assert_eq(invoke(["auth", "switch"], env~, config~).code, 0)
  assert_eq(invoke(["auth", "token"], env~, config~).text(), "token-alice\n")
  let logout = ["auth", "logout"]
  let original = config["hosts.yml"]
  for
    result in [
      invoke(logout, env~, config~),
      invoke(logout, env~, config~, terminal=true),
      invoke(
        logout,
        env={ "GH_PROMPT_DISABLED": "1" },
        terminal=true,
        config~,
        input=b"1\n",
      ),
    ] {
    assert_eq(result.code, 1)
  }
  assert_eq(config["hosts.yml"], original)
  let success = invoke(logout, env~, config~, terminal=true, input=b"4\n1\n")
  assert_eq(success.code, 0, msg=success.stderr)
  assert_eq(invoke(["auth", "token"], env~, config~).text(), "token-bob\n")
}

///|
async test "interactive HTTPS configures only the selected Git host after device authorization" {
  let config = Map([])
  let git = []
  let env = { "GH_OAUTH_CLIENT_ID": "test" }
  let browser = []
  let r = invoke(
    ["auth", "login", "--web", "--git-protocol", "https", "--insecure-storage"],
    terminal=true,
    input=b"yes\n\n",
    env~,
    git~,
    config~,
    browser~,
    replies=[
      ok({
        "user_code": "ABC-123",
        "device_code": "private",
        "verification_uri": "https://github.com/login/device",
        "interval": 1,
        "expires_in": 10,
      }),
      ok({ "access_token": "oauth-example" }),
      ok({ "login": "alice" }),
    ],
  )
  assert_eq(r.code, 0, msg=r.stderr)
  assert_true(@utf8.decode(r.requests[0].body.unwrap()).contains("workflow"))
  assert_eq(git.last().unwrap()[3], "credential.https://github.com.helper")
  assert_false(git.iter().any(cmd => cmd.join(" ").contains("oauth-example")))
  let status = invoke(
    ["auth", "status", "--json", "hosts"],
    env={ "GH_TOKEN": "external" },
    config~,
    replies=[ok({ "login": "bot" }), ok({ "login": "alice" })],
  )
  assert_true(
    @json.parse(status.text())
    is {
      "hosts": {
        "github.com": [
          { "login": "bot", "active": true, .. },
          { "login": "alice", "active": false, .. },
        ],
        ..
      },
      ..
    },
  )
  assert_false(status.text().contains("\"token\":"))
}

///|
async test "slow_down postpones polling beyond a short device authorization lifetime" {
  let r = invoke(
    ["auth", "login", "--web", "--insecure-storage"],
    env={ "GH_OAUTH_CLIENT_ID": "test" },
    config={},
    replies=[
      ok({
        "user_code": "ABC-123",
        "device_code": "private",
        "verification_uri": "https://github.com/login/device",
        "interval": 1,
        "expires_in": 3,
      }),
      ok({ "error": "slow_down" }),
    ],
  )
  assert_eq(r.code, 1)
  assert_eq(r.requests.length(), 2)
  assert_true(r.stderr.contains("expired"))
}

///|
async test "interactive login selects hidden input and validates credentials without echo" {
  let args = argv(
    "auth login --hostname github.com --git-protocol ssh --insecure-storage",
  )
  let config = Map([])
  let on_menu : async (String, Array[String]) -> @host.Selection = (_, choices) => {
    assert_eq(choices, [
      "Login with a web browser", "Paste an authentication token",
    ])
    Selected(1)
  }
  let cancelled = invoke(args, terminal=true, config~, env={}, on_menu=(_, _) => {
    Cancelled
  })
  assert_eq(cancelled.code, 2)
  assert_true(cancelled.requests.is_empty())
  let aborted = invoke(args, terminal=true, config~, env={}, on_menu~, on_secret=_ => {
    None
  })
  assert_eq(aborted.code, 2)
  assert_true(aborted.requests.is_empty())
  assert_true(config.is_empty())
  let logged = invoke(
    args,
    terminal=true,
    config~,
    env={},
    on_menu~,
    on_secret=_ => Some("fixture-hidden"),
    replies=[ok({ "login": "alice" })],
  )
  assert_eq(logged.code, 0, msg=logged.stderr)
  assert_false(logged.stderr.contains("fixture-hidden"))
  assert_false(logged.text().contains("fixture-hidden"))
  assert_eq(
    logged.requests[0].request.headers.get("Authorization"),
    Some("Bearer fixture-hidden"),
  )
  assert_eq(logged.requests[0].request.url, "https://api.github.com/user")
  let accessible = invoke(
    args,
    terminal=true,
    config~,
    env={ "GH_ACCESSIBLE_PROMPTER": "1" },
    input=b"2\n",
    on_menu=(_, _) => fail("unexpected menu"),
    on_secret=_ => None,
  )
  assert_eq(accessible.code, 2)
  assert_true(accessible.stderr.contains("2. Paste an authentication token"))
}
