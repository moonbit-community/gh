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
    let remotes = (self.io.git)(["remote"])
    for remote in remotes.split("\n") {
      if remote.is_empty() || remote.has_prefix("-") {
        continue
      }
      let url = (self.io.git)(["remote", "get-url", remote.to_owned()])
      let other = @github.Repository::parse(url, default_host=host) catch {
        _ => continue
      }
      if other.host == repo.host &&
        other.slug().equal_ignore_ascii_case(repo.slug()) {
        selected = Some(remote.to_owned())
        break
      }
    }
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
async fn Context::sync_repo(self : Context) -> Unit {
  let dest = self.repository()
  let args = self.args
  let source = if args.value("source") is Some(slug) {
    @github.Repository::parse(slug, default_host=dest.host)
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
  guard !branch.is_empty() && !branch.has_prefix("-") else {
    raise Failure("invalid branch")
  }
  if args.value("repository") is None {
    ignore((self.app.io.git)(["check-ref-format", "--branch", branch]))
    let current = self.app.io.current_branch()
    let url = self.app.remote_url(source)
    if current == branch {
      ignore(
        (self.app.io.git)([
          "fetch",
          "--no-tags",
          "--",
          url,
          "refs/heads/" + branch,
        ]),
      )
      ignore(
        (self.app.io.git)(
          if args.flag("force") {
            ["reset", "--hard", "FETCH_HEAD"]
          } else {
            ["merge", "--ff-only", "FETCH_HEAD"]
          },
        ),
      )
    } else {
      ignore(
        (self.app.io.git)([
          "fetch",
          "--no-tags",
          "--",
          url,
          (if args.flag("force") { "+" } else { "" }) +
          "refs/heads/\{branch}:refs/heads/\{branch}",
        ]),
      )
    }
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
