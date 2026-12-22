///|
async fn Application::browse(
  self : Application,
  repo : @github.Repository,
  args : @cli.Arguments,
) -> Unit {
  let base = "https://\{repo.host}/\{repo.slug()}"
  let mut url = base
  for name in ["actions", "projects", "releases", "settings", "wiki"] {
    if args.flag(name) {
      url = base + "/" + name
    }
  }
  if args.value("commit") is Some(sha) {
    url = base + "/commit/" + @http.percent_encode(sha)
  } else if args.value("target") is Some(target) {
    if target =~ re"^[0-9]+$" {
      url = base + "/issues/" + target
    } else if target =~ re"^[0-9a-fA-F]{7,40}$" {
      url = base + "/commit/" + target
    } else {
      let branch = match args.value("branch") {
        Some(branch) => branch
        None => self.io.current_branch() catch { _ => "HEAD" }
      }
      let kind = if args.flag("blame") { "blame" } else { "blob" }
      url = "\{base}/\{kind}/\{@http.percent_encode_path(branch)}/\{@http.percent_encode_path(target)}"
    }
  } else if args.value("branch") is Some(branch) {
    url = base + "/tree/" + @http.percent_encode_path(branch)
  }
  if args.flag("no-browser") {
    self.io.print(url + "\n")
  } else {
    (self.io.open_url)(url)
  }
}

///|
async fn Application::remote_url(
  self : Application,
  repo : @github.Repository,
) -> String {
  if self.config.git_protocol(Some(repo.host)) == "ssh" {
    "git@\{repo.host}:\{repo.slug()}.git"
  } else {
    "https://\{repo.host}/\{repo.slug()}.git"
  }
}

///|
async fn Application::clone(
  self : Application,
  repo : @github.Repository,
  args : @cli.Arguments,
) -> Unit {
  let command = ["clone", "--", self.remote_url(repo)]
  if args.value("directory") is Some(dir) {
    command.push(dir)
  }
  ignore((self.io.git)(command))
}

///|
async fn Context::checkout(self : Context, number : Int32) -> Unit {
  let repo = self.repository()
  let pr = @ops.Ticket::view(Pull, self.client, repo, number)
  guard pr is { "head": { "ref": String(head), .. }, .. } else {
    raise Failure("missing PR head branch")
  }
  let branch = self.args.value("branch").unwrap_or(head)
  let detach = self.args.flag("detach")
  if !detach {
    guard !branch.has_prefix("-") && !branch.has_prefix("@{") else {
      raise Failure("invalid branch name")
    }
    ignore((self.app.io.git)(["check-ref-format", "--branch", branch]))
  }
  let origin = self.app.resolve_repo(None, repo.host)
  let remote = if origin is Some(current) &&
    repo.host == current.host &&
    repo.slug() == current.slug() &&
    (self.app.io.env)("GH_REPO") is None {
    self.app.default_remote().unwrap_or("origin")
  } else {
    self.app.remote_url(repo)
  }
  let reference = "refs/pull/\{number}/head"
  ignore((self.app.io.git)(["fetch", "--no-tags", "--", remote, reference]))
  if detach {
    ignore((self.app.io.git)(["switch", "--detach", "FETCH_HEAD"]))
  } else {
    let existing = (self.app.io.git)(["branch", "--list", branch])
    if existing.is_empty() {
      ignore((self.app.io.git)(["switch", "-c", branch, "FETCH_HEAD"]))
    } else {
      ignore((self.app.io.git)(["switch", branch]))
      ignore((self.app.io.git)(["merge", "--ff-only", "FETCH_HEAD"]))
    }
  }
}
