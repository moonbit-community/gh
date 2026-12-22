///|
async fn Context::browse(self : Context) -> Unit {
  let args = self.args
  let repo = self.repository()
  let base = "https://\{repo.host}/\{repo.slug()}"
  let target = args.value("target").unwrap_or("")
  let revision = match args.value("branch") {
    None => args.value("commit")
    branch => branch
  }
  let section = ["actions", "projects", "releases", "settings", "wiki"]
    .iter()
    .find_first(key => args.flag(key))
  let url = if section is Some(page) {
    base + "/" + page
  } else if revision is None && target =~ re"^#?[0-9]+$" {
    base + "/issues/" + target.trim_start(chars="#").to_owned()
  } else if revision is None && target =~ re"^[0-9a-f]{7,64}$" {
    base + "/commit/" + target
  } else if target.is_empty() && revision is None {
    base
  } else {
    let ref_name = match revision {
      Some(value) => value
      None => {
        let info = @ops.repository(self.client, repo)
        guard info is { "default_branch": String(branch), .. } else {
          raise Failure("missing default branch")
        }
        branch
      }
    }
    let (file, fragment) = browse_file(target)
    let path = if file.is_empty() {
      ""
    } else {
      "/" + @http.percent_encode_path(file)
    }
    let (kind, suffix) = if args.flag("blame") {
      ("blame", fragment)
    } else if !fragment.is_empty() {
      ("blob", "?plain=1" + fragment)
    } else {
      ("tree", "")
    }
    base +
    "/" +
    kind +
    "/" +
    @http.percent_encode_path(ref_name) +
    path +
    suffix
  }
  if args.flag("no-browser") {
    let reply = self.client.send(
      @http.Request::new(Head, "repos/" + repo.slug()),
    )
    if reply.status == 404 {
      let path = url.before("?").unwrap_or(url[:])
      raise Diagnostic(
        path.before("#").unwrap_or(path).to_owned() + " doesn't exist",
      )
    }
    self.client.check(reply)
    self.app.io.print(url + "\n")
  } else {
    (self.app.io.open_url)(url)
  }
}

///|
fn browse_file(target : String) -> (String, String) raise {
  let (file, fragment) = match target.split_once(":") {
    None => (target[:], "")
    Some((file, range_)) => {
      guard range_ =~ re"^[0-9]+(-[0-9]+)?$" else {
        raise Diagnostic(
          "invalid file argument: " + Json::string(target).stringify(),
        )
      }
      let lines = [
        for v in range_.split("-") => @string.parse_int(v.to_owned())
      ]
      let start = lines[0]
      let fragment = if start == 0 {
        ""
      } else if lines is [_, end] && end > 0 && end != start {
        "#L\{start}-L\{end}"
      } else {
        "#L\{start}"
      }
      (file, fragment)
    }
  }
  (file.trim_start(chars="/").to_owned(), fragment)
}

///|
async fn Application::remote_url(
  self : Application,
  repo : @github.Repository,
) -> String {
  if self.config.settings(Some(repo.host))["git_protocol"] == "ssh" {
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
  info : Json,
) -> Unit {
  let command = ["clone", "--", self.remote_url(repo)]
  if args.value("directory") is Some(dir) {
    command.push(dir)
  }
  ignore((self.io.git)(command))
  if info is { "parent": { "full_name": String(slug), .. }, .. } &&
    !args.flag("no-upstream") {
    let upstream = @github.Repository::parse(slug, default_host=repo.host)
    let name = args.value("upstream-remote-name").unwrap_or("upstream")
    ignore(
      (self.io.git)([
        "-C",
        args.value("directory").unwrap_or(repo.name),
        "remote",
        "add",
        "-f",
        "--",
        name,
        self.remote_url(upstream),
      ]),
    )
  }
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
  if self.args.value("worktree") is Some(path) {
    let flags = if detach {
      ["--detach"]
    } else {
      [if self.args.flag("force") { "-B" } else { "-b" }, branch]
    }
    ignore(
      (self.app.io.git)(["worktree", "add", ..flags, "--", path, "FETCH_HEAD"]),
    )
  } else if detach {
    ignore((self.app.io.git)(["switch", "--detach", "FETCH_HEAD"]))
  } else {
    let existing = (self.app.io.git)(["branch", "--list", branch])
    if self.args.flag("force") {
      ignore(
        (self.app.io.git)([
          "switch", "--discard-changes", "-C", branch, "FETCH_HEAD",
        ]),
      )
    } else if existing.is_empty() {
      ignore((self.app.io.git)(["switch", "-c", branch, "FETCH_HEAD"]))
    } else {
      ignore((self.app.io.git)(["switch", branch]))
      ignore((self.app.io.git)(["merge", "--ff-only", "FETCH_HEAD"]))
    }
  }
  if self.args.flag("recurse-submodules") {
    let where_ = if self.args.value("worktree") is Some(path) {
      ["-C", path]
    } else {
      []
    }
    ignore(
      (self.app.io.git)(
        [..where_, "submodule", "update", "--init", "--recursive"],
      ),
    )
  }
}
