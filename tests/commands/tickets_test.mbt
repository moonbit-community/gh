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
