///|
/// Only the remote identity comes from the fixture. All refs, the index and
/// the working tree belong to real, disposable local Git repositories.
async test "sync and PR checkout preserve work and set tracking on a new branch" {
  let root = @fs.realpath(@fs.tmpdir(prefix="gh-branches"))
  let env = {
    "GIT_CONFIG_NOSYSTEM": "1",
    "GIT_ALLOW_PROTOCOL": "file",
    "GIT_TERMINAL_PROMPT": "0",
    "HOME": root,
    "PATH": @env.get_env_var("PATH").unwrap_or(""),
  }
  for key in ["SystemRoot", "WINDIR", "TEMP", "TMP"] {
    if @env.get_env_var(key) is Some(s) {
      env[key] = s
    }
  }
  defer @async.protect_from_cancel(() => {
    // Git marks its objects read-only. Windows refuses to unlink them and
    // @fs.chmod is unavailable there. Limit attrib to this test's temp tree.
    if @async.platform is Windows {
      ignore(
        @process.run(
          "attrib.exe",
          ["-R", "*", "/S", "/L"],
          cwd=root,
          inherit_env=false,
          extra_env=env,
          stdin=Empty,
        ),
      )
    }
    @fs.remove(root, recursive=true)
  })
  async fn git(args : Array[String]) -> String {
    let r = @process.run(
      "git",
      ["-c", "user.name=Test", "-c", "user.email=test@example.org", ..args],
      cwd=root,
      inherit_env=false,
      extra_env=env,
      stdin=Empty,
      stdout=Collect,
      stderr=Collect,
      accepted_exit_code=_ => true,
    )
    guard r.exit_code == 0 else {
      fail(args.join(" ") + ": " + r.stderr_text())
    }
    r.stdout_text().trim_end().to_owned()
  }
  ignore(git(["init", "-b", "main", "source"]))
  @fs.write_text(root + "/source/readme", "base")
  ignore(git(["-C", "source", "add", "readme"]))
  ignore(git(["-C", "source", "commit", "-m", "base"]))
  ignore(git(["clone", "source", "local"]))
  ignore(git(["-C", "source", "commit", "--allow-empty", "-m", "topic"]))
  ignore(git(["-C", "source", "branch", "topic"]))
  let oid = git(["-C", "source", "rev-parse", "HEAD"])
  async fn checkout_git(args : Array[String]) -> String {
    if args is ["remote", "get-url", "origin"] {
      return "https://github.com/acme/widgets.git"
    }
    git(["-C", "local", ..args])
  }
  let before = checkout_git(["rev-parse", "HEAD"])
  let failed = invoke(argv("repo sync --branch main --force"), on_git=args => {
    if args is ["status", ..] {
      raise Failure("status unavailable")
    }
    checkout_git(args)
  })
  assert_eq(failed.code, 1)
  assert_true(failed.stderr.contains("status unavailable"))
  assert_eq(checkout_git(["rev-parse", "HEAD"]), before)
  let advance = invoke(
    argv("repo sync --branch main --force"),
    on_git=checkout_git,
  )
  assert_eq(advance.code, 0, msg=advance.stderr)
  assert_eq(
    checkout_git(["rev-parse", "HEAD"]),
    git(["-C", "source", "rev-parse", "HEAD"]),
  )
  ignore(checkout_git(["switch", "-C", "main", before]))
  let sync = argv("repo sync --source acme/widgets --branch main --force")
  let checkout = argv("pr checkout 7 --branch review --force")
  let pr = ok({
    "title": "fix",
    "number": 7,
    "head": {
      "ref": "topic",
      "sha": Json::string(oid),
      "repo": { "full_name": "acme/widgets" },
    },
  })
  let file = root + "/local/notes"
  @fs.write_text(file, "untracked")
  ignore(checkout_git(["config", "status.showUntrackedFiles", "no"]))
  assert_eq(invoke(sync, on_git=checkout_git).code, 1)
  assert_eq(checkout_git(["rev-parse", "HEAD"]), before)
  ignore(checkout_git(["add", "notes"]))
  assert_eq(invoke(sync, on_git=checkout_git).code, 1)
  assert_eq(checkout_git(["show", ":notes"]), "untracked")
  ignore(checkout_git(["commit", "-m", "local"]))
  let saved = checkout_git(["rev-parse", "HEAD"])
  @fs.write_text(file, "modified")
  assert_eq(invoke(sync, on_git=checkout_git).code, 1)
  assert_eq(checkout_git(["rev-parse", "HEAD"]), saved)
  assert_eq(@fs.read_text(file), "modified")
  // A change to a path absent from the target cannot be silently discarded.
  assert_eq(invoke(checkout, on_git=checkout_git, replies=[pr]).code, 1)
  assert_eq(@fs.read_text(file), "modified")
  ignore(checkout_git(["restore", "notes"]))
  let rejected = invoke(argv("repo sync --branch main"), on_git=checkout_git)
  assert_eq(rejected.code, 1)
  assert_eq(checkout_git(["rev-parse", "HEAD"]), saved)
  let r = invoke(sync, on_git=checkout_git)
  assert_eq(r.code, 0, msg=r.stderr)
  assert_eq(checkout_git(["rev-parse", "HEAD"]), oid)
  assert_eq(checkout_git(["rev-parse", "main@{1}"]), saved)
  let new_branch = invoke(argv("repo sync --branch topic"), on_git=checkout_git)
  assert_eq(new_branch.code, 0, msg=new_branch.stderr)
  assert_eq(
    checkout_git(["rev-parse", "--abbrev-ref", "topic@{upstream}"]),
    "origin/topic",
  )
  ignore(checkout_git(["switch", "topic"]))
  let create = argv("pr create --base main -t Update -b Summary")
  let published = invoke(create, on_git=checkout_git, replies=[
    ok({ "html_url": "https://github.com/acme/widgets/pull/7" }),
  ])
  assert_eq(published.code, 0, msg=published.stderr)
  assert_true(published.body(0) is { "head": "topic", .. })
  ignore(checkout_git(["commit", "--allow-empty", "-m", "unpublished"]))
  let blocked = invoke(create, on_git=checkout_git)
  assert_eq(blocked.code, 1)
  assert_true(blocked.stderr.contains("--head"))
  assert_true(blocked.requests.is_empty())
  assert_eq(git(["-C", "source", "rev-parse", "topic"]), oid)
  ignore(checkout_git(["switch", "main"]))
  let linked = root + "/linked"
  ignore(checkout_git(["worktree", "add", linked, "topic"]))
  let old = git(["-C", linked, "rev-parse", "HEAD"])
  let busy = invoke(
    argv("repo sync --branch topic --force"),
    on_git=checkout_git,
  )
  assert_eq(busy.code, 1)
  assert_eq(git(["-C", linked, "rev-parse", "HEAD"]), old)
  // An ignored file does not appear in porcelain status. Let Git check
  // whether the incoming tree would overwrite it.
  @fs.write_text(root + "/local/.git/info/exclude", "private.txt\n")
  @fs.write_text(root + "/local/private.txt", "local-only")
  @fs.write_text(root + "/source/private.txt", "upstream")
  ignore(git(["-C", "source", "add", "private.txt"]))
  ignore(git(["-C", "source", "commit", "-m", "incoming file"]))
  let ignored = invoke(sync, on_git=checkout_git)
  assert_eq(ignored.code, 1)
  assert_eq(checkout_git(["rev-parse", "HEAD"]), oid)
  assert_eq(@fs.read_text(root + "/local/private.txt"), "local-only")
  @fs.write_text(root + "/local/readme", "keep")
  let co = invoke(checkout, on_git=checkout_git, replies=[pr])
  assert_eq(co.code, 0, msg=co.stderr)
  assert_eq(checkout_git(["branch", "--show-current"]), "review")
  assert_eq(
    checkout_git(["rev-parse", "--abbrev-ref", "@{upstream}"]),
    "origin/topic",
  )
  assert_eq(@fs.read_text(root + "/local/readme"), "keep")
  assert_eq(invoke(checkout, on_git=checkout_git, replies=[pr]).code, 1)
  assert_eq(@fs.read_text(root + "/local/readme"), "keep")
}

///|
async test "only an explicit choice publishes a PR branch and never forces a push" {
  let calls = []
  let git : async (Array[String]) -> String = args => {
    match args {
      ["symbolic-ref", ..] => "topic"
      ["rev-parse", ..] => HEAD_OID
      ["for-each-ref", ..] => ""
      ["push", ..] => {
        calls.push(args)
        ""
      }
      _ => fail("unexpected git call")
    }
  }
  let create = argv("pr create --base main -t Update -b Summary")
  let cancel = invoke(create, on_git=git, terminal=true, on_menu=(_, _) => {
    Cancelled
  })
  assert_eq(cancel.code, 2)
  assert_true(cancel.requests.is_empty() && calls.is_empty())
  let r = invoke(
    create,
    on_git=git,
    terminal=true,
    on_menu=(_, _) => Selected(1),
    replies=[
      ok({ "full_name": "alice/widgets", "fork": true }),
      ok({ "html_url": "https://github.com/acme/widgets/pull/7" }),
    ],
  )
  assert_eq(r.code, 0, msg=r.stderr)
  assert_true(r.body(1) is { "head": "alice:topic", .. })
  assert_true(
    calls ==
    [
      [
        "push",
        "--",
        "https://github.com/alice/widgets.git",
        HEAD_OID + ":refs/heads/topic",
      ],
    ],
  )
}
