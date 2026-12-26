///|
async fn Application::default_remote(self : Application) -> String? {
  let lines = (self.io.git)([
    "config", "--local", "--get-regexp", "^remote\\..*\\.gh-resolved$",
  ]) catch {
    _ => return None
  }
  for line in lines.split("\n") {
    if line.split_once(" ") is Some((key, "base")) &&
      key.strip_prefix("remote.") is Some(rest) &&
      rest.strip_suffix(".gh-resolved") is Some(name) &&
      !name.has_prefix("-") {
      return Some(name.to_owned())
    }
  }
  None
}

///|
async fn Application::set_default(
  self : Application,
  args : @cli.Arguments,
  host : String,
) -> Unit {
  let old = self.default_remote()
  if args.flag("view") {
    let remote = old.unwrap_or_error(
      Failure("no default repository configured"),
    )
    let url = (self.io.git)(["remote", "get-url", remote])
    return self.io.print(
      @github.Repository::parse(url, default_host=host).slug() + "\n",
    )
  }
  let mut selected = None
  if !args.flag("unset") {
    let repo = @github.Repository::parse(
      args.required("repository"),
      default_host=host,
    )
    selected = self.matching_remote(repo)
    guard selected is Some(_) else { raise Failure("no matching local remote") }
  }
  if selected == old {
    return
  }
  if selected is Some(remote) {
    ignore(
      (self.io.git)([
        "config",
        "--local",
        "remote.\{remote}.gh-resolved",
        "base",
      ]),
    )
  }
  if old is Some(remote) {
    ignore(
      (self.io.git)([
        "config",
        "--local",
        "--unset",
        "remote.\{remote}.gh-resolved",
      ]),
    )
  }
}

///|
async fn Application::matching_remote(
  self : Application,
  repo : @github.Repository,
) -> String? {
  for remote in (self.io.git)(["remote"]).split("\n") {
    if remote.is_empty() || remote.has_prefix("-") {
      continue
    }
    let url = (self.io.git)(["remote", "get-url", remote.to_owned()])
    let other = @github.Repository::parse(url, default_host=repo.host) catch {
      _ => continue
    }
    if other.host == repo.host &&
      other.slug().equal_ignore_ascii_case(repo.slug()) {
      return Some(remote.to_owned())
    }
  }
  None
}

///|
async fn Application::require_clean_tree(self : Application) -> Unit {
  let status = (self.io.git)([
    "status", "--porcelain=v1", "--untracked-files=normal", "--ignore-submodules=none",
  ])
  guard status.is_empty() else {
    raise Failure(
      "refusing to reset a branch with uncommitted or untracked changes",
    )
  }
}

///|
async fn Application::fetch_branch(
  self : Application,
  remote : String,
  branch : String,
) -> (String, String) {
  let git = self.io.git
  ignore(git(["check-ref-format", "--branch", branch]))
  let tracking = "refs/remotes/\{remote}/\{branch}"
  ignore(
    git([
      "fetch",
      "--no-tags",
      "--",
      remote,
      "+refs/heads/\{branch}:\{tracking}",
    ]),
  )
  let oid = git(["rev-parse", "--verify", tracking + "^{commit}"])
  guard oid =~ re"^([0-9a-f]{40}|[0-9a-f]{64})$" else {
    raise Failure("invalid fetched commit")
  }
  (tracking, oid)
}

///|
async fn Context::sync_repo(self : Context) -> Unit {
  let dest = self.repository()
  let args = self.args
  let source = if args.value("source") is Some(slug) {
    @github.Repository::parse(slug, default_host=dest.host)
  } else if args.value("repository") is None {
    dest
  } else {
    let data = @ops.repository(self.client, dest)
    guard data is { "parent": { "full_name": String(slug), .. }, .. } else {
      raise Failure("not a fork, specify --source")
    }
    @github.Repository::parse(slug, default_host=dest.host)
  }
  guard source.host == dest.host else {
    raise Failure("source and destination must share a host")
  }
  let branch = match args.value("branch") {
    Some(branch) => branch
    None => @ops.text(@ops.repository(self.client, source), "default_branch")
  }
  guard !branch.is_empty() &&
    !branch.has_prefix("-") &&
    !branch.has_prefix("@{") else {
    raise Failure("invalid branch")
  }
  if args.value("repository") is None {
    let git = self.app.io.git
    let current = git(["branch", "--show-current"])
    let remote = self.app
      .matching_remote(source)
      .unwrap_or_error(
        Failure("can't find corresponding remote for " + source.slug()),
      )
    if current != branch {
      ignore(git(["check-ref-format", "--branch", branch]))
      if !git(["branch", "--list", branch]).is_empty() {
        // Git rejects updates to a worktree branch and enforces fast-forward
        // at the point of update, even if the local ref changed during fetch.
        let force = if args.flag("force") { "+" } else { "" }
        return ignore(
          git([
            "fetch",
            "--no-tags",
            "--",
            remote,
            force + "refs/heads/\{branch}:refs/heads/\{branch}",
          ]),
        )
      }
      let (tracking, _) = self.app.fetch_branch(remote, branch)
      return ignore(git(["branch", "--track", "--", branch, tracking]))
    }
    let (_, oid) = self.app.fetch_branch(remote, branch)
    // merge --ff-only alone also succeeds when the local branch is ahead.
    let ahead = !git([
      "rev-list",
      "--max-count=1",
      oid + "..refs/heads/" + branch,
      "--",
    ]).is_empty()
    if ahead && !args.flag("force") {
      raise Failure(
        "local branch has commits missing from the source, use --force to reset it",
      )
    }
    self.app.require_clean_tree()
    guard git(["branch", "--show-current"]) == branch else {
      raise Failure("current branch changed during sync")
    }
    ignore(
      git(
        if ahead {
          ["switch", "--no-overwrite-ignore", "-C", branch, oid]
        } else {
          ["merge", "--ff-only", "--no-overwrite-ignore", oid]
        },
      ),
    )
  } else {
    let path = "repos/\{source.slug()}/git/ref/heads/\{@http.percent_encode_path(branch)}"
    let reference = self.client.request(@http.Request::get(path))
    guard reference is { "object": { "sha": String(sha), .. }, .. } else {
      raise Failure("missing branch SHA")
    }
    let url = "repos/\{dest.slug()}/git/refs/heads/\{@http.percent_encode_path(branch)}"
    ignore(
      self.client.request(
        @http.Request::patch(url).body_json({
          "sha": Json::string(sha),
          "force": Json::boolean(args.flag("force")),
        }),
      ),
    )
  }
}
