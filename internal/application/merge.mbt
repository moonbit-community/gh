///|
async fn Context::merge_pull(self : Context, n : Int32) -> Unit {
  let args = self.args
  let repo = self.repository()
  let disable = args.flag("disable-auto")
  let target = @ops.merge_target(self.client, repo, n)
  if args.value("match-head-commit") is Some(expected) && expected != target.oid {
    raise Failure("pull request head has changed")
  }
  if target.queued {
    (self.app.io.stderr)(
      "! Pull request \{repo.slug()}#\{n} is already queued to merge\n",
    )
    return
  }
  let queue = target.queue && !args.flag("admin") && !disable
  if queue && args.flag("delete-branch") {
    raise Failure("cannot delete the branch before the merge queue finishes")
  }
  let strategy = if queue || disable {
    None
  } else if args.flag("squash") {
    Some("squash")
  } else if args.flag("rebase") {
    Some("rebase")
  } else if args.flag("merge") {
    Some("merge")
  } else if self.app.can_prompt() {
    let methods = ["merge", "squash", "rebase", "cancel"]
    let chosen = self.app.choose(
      "What merge method would you like to use?", methods,
    )
    if chosen == 3 {
      raise Exit(2)
    }
    Some(methods[chosen])
  } else {
    raise Diagnostic(
      "--merge, --rebase, or --squash required when not running interactively",
    )
  }
  let sha = target.oid
  let subject = args.value("subject")
  let body = if args.value("body") is Some(_) ||
    args.value("body-file") is Some(_) {
    Some(self.body())
  } else {
    None
  }
  let cleanup = if args.flag("delete-branch") {
    let (head, base, oid) = self.pull_head(n)
    if sha != oid {
      raise Failure("pull request head has changed")
    }
    Some((head, base, oid))
  } else {
    None
  }
  let auto = queue || (args.flag("auto") && !target.ready)
  if disable ||
    auto ||
    args.flag("admin") ||
    args.value("author-email") is Some(_) {
    @ops.merge_graphql(
      self.client,
      target.id,
      disable~,
      direct=!disable && !auto,
      email?=args.value("author-email"),
      method_?=strategy,
      sha~,
      subject?,
      body?,
    )
  } else {
    guard strategy is Some(method_) else {
      raise Failure("missing merge strategy")
    }
    @ops.merge(self.client, repo, n, method_, sha~, subject?, body?)
  }
  if cleanup is Some((head, base, oid)) {
    self.delete_merged_branch(repo, head, base, oid) catch {
      _ =>
        raise Failure(
          "pull request merged, branch cleanup incomplete. Check local and remote branches.",
        )
    }
  }
}

///|
async fn Context::delete_merged_branch(
  self : Context,
  repo : @github.Repository,
  head : String,
  base : String,
  oid : String,
) -> Unit {
  let reference = "refs/heads/" + head
  // A push lease protects new commits published between the merge and deletion.
  ignore(
    (self.app.io.git)([
      "push",
      "--force-with-lease=\{reference}:\{oid}",
      "--",
      self.app.remote_url(repo),
      ":" + reference,
    ]),
  )
  let remote = self.app.default_remote().unwrap_or("origin")
  let url = (self.app.io.git)(["remote", "get-url", remote]) catch {
    _ => return
  }
  let checkout = @github.Repository::parse(url, default_host=repo.host)
  if checkout.host != repo.host ||
    !repo.slug().equal_ignore_ascii_case(checkout.slug()) {
    return
  }
  let current = (self.app.io.git)(["rev-parse", "--verify", reference]) catch {
    _ => return
  }
  guard current == oid else { raise Failure("local branch changed") }
  if self.app.io.current_branch() == head {
    self.app.require_clean_tree()
    ignore((self.app.io.git)(["switch", "--no-overwrite-ignore", base]))
  }
  ignore((self.app.io.git)(["branch", "-d", "--", head]))
}

///|
async fn Context::pull_head(
  self : Context,
  n : Int32,
) -> (String, String, String) {
  let repo = self.repository()
  let pull = @ops.Ticket::view(Pull, self.client, repo, n)
  guard pull
    is {
      "head": {
        "ref": String(head),
        "sha": String(oid),
        "repo": { "full_name": String(slug), .. },
        ..
      },
      "base": { "ref": String(base), .. },
      ..
    } &&
    slug.equal_ignore_ascii_case(repo.slug()) &&
    head != base &&
    head !=
    @ops.text(@ops.field(@ops.field(pull, "head"), "repo"), "default_branch") &&
    oid =~ re"^[0-9a-f]{40}$" &&
    !head.has_prefix("-") &&
    !base.has_prefix("-") else {
    raise Failure("cannot safely delete this head branch")
  }

  ignore((self.app.io.git)(["check-ref-format", "refs/heads/" + head]))
  (head, base, oid)
}
