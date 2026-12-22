///|
async test "labels preserve existing values on force and reject invalid colors" {
  let bad = invoke(["label", "edit", "QA", "--color", "zzzzzz"])
  assert_eq(bad.code, 1)
  assert_true(bad.requests.is_empty())
  let r = invoke(["label", "create", "in review", "--force", "-c", "#0099ff"], replies=[
    ok({ "id": 7 }),
    ok({ "name": "in review" }),
  ])
  assert_eq(r.code, 0)
  assert_eq(r.requests[1].request.meth.to_string(), "PATCH")
  assert_true(r.requests[1].request.url.has_suffix("/labels/in%20review"))
  assert_true(r.body(1) == { "color": "0099ff" })
}

///|
async test "cache listing and organization list route to distinct endpoints" {
  let r = invoke(
    ["cache", "list", "--json", "key,sizeInBytes", "--key", "prefix"],
    replies=[
      ok({ "actions_caches": [{ "key": "prefix123", "size_in_bytes": 1024 }] }),
    ],
  )
  assert_eq(r.code, 0)
  assert_true(
    @json.parse(r.text()) == [{ "key": "prefix123", "sizeInBytes": 1024 }],
  )
  let org = invoke(["org", "list"], replies=[ok([{ "login": "acme" }])])
  assert_eq(org.text(), "acme\n")
  assert_true(org.requests[0].request.url.contains("/user/orgs?"))
}

///|
async test "variable creation follows only a missing response, not a permissions failure" {
  let args = ["variable", "set", "BUILD", "--env", "test env", "-b", "release"]
  let r = invoke(args, replies=[
    @testing.Canned::bytes(404),
    @testing.Canned::bytes(201),
  ])
  assert_eq(r.code, 0)
  assert_true(
    r.requests[1].request.url.has_suffix("/environments/test%20env/variables"),
  )
  assert_true(r.body(1) == { "name": "BUILD", "value": "release" })
  let denied = invoke(args, replies=[@testing.Canned::bytes(403)])
  assert_eq(denied.code, 1)
  assert_eq(denied.requests.length(), 1)
  let names = invoke(["secret", "list", "--org", "example", "--json", "name"], replies=[
    ok({ "secrets": [{ "name": "DEPLOY" }] }),
  ])
  assert_true(@json.parse(names.text()) == [{ "name": "DEPLOY" }])
  assert_true(
    names.requests[0].request.url.contains("/orgs/example/actions/secrets"),
  )
}

///|
async test "gist creation defaults to secret and preserves stdin" {
  let r = invoke(["gist", "create", "-f", "hello.txt", "-"], input=b"hello\n", replies=[
    ok({ "html_url": "https://gist.github.com/abc" }),
  ])
  assert_eq(r.code, 0)
  assert_true(
    r.body(0) ==
    { "public": false, "files": { "hello.txt": { "content": "hello\n" } } },
  )
  assert_eq(r.text(), "https://gist.github.com/abc\n")
}

///|
async test "key management rejects private input before sending" {
  for kind in ["gpg-key", "ssh-key"] {
    let r = invoke([kind, "add", "-"], input=b"-----BEGIN PRIVATE KEY-----")
    assert_eq(r.code, 1)
    assert_true(r.requests.is_empty())
    let list = invoke([kind, "list"], replies=[ok([])])
    assert_eq(list.code, 0)
  }
}

///|
async test "discussion create resolves the category before sending variables" {
  let response : Json = {
    "data": {
      "repository": {
        "id": "r",
        "discussionCategories": {
          "nodes": [{ "slug": "qa", "name": "Q&A", "id": "c" }],
        },
      },
    },
  }
  let r = invoke(
    [
      "discussion", "create", "-t", "Subject", "-c", "qa", "-b", "Quote \" and newline\n",
    ],
    replies=[
      ok(response),
      ok({ "data": { "createDiscussion": { "discussion": { "url": "link" } } } }),
    ],
  )
  assert_eq(r.code, 0)
  assert_true(
    r.body(1)
    is {
      "variables": {
        "input": {
          "repositoryId": "r",
          "categoryId": "c",
          "body": "Quote \" and newline\n",
          ..
        },
        ..
      },
      ..
    },
  )
  assert_eq(r.text(), "link\n")
}

///|
async test "GraphQL project pagination carries the cursor and counts only open projects" {
  let closed : Json = {
    "data": {
      "node": {
        "projectsV2": {
          "nodes": [{ "closed": true }],
          "pageInfo": { "hasNextPage": true, "endCursor": "cursor" },
        },
      },
    },
  }
  let open_page : Json = {
    "data": {
      "node": {
        "projectsV2": {
          "nodes": [{ "closed": false, "title": "Roadmap" }],
          "pageInfo": { "hasNextPage": false },
        },
      },
    },
  }
  let r = invoke(
    [
      "project", "list", "--owner", "team", "-L", "1", "--format", "json", "-q",
      ".projects[].title",
    ],
    replies=[
      ok({ "data": { "owner": { "id": "owner-id" } } }),
      ok(closed),
      ok(open_page),
    ],
  )
  assert_eq(r.code, 0)
  assert_eq(r.text(), "Roadmap\n")
  assert_true(
    r.body(2)
    is {
      "variables": { "first": 1, "after": "cursor", "id": "owner-id", .. },
      ..
    },
  )
}

///|
async test "ruleset list and repository status" {
  let r = invoke(["ruleset", "list", "--org", "team"], replies=[
    ok([{ "name": "protected", "id": 7 }]),
  ])
  assert_eq(r.code, 0)
  assert_true(r.text().contains("protected"))
  assert_true(r.requests[0].request.url.contains("/orgs/team/rulesets?"))
  let status = invoke(["pr", "status"], replies=[
    ok({ "items": [] }),
    ok({ "items": [] }),
  ])
  assert_eq(status.code, 0)
  assert_true(status.requests[0].request.url.contains("author"))
  assert_true(status.requests[1].request.url.contains("review-requested"))
}

///|
async test "local commands need no credentials or git" {
  for cmd in [["completion", "-s", "bash"], ["licenses"], ["actions", "--help"]] {
    let r = invoke(cmd, env=Map([]))
    assert_eq(r.code, 0)
    assert_false(r.stdout.is_empty())
    assert_true(r.requests.is_empty())
  }
}
