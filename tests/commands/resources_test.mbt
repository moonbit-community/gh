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

///|
async test "label order is requested on the server before limiting results" {
  let r = invoke(["label", "ls", "-L", "1", "--json", "name"], replies=[
    ok({
      "data": {
        "repository": {
          "labels": {
            "nodes": [{ "name": "bug" }],
            "pageInfo": { "hasNextPage": false },
          },
        },
      },
    }),
  ])
  assert_true(
    r.body(0)
    is {
      "variables": {
        "first": Number(1, ..),
        "orderBy": { "field": "CREATED_AT", "direction": "ASC", .. },
        ..
      },
      ..
    },
  )
  assert_true(@json.parse(r.text()) == [{ "name": "bug" }])
  assert_eq(
    invoke(["label", "list", "--sort", "name", "--search", "x"]).code,
    1,
  )
}

///|
async test "repository topic edits preserve unrelated topics and honor explicit false settings" {
  let r = invoke(
    [
      "repo", "edit", "--add-topic", "moon", "--remove-topic", "old", "--enable-squash-merge=false",
      "--enable-projects",
    ],
    replies=[ok({ "names": ["old", "other"] }), ok({}), ok({})],
  )
  assert_eq(r.code, 0)
  assert_true(r.body(1) == { "names": ["other", "moon"] })
  assert_true(
    r.body(2) == { "allow_squash_merge": false, "has_projects": true },
  )
}

///|
async test "release tag validation uses the new tag while resolving the old release" {
  let r = invoke(
    ["release", "edit", "v1", "--tag", "v2", "--latest=false", "--verify-tag"],
    replies=[
      ok({}),
      ok({ "tag_name": "v1", "id": 4 }),
      ok({ "html_url": "release" }),
    ],
  )
  assert_eq(r.code, 0)
  assert_true(r.requests[0].request.url.has_suffix("/git/ref/tags/v2"))
  assert_true(r.requests[1].request.url.has_suffix("/releases/tags/v1"))
  assert_true(r.body(2) == { "tag_name": "v2", "make_latest": "false" })
}

///|
async test "secret and variable file input is validated before uploading any values" {
  let r = invoke(
    ["variable", "set", "-f", "-"],
    input=b"FIRST=foo\nSECOND='a=b'\n",
    replies=[ok({}), ok({}), ok({}), ok({})],
  )
  assert_true(r.body(1) == { "name": "FIRST", "value": "foo" })
  assert_true(r.body(3) == { "name": "SECOND", "value": "a=b" })
  assert_eq(
    invoke(["secret", "set", "-f", "-"], input=b"A=one\ninvalid\n").code,
    1,
  )
}

///|
async test "web search sends filters to the browser and does not request the API" {
  let browser = []
  let r = invoke(
    [
      "search", "prs", "--web", "--app", "bot", "--no-assignee", "--checks", "failure",
    ],
    browser~,
  )
  assert_eq(r.code, 0)
  assert_true(browser[0].contains("no%3Aassignee"))
  assert_true(browser[0].contains("status%3Afailure"))
}

///|
async test "skip-existing avoids both the download and the write" {
  let files = { "./tool": b"original" }
  let r = invoke(["release", "download", "v1", "--skip-existing"], files~, replies=[
    ok({ "tag_name": "v1", "assets": [{ "id": 1, "name": "tool" }] }),
  ])
  assert_eq(r.code, 0)
  assert_eq(files["./tool"], b"original")
}

///|
async test "named project edits resolve the item URL and field value before updating" {
  let r = invoke(
    [
      "project", "item-edit", "3", "--owner", "acme", "--field", "Status", "--value",
      "Done", "--url", "https://github.com/acme/widgets/issues/1",
    ],
    replies=[
      ok({ "data": { "owner": { "id": "O" } } }),
      ok({ "data": { "node": { "projectV2": { "id": "P" } } } }),
      ok({
        "data": {
          "node": {
            "fields": {
              "nodes": [
                {
                  "id": "F",
                  "dataType": "SINGLE_SELECT",
                  "name": "Status",
                  "options": [{ "id": "S", "name": "Done" }],
                },
              ],
              "pageInfo": { "hasNextPage": false },
            },
          },
        },
      }),
      ok({
        "data": {
          "node": {
            "items": {
              "nodes": [
                {
                  "id": "I",
                  "content": {
                    "url": "https://github.com/acme/widgets/issues/1",
                  },
                },
              ],
              "pageInfo": { "hasNextPage": false },
            },
          },
        },
      }),
      ok({ "data": { "result": { "value": { "id": "I" } } } }),
    ],
  )
  assert_eq(r.code, 0)
  assert_true(
    r.body(4)
    is {
      "variables": {
        "input": {
          "itemId": "I",
          "fieldId": "F",
          "projectId": "P",
          "value": { "singleSelectOptionId": "S", .. },
          ..
        },
        ..
      },
      ..
    },
  )
}

///|
async test "discussion comment deletion requires confirmation and uses the comment ID" {
  assert_eq(invoke(["discussion", "comment", "DC_1", "--delete"]).code, 1)
  let r = invoke(["discussion", "comment", "DC_1", "--delete", "--yes"], replies=[
    ok({ "data": { "deleteDiscussionComment": { "clientMutationId": null } } }),
  ])
  assert_eq(r.code, 0)
  assert_true(r.body(0) is { "variables": { "id": "DC_1", .. }, .. })
}
