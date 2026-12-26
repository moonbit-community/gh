///|
fn ResultCapture::mutation(self : ResultCapture, name : String) -> Json raise {
  assert_eq(self.code, 0, msg=name + " " + self.stderr)
  let i = self.requests.length() - 1
  assert_eq(self.requests[i].request.url, "https://api.github.com/graphql")
  guard self.body(i)
    is { "query": String(op), "variables": { "input": input, .. }, .. } &&
    op.contains(name + "(") else {
    fail("expected " + name)
  }
  input
}

///|
async test "issue and pull lifecycle targets the right REST resources" {
  let saved = ok({ "html_url": "https://github.com/acme/widgets/issues/7" })
  for (kind, resource) in [("pr", "pulls"), ("issue", "issues")] {
    for (action, state) in [("close", "closed"), ("reopen", "open")] {
      let r = invoke([kind, action, "7"], replies=[
        ok({ "number": 7, "title": "Example" }),
        saved,
      ])
      assert_eq(r.code, 0, msg=r.stderr)
      assert_eq(
        r.requests[0].request.url,
        "https://api.github.com/repos/acme/widgets/" + resource + "/7",
      )
      assert_eq(r.requests[1].request.meth.to_string(), "PATCH")
      assert_eq(r.body(1), { "state": Json::string(state) })
      let verb = if action == "close" { "Closed" } else { "Reopened" }
      let noun = if kind == "issue" { "issue" } else { "pull request" }
      assert_eq(r.stderr, "✓ \{verb} \{noun} acme/widgets#7 (Example)\n")
    }
    for (action, verb) in [("lock", "PUT"), ("unlock", "DELETE")] {
      let r = invoke([kind, action, "7"], replies=[ok(null)])
      assert_eq(r.code, 0, msg=r.stderr)
      assert_eq(
        r.requests[0].request.url,
        "https://api.github.com/repos/acme/widgets/issues/7/lock",
      )
      assert_eq(r.requests[0].request.meth.to_string(), verb)
    }
  }
  let c = invoke(argv("issue comment 7 -b Body"), replies=[saved])
  assert_eq(c.code, 0, msg=c.stderr)
  assert_eq(c.body(0), { "body": "Body" })
  assert_true(c.requests[0].request.url.has_suffix("/issues/7/comments"))
  let review = invoke(argv("pr review 7 --approve"), replies=[ok({})])
  assert_eq(review.code, 0, msg=review.stderr)
  assert_true(review.requests[0].request.url.has_suffix("/pulls/7/reviews"))
  assert_eq(review.body(0), { "event": "APPROVE" })
}

///|
async test "issue mutations use node IDs and branch updates use the observed PR head" {
  let row = ok({
    "node_id": "T",
    "number": 7,
    "title": "Fix",
    "head": { "sha": "abc", "ref": "fix" },
  })
  let done = graph({ "result": {} })
  for
    (line, op) in [
      ("issue pin 7", "pinIssue"),
      ("issue unpin 7", "unpinIssue"),
      ("issue delete 7 --yes", "deleteIssue"),
    ] {
    let r = invoke(argv(line), replies=[row, done])
    assert_eq(r.mutation(op), { "issueId": "T" })
  }
  let dest = ok({ "node_id": "R", "full_name": "acme/dest" })
  let transfer = invoke(argv("issue transfer 7 acme/dest"), replies=[
    row, dest, done,
  ])
  assert_eq(transfer.mutation("transferIssue"), {
    "issueId": "T",
    "repositoryId": "R",
  })
  assert_true(transfer.requests[1].request.url.has_suffix("/repos/acme/dest"))
  let update = invoke(argv("pr update-branch 7 --rebase"), replies=[row, done])
  assert_eq(update.mutation("updatePullRequestBranch"), {
    "pullRequestId": "T",
    "updateMethod": "REBASE",
    "expectedHeadOid": "abc",
  })
  let git = []
  let oid = "0123456789abcdef0123456789abcdef01234567"
  let pr = ok({
    "number": 7,
    "title": "fix",
    "head": { "ref": "fix", "sha": Json::string(oid) },
  })
  let checkout = invoke(argv("pr checkout 7 --detach"), replies=[pr], on_git=args => {
    git.push(args)
    if args is ["rev-parse", ..] {
      oid
    } else {
      ""
    }
  })
  assert_eq(checkout.code, 0, msg=checkout.stderr)
  assert_true(
    git
    is [
      ["fetch", .., "refs/pull/7/head"],
      ["rev-parse", "--verify", "FETCH_HEAD"],
      ["switch", .., "--detach", got],
    ] &&
    got == oid,
  )
}

///|
async test "gists preserve file contents and distinguish renaming from editing" {
  let data : Json = {
    "id": "abc123",
    "description": "Title",
    "public": true,
    "html_url": "https://gist.github.com/abc123",
    "files": { "old": { "content": "raw\n" } },
  }
  let list = invoke(argv("gist list --public"), replies=[ok([data])])
  assert_eq(list.code, 0, msg=list.stderr)
  assert_true(list.text().contains("Title"))
  let view = invoke(argv("gist view abc123 --raw"), replies=[ok(data)])
  assert_eq(view.code, 0, msg=view.stderr)
  assert_eq(view.text(), "raw\n")
  for
    (line, body) in [
      (
        "gist rename abc123 old new",
        ({ "files": { "old": { "filename": "new" } } } : Json),
      ),
      ("gist edit abc123 -d Updated", { "description": "Updated" }),
    ] {
    let r = invoke(argv(line), replies=[ok(data)])
    assert_eq(r.code, 0, msg=r.stderr)
    assert_eq(r.requests[0].request.meth.to_string(), "PATCH")
    assert_eq(r.body(0), body)
  }
  let git = []
  let clone = invoke(argv("gist clone abc123"), git~)
  assert_eq(clone.code, 0, msg=clone.stderr)
  assert_eq(git, [["clone", "--", "https://gist.github.com/abc123.git"]])
}

///|
async test "discussion queries and edits resolve the discussion ID" {
  let item : Json = {
    "title": "Design",
    "id": "D",
    "number": 7,
    "url": "https://github.com/acme/widgets/discussions/7",
  }
  let page : Json = {
    "nodes": [item],
    "totalCount": 8,
    "pageInfo": { "hasNextPage": true, "endCursor": "next" },
  }
  let list = invoke(argv("discussion list -L 1 --json title"), replies=[
    graph({ "repository": { "discussions": page } }),
  ])
  assert_eq(list.code, 0, msg=list.stderr)
  assert_eq(@json.parse(list.text()), {
    "discussions": [{ "title": "Design" }],
    "next": "next",
    "totalCount": 8,
  })
  let lookup = graph({ "repository": { "discussion": item } })
  let view = invoke(argv("discussion view 7 --json title"), replies=[lookup])
  assert_eq(view.code, 0, msg=view.stderr)
  assert_eq(@json.parse(view.text()), { "title": "Design" })
  let r = invoke(argv("discussion edit 7 -t New"), replies=[
    lookup,
    graph({ "updateDiscussion": { "discussion": item } }),
  ])
  assert_eq(r.mutation("updateDiscussion"), {
    "discussionId": "D",
    "title": "New",
  })
}

///|
async test "project mutations preserve IDs across owner, repository and item lookups" {
  let owner = graph({ "owner": { "id": "O" } })
  let project : Json = { "id": "P", "number": 1, "title": "Board" }
  let lookup = graph({ "node": { "projectV2": project } })
  let done = graph({ "result": { "value": { "id": "V" } } })
  let view = invoke(argv("project view 1 --format json"), replies=[
    owner, lookup,
  ])
  assert_eq(view.code, 0, msg=view.stderr)
  assert_eq(@json.parse(view.text()), project)
  let create = invoke(argv("project create --title Board"), replies=[
    owner,
    graph({ "createProjectV2": { "projectV2": project } }),
  ])
  assert_eq(create.mutation("createProjectV2"), {
    "title": "Board",
    "ownerId": "O",
  })
  for
    (line, expected) in [
      ("project close 1", ({ "projectId": "P", "closed": true } : Json)),
      ("project edit 1 --title New", { "projectId": "P", "title": "New" }),
    ] {
    let r = invoke(argv(line), replies=[
      owner,
      lookup,
      graph({ "updateProjectV2": { "projectV2": project } }),
    ])
    assert_eq(r.mutation("updateProjectV2"), expected)
  }
  let copy = invoke(argv("project copy 1 --title Copy"), replies=[
    owner, lookup, owner, done,
  ])
  assert_true(
    copy.mutation("copyProjectV2")
    is { "ownerId": "O", "projectId": "P", "title": "Copy", .. },
  )
  for
    (line, op, expected) in [
      ("project delete 1", "deleteProjectV2", ({ "projectId": "P" } : Json)),
      (
        "project mark-template 1",
        "markProjectV2AsTemplate",
        { "projectId": "P" },
      ),
      (
        "project item-archive 1 --id I",
        "archiveProjectV2Item",
        { "projectId": "P", "itemId": "I" },
      ),
      (
        "project item-delete 1 --id I",
        "deleteProjectV2Item",
        { "projectId": "P", "itemId": "I" },
      ),
      (
        "project field-create 1 --name Size --data-type NUMBER",
        "createProjectV2Field",
        { "projectId": "P", "name": "Size", "dataType": "NUMBER" },
      ),
    ] {
    let r = invoke(argv(line), replies=[owner, lookup, done])
    assert_eq(r.mutation(op), expected, msg=line)
  }
  let remove = invoke(argv("project field-delete --id F"), replies=[done])
  assert_eq(remove.mutation("deleteProjectV2Field"), { "fieldId": "F" })
  let repo = ok({ "full_name": "acme/widgets", "node_id": "R" })
  for
    (action, op) in [
      ("link", "linkProjectV2ToRepository"),
      ("unlink", "unlinkProjectV2FromRepository"),
    ] {
    let r = invoke(["project", action, "1", "-R", "acme/widgets"], replies=[
      owner, lookup, repo, done,
    ])
    assert_eq(r.mutation(op), { "projectId": "P", "repositoryId": "R" })
  }
  let item = graph({ "result": { "item": { "id": "I" } } })
  let draft = invoke(argv("project item-create 1 --title Idea"), replies=[
    owner, lookup, item,
  ])
  assert_eq(draft.mutation("addProjectV2DraftIssue"), {
    "projectId": "P",
    "title": "Idea",
  })
  let add = invoke(
    argv("project item-add 1 --url https://github.com/acme/widgets/issues/7"),
    replies=[owner, lookup, graph({ "resource": { "id": "T" } }), item],
  )
  assert_eq(add.mutation("addProjectV2ItemById"), {
    "projectId": "P",
    "contentId": "T",
  })
  for (action, key) in [("field-list", "fields"), ("item-list", "items")] {
    let page : Json = {
      "nodes": [{ "id": "V" }],
      "pageInfo": { "hasNextPage": false },
    }
    let r = invoke(["project", action, "1", "--format", "json"], replies=[
      owner,
      lookup,
      graph({ "node": Json::object(Map([(key, page)])) }),
    ])
    assert_eq(r.code, 0, msg=r.stderr)
    assert_eq(
      @json.parse(r.text()),
      Json::object(Map([(key, [{ "id": "V" }]), ("totalCount", 1)])),
    )
  }
}

///|
async test "repository modifications, clone and sync use the chosen destination" {
  let repo = ok({
    "full_name": "acme/widgets",
    "html_url": "https://github.com/acme/widgets",
  })
  for
    (line, expected) in [
      ("repo archive acme/widgets --yes", ({ "archived": true } : Json)),
      ("repo unarchive acme/widgets --yes", { "archived": false }),
      ("repo rename new --yes", { "name": "new" }),
    ] {
    let r = invoke(argv(line), replies=[repo])
    assert_eq(r.code, 0, msg=line + r.stderr)
    assert_eq(r.body(0), expected)
    assert_eq(
      r.requests[0].request.url,
      "https://api.github.com/repos/acme/widgets",
    )
    assert_eq(r.requests[0].request.meth.to_string(), "PATCH")
  }
  let fork = invoke(
    argv("repo fork acme/widgets --org other --default-branch-only"),
    replies=[repo],
  )
  assert_eq(fork.code, 0, msg=fork.stderr)
  assert_eq(fork.body(0), {
    "organization": "other",
    "default_branch_only": true,
  })
  let git = []
  let clone = invoke(
    argv("repo clone acme/widgets local"),
    replies=[repo],
    git~,
  )
  assert_eq(clone.code, 0, msg=clone.stderr)
  assert_eq(git, [
    ["clone", "--", "https://github.com/acme/widgets.git", "local"],
  ])
  let current = invoke(argv("repo set-default --view"))
  assert_eq(current.code, 0, msg=current.stderr)
  assert_eq(current.text(), "org/local\n")
  let sync = invoke(
    argv("repo sync acme/widgets --source acme/source --branch main"),
    replies=[ok({ "object": { "sha": "abc" } }), ok({})],
  )
  assert_eq(sync.code, 0, msg=sync.stderr)
  assert_true(
    sync.requests[0].request.url.has_suffix(
      "/repos/acme/source/git/ref/heads/main",
    ),
  )
  assert_true(
    sync.requests[1].request.url.has_suffix(
      "/repos/acme/widgets/git/refs/heads/main",
    ),
  )
  assert_eq(sync.body(1), { "sha": "abc", "force": false })
  let dir = invoke(argv("repo read-dir src --ref main"), replies=[
    graph({
      "repository": {
        "object": {
          "entries": [
            { "name": "sub", "mode": 16384 },
            { "name": "file", "mode": 33188, "size": 12 },
          ],
        },
      },
    }),
  ])
  assert_eq(dir.code, 0, msg=dir.stderr)
  assert_eq(dir.text(), "dir\tsub\t040000\t0\nfile\tfile\t100644\t12\n")
}

///|
async test "release create validates files and only publishes a complete draft" {
  let args = argv(
    "release create v1 bin.zip#binary sums --notes init --latest=false",
  )
  let files = { "bin.zip": b"payload", "sums": b"hash" }
  let draft = ok({
    "draft": true,
    "id": 8,
    "html_url": "https://github.com/acme/widgets/releases/draft",
  })
  let published = ok({
    "draft": false,
    "id": 8,
    "html_url": "https://github.com/acme/widgets/releases/tag/v1",
  })
  let missing = invoke(args, files={ "bin.zip": b"payload" })
  assert_eq(missing.code, 1)
  assert_true(missing.requests.is_empty())
  let failed = invoke(args, files~, replies=[
    draft,
    ok({}),
    @testing.Canned::bytes(422),
  ])
  assert_eq(failed.code, 1)
  assert_eq(failed.requests.length(), 3, msg=failed.stderr)
  assert_true(
    failed.stderr.contains("sums") && failed.stderr.contains("/draft"),
  )
  let r = invoke(args, files~, replies=[draft, ok({}), ok({}), published])
  assert_eq(r.code, 0, msg=r.stderr)
  assert_eq(r.body(0), { "tag_name": "v1", "draft": true, "body": "init" })
  assert_true(
    r.requests[1].request.url.has_suffix(
      "/releases/8/assets?name=bin.zip&label=binary",
    ),
  )
  assert_eq(r.requests[2].body, Some(b"hash"))
  assert_eq(r.body(3), { "draft": false, "make_latest": "false" })
  assert_true(r.text().has_suffix("/tag/v1\n"))
  let kept = invoke([..args, "--draft"], files~, replies=[draft, ok({}), ok({})])
  assert_eq(kept.code, 0, msg=kept.stderr)
  assert_eq(kept.requests.length(), 3)
}

///|
async test "release operations keep release IDs, asset IDs and upload origins separate" {
  let release = ok({
    "tag_name": "v1",
    "id": 8,
    "assets": [{ "name": "old", "id": 9 }],
  })
  for
    (line, path) in [
      ("release delete v1 --yes", "/releases/8"),
      ("release delete-asset v1 old --yes", "/releases/assets/9"),
    ] {
    let r = invoke(argv(line), replies=[release, ok(null)])
    assert_eq(r.code, 0, msg=r.stderr)
    assert_eq(r.requests[1].request.meth.to_string(), "DELETE")
    assert_true(r.requests[1].request.url.has_suffix(path))
  }
  let upload = invoke(
    argv("release upload v1 new#label"),
    files={ "new": b"content" },
    replies=[release, ok({})],
  )
  assert_eq(upload.code, 0, msg=upload.stderr)
  assert_eq(
    upload.requests[1].request.url,
    "https://uploads.github.com/repos/acme/widgets/releases/8/assets?name=new&label=label",
  )
  assert_eq(upload.requests[1].body, Some(b"content"))
  assert_eq(
    upload.requests[1].request.headers.get("Content-Type"),
    Some("application/octet-stream"),
  )
  let note = invoke(
    argv("release upload v1 notes.txt"),
    files={ "notes.txt": b"notes" },
    replies=[release, ok({})],
  )
  assert_eq(note.code, 0, msg=note.stderr)
  assert_eq(
    note.requests[1].request.headers.get("Content-Type"),
    Some("text/plain"),
  )
  let download = invoke(
    argv("release download v1 -p old -O - -R acme/widgets"),
    env={},
    replies=[release, @testing.Canned::bytes(200, body=b"data")],
  )
  assert_eq(download.code, 0, msg=download.stderr)
  assert_eq(download.stdout, b"data")
  assert_true(
    download.requests
    .iter()
    .all(r => !r.request.headers.contains("Authorization")),
  )
}

///|
async test "key uploads and label cloning use only the selected records" {
  for
    (kind, content, path, key) in [
      ("ssh-key", "ssh-ed25519 example", "/user/keys", "key"),
      (
        "gpg-key", "-----BEGIN PGP PUBLIC KEY BLOCK-----\nexample\n-----END PGP PUBLIC KEY BLOCK-----",
        "/user/gpg_keys", "armored_public_key",
      ),
    ] {
    let r = invoke(
      [kind, "add", "key.pub"],
      files={ "key.pub": @utf8.encode(content) },
      replies=[ok({})],
    )
    assert_eq(r.code, 0, msg=r.stderr)
    assert_true(r.requests[0].request.url.has_suffix(path))
    assert_eq(r.body(0), Json::object(Map([(key, Json::string(content))])))
  }
  let rejected = invoke(argv("gpg-key delete 7 --yes"), replies=[ok(gpg_keys)])
  assert_eq(rejected.code, 1)
  assert_eq(rejected.requests[0].request.meth.to_string(), "GET")
  let label : Json = {
    "name": "test",
    "color": "c0ffee",
    "description": "Demo",
  }
  let r = invoke(argv("label clone acme/source"), replies=[
    ok([{ "name": "BUG" }]),
    ok([{ "name": "bug" }, label]),
    ok({}),
  ])
  assert_eq(r.code, 0, msg=r.stderr)
  assert_eq(r.body(2), label)
  assert_true(
    r.requests[2].request.url.has_suffix("/repos/acme/widgets/labels"),
  )
}

///|
async test "status scopes, branch rule queries and final workflow outcome" {
  let empty = ok({ "items": [] })
  let status = invoke(argv("status --org acme"), replies=[
    empty, empty, empty, empty,
  ])
  assert_eq(status.code, 0, msg=status.stderr)
  assert_true(status.requests.iter().all(r => r.request.url.contains("acme")))
  assert_true(status.text().contains("Review Requests"))
  for
    (line, path, data) in [
      ("ruleset view 7", "/rulesets/7", ({ "id": 7 } : Json)),
      ("ruleset check main", "/rules/branches/main", [{ "type": "deletion" }]),
    ] {
    let r = invoke(argv(line), replies=[ok(data)])
    assert_eq(r.code, 0, msg=r.stderr)
    assert_true(r.requests[0].request.url.contains(path))
    assert_eq(@json.parse(r.text()), data)
  }
  for (outcome, code) in [("success", 0), ("failure", 1)] {
    let r = invoke(argv("run watch 7 --exit-status"), replies=[
      ok({ "id": 7, "status": "completed", "conclusion": Json::string(outcome) }),
      ok({ "jobs": [] }),
    ])
    assert_eq(r.code, code, msg=r.stderr)
    assert_true(r.requests[1].request.url.contains("/runs/7/jobs"))
  }
}

///|
async test "duplicate transitions do not post or mutate a closed pull request" {
  let closed = ok({ "number": 7, "state": "closed", "title": "Example" })
  let issue = invoke(["issue", "close", "7", "--comment", "Again"], replies=[
    closed,
  ])
  assert_eq(issue.code, 0)
  assert_eq(issue.requests.length(), 1)
  assert_eq(
    issue.stderr,
    "! Issue acme/widgets#7 (Example) is already closed\n",
  )
  let merged = invoke(["pr", "reopen", "7"], replies=[
    ok({
      "number": 7,
      "state": "closed",
      "merged_at": "2025-03-31",
      "title": "Merged",
    }),
  ])
  assert_eq(merged.code, 1)
  assert_eq(
    merged.stderr,
    "✗ Pull request acme/widgets#7 (Merged) can't be reopened because it was already merged\n",
  )
  let ready = invoke(["pr", "ready", "7"], replies=[closed])
  assert_eq(ready.code, 1)
  assert_true(ready.stderr.contains("is closed"))
  let undo = invoke(["pr", "ready", "7", "--undo"], replies=[
    ok({ "number": 7, "title": "Draft", "draft": true, "state": "open" }),
  ])
  assert_eq(undo.code, 0, msg=undo.stderr)
  assert_eq(
    undo.stderr,
    "! Pull request acme/widgets#7 is already \"in draft\"\n",
  )
}
