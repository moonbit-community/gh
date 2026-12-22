///|
async fn Context::merge_pull(self : Context, n : Int32) -> Unit {
  let args = self.args
  let repo = self.repository()
  let disable = args.flag("disable-auto")
  let strategy = if args.flag("squash") {
    "squash"
  } else if args.flag("rebase") {
    "rebase"
  } else if args.flag("merge") || disable || args.flag("auto") {
    "merge"
  } else {
    raise Failure("choose --merge, --squash, or --rebase")
  }
  let mut sha = args.value("match-head-commit")
  let subject = args.value("subject")
  let body = if args.value("body") is Some(_) ||
    args.value("body-file") is Some(_) {
    Some(self.body())
  } else {
    None
  }
  let cleanup = if args.flag("delete-branch") {
    let (head, base, oid) = self.pull_head(n)
    if sha is Some(s) && s != oid {
      raise Failure("pull request head has changed")
    }
    sha = Some(oid)
    Some((head, base, oid))
  } else {
    None
  }
  if disable ||
    args.flag("auto") ||
    args.flag("admin") ||
    args.value("author-email") is Some(_) {
    @ops.merge_graphql(
      self.client,
      repo,
      n,
      disable~,
      direct=!disable && !args.flag("auto"),
      email?=args.value("author-email"),
      method_=strategy,
      sha?,
      subject?,
      body?,
    )
  } else {
    @ops.merge(self.client, repo, n, strategy, sha?, subject?, body?)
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
    ignore((self.app.io.git)(["switch", base]))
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
    oid =~ re"^[0-9a-f]{40}$" &&
    !head.has_prefix("-") &&
    !base.has_prefix("-") else {
    raise Failure("cannot safely delete this head branch")
  }

  ignore((self.app.io.git)(["check-ref-format", "refs/heads/" + head]))
  (head, base, oid)
}
