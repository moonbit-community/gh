///|
async test "help, input errors and missing credentials make no HTTP requests" {
  for args in [[], ["issue"], ["help", "pr", "view"], ["--version"]] {
    let result = invoke(args, env=Map([]))
    assert_eq(result.code, 0)
    assert_eq(result.stderr, "")
    assert_false(result.stdout.is_empty())
  }
  for
    args in [
      ["api"],
      ["api", "user", "-R", "a/b"],
      ["api", "user", "--slurp"],
      ["api", "user", "--jq", ".", "--silent"],
      ["api", "user", "--jq", ".", "--verbose"],
      ["api", "user", "--hostname", "bad:8080"],
      ["api", "user", "-f", "bad["],
      ["pr", "merge", "2"],
      ["issue", "list", "-L", "0"],
    ] {
    let result = invoke(args)
    assert_eq(result.code, 1)
    assert_true(result.stdout.is_empty())
    assert_true(result.requests.is_empty())
  }
  let result = invoke(["api", "user"], env=Map([]))
  assert_eq(result.code, 4)
  assert_true(result.stderr.contains("GH_TOKEN"))
}

///|
async test "default REST pagination flattens array pages without joining adjacent arrays" {
  let r = invoke(["api", "items", "--paginate"], replies=[
    page([1], "https://api.github.com/items?p=2"),
    page([], "https://api.github.com/items?p=3"),
    ok([2, 3]),
  ])
  assert_eq(r.code, 0)
  assert_true(@json.parse(r.text()) == [1, 2, 3])
  assert_true(r.requests[0].request.url.has_suffix("per_page=100"))
}

///|
async test "API errors redact a reflected credential from both streams" {
  let r = invoke(["api", "user"], replies=[
    @testing.Canned::bytes(401, body=b"{\"message\":\"invalid fixture-token\"}"),
  ])
  assert_eq(r.code, 1)
  assert_false(r.text().contains("fixture-token"))
  assert_false(r.stderr.contains("fixture-token"))
  assert_false(r.stderr.contains(".mbt:"))
}

///|
async test "raw API refuses escape sequences in text and preserves binary and allowed bytes" {
  let text = @testing.Canned::bytes(200, body=b"a\x1bb")
  assert_eq(invoke(["api", "text"], replies=[text]).code, 1)
  assert_eq(
    invoke(["api", "text", "--allow-escape-sequences"], replies=[text]).stdout,
    b"a\x1bb",
  )
  assert_eq(
    invoke(["api", "binary"], replies=[
      @testing.Canned::bytes(200, body=b"\x00\x1b\xff"),
    ]).stdout,
    b"\x00\x1b\xff",
  )
}

///|
async test "typed fields, nested objects, placeholders and repeated headers" {
  let r = invoke(
    [
      "api", "repos/{owner}/{repo}/issues", "-H", "X-Test: one", "-H", "X-Test: two",
      "-f", "title=true", "-F", "list[]=1", "-F", "list[]=false", "-F", "meta[ref]={branch}",
      "-F", "empty[]", "-F", "body=@-",
    ],
    input=b"text\n",
    replies=[ok({ "number": 1 })],
  )
  assert_eq(r.code, 0)
  let req = r.requests[0].request
  assert_eq(req.meth.to_string(), "POST")
  assert_eq(req.url, "https://api.github.com/repos/acme/widgets/issues")
  assert_true(req.headers.get_all("X-Test") == ["one", "two"])
  assert_true(
    r.body(0) ==
    {
      "title": "true",
      "list": [1, false],
      "meta": { "ref": "fix/docs" },
      "empty": [],
      "body": "text\n",
    },
  )
}

///|
async test "input preserves binary bytes and places fields in the query" {
  let r = invoke(
    ["api", "/upload", "--input", "-", "-f", "name=世"],
    input=b"\x00\xff",
    replies=[@testing.Canned::bytes(201, body=b"\xff\x00")],
  )
  assert_eq(r.code, 0)
  assert_eq(
    r.requests[0].request.url,
    "https://api.github.com/upload?name=%E4%B8%96",
  )
  assert_true(r.requests[0].body == Some(b"\x00\xff"))
  assert_eq(r.stdout, b"\xff\x00")
}

///|
async test "REST pagination follows links but cannot switch origin" {
  let r = invoke(["api", "list", "--paginate", "--slurp"], replies=[
    page([1], "https://api.github.com/next"),
    ok([2]),
  ])
  assert_eq(r.code, 0)
  assert_true(@json.parse(r.text()) == [[1], [2]])
  for
    url in [
      "https://api.github.com.invalid/x", "https://api.github.com@evil.test/x", "http://api.github.com/x",
    ] {
    let blocked = invoke(["api", "list", "--paginate"], replies=[page([1], url)])
    assert_eq(blocked.code, 1)
    assert_eq(blocked.requests.length(), 1)
    assert_false(blocked.stderr.contains("fixture-token"))
  }
}

///|
async test "GraphQL cursor travels in variables on the next request" {
  let r = invoke(
    [
      "api", "graphql", "-f", "query=query($endCursor: String){viewer{login}}", "-F",
      "n=2", "--paginate", "--jq", ".data.id",
    ],
    replies=[
      ok({
        "data": {
          "id": 1,
          "nested": { "pageInfo": { "hasNextPage": true, "endCursor": "abc" } },
        },
      }),
      ok({
        "data": { "id": 2, "nested": { "pageInfo": { "hasNextPage": false } } },
      }),
    ],
  )
  assert_eq(r.code, 0)
  assert_eq(r.text(), "1\n2\n")
  assert_true(r.body(0) is { "variables": { "n": 2, .. }, .. })
  assert_true(
    r.body(1) is { "variables": { "n": 2, "endCursor": "abc", .. }, .. },
  )
}

///|
async test "authentication precedence, enterprise endpoints and explicit token output" {
  let env = {
    "GH_TOKEN": "public",
    "GITHUB_TOKEN": "fallback",
    "GH_ENTERPRISE_TOKEN": "company",
  }
  let status = invoke(["auth", "status"], env~, replies=[
    ok({ "login": "alice" }),
  ])
  assert_eq(status.code, 0)
  assert_true(
    status.requests[0].request.headers.get("Authorization") ==
    Some("Bearer public"),
  )
  assert_false(status.text().contains("public"))
  let r = invoke(
    [
      "api", "graphql", "--hostname", "corp.example", "-f", "query=query {viewer{login}}",
    ],
    env~,
    replies=[ok({ "data": {} })],
  )
  assert_eq(r.requests[0].request.url, "https://corp.example/api/graphql")
  assert_true(
    r.requests[0].request.headers.get("Authorization") == Some("Bearer company"),
  )
  let anon = invoke(["api", "repos/{owner}/{repo}", "--anonymous"], env~, replies=[
    ok({}),
  ])
  assert_eq(
    anon.requests[0].request.url,
    "https://api.github.com/repos/org/local",
  )
  assert_false(anon.requests[0].request.headers.contains("Authorization"))
  let token = invoke(["auth", "token"], env~)
  assert_eq(token.text(), "public\n")
}

///|
async test "HTTP error retains bytes, exits nonzero and does not retry" {
  let response = @testing.Canned::bytes(422, body=b"{\"message\":\"invalid\"}")
  let r = invoke(["api", "issues", "-X", "POST"], replies=[response])
  assert_eq(r.code, 1)
  assert_eq(r.text(), "{\"message\":\"invalid\"}")
  assert_true(r.stderr.contains("HTTP 422"))
  assert_eq(r.requests.length(), 1)
  let silent = invoke(["api", "issues", "--silent"], replies=[response])
  assert_eq(silent.code, 1)
  assert_true(silent.stdout.is_empty())
}
