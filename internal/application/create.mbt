///|
async fn Context::editor(self : Context) -> String {
  let settings = self.app.config.settings(Some(self.client.host))
  if (self.app.io.env)("GH_EDITOR") is Some(value) {
    value
  } else if !settings["editor"].is_empty() {
    settings["editor"]
  } else {
    (self.app.io.env)("EDITOR").unwrap_or("vi")
  }
}

///|
async fn Context::body(self : Context, initial~ : String = "") -> String {
  let args = self.args
  let mut content = if args.value("body-file") is Some(path) {
    @utf8.decode((self.app.io.read)(path))
  } else if args.value("body") is Some(text) {
    text
  } else if args.value("template") is Some(path) && args.action == "create" {
    let file = if (self.app.io.exists)(path) {
      path
    } else {
      let dir = if args.command is Pull {
        "PULL_REQUEST_TEMPLATE"
      } else {
        "ISSUE_TEMPLATE"
      }
      ".github/" + dir + "/" + safe_name(path)
    }
    @utf8.decode((self.app.io.read)(file))
  } else {
    initial
  }
  let prompt_comment = args.action == "comment" &&
    !args.flag("editor") &&
    args.value("body") is None &&
    args.value("body-file") is None &&
    args.value("attach") is None &&
    self.app.can_prompt()
  if prompt_comment {
    content = self.submit_body(
      if initial.is_empty() {
        self.app.prompt("Comment:")
      } else {
        (self.app.io.edit)(self.editor(), initial)
      },
    )
  }
  if args.flag("editor") {
    if args.action == "create" {
      content = args.value("title").unwrap_or("") + "\n\n" + content
    }
    content = (self.app.io.edit)(self.editor(), content)
  }
  guard !content.is_empty() ||
    args.value("attach") is Some(_) ||
    args.value("body") is Some(_) else {
    raise Failure("missing body")
  }
  if args.action == "create" && args.command is (Issue | Pull) {
    content
  } else {
    self.attach(content)
  }
}

///|
async fn Context::content(
  self : Context,
  original~ : String = "",
) -> Map[String, Json] {
  let fields : Map[String, Json] = Map([])
  if self.args.value("recover") is Some(file) {
    let data = @json.parse(@utf8.decode((self.app.io.read)(file)))
    for key in ["Title", "Body"] {
      if @ops.field(data, key) is String(value) {
        fields[key.to_lower()] = Json::string(value)
      }
    }
  }
  if self.args.value("title") is Some(title) {
    fields["title"] = Json::string(title)
  }
  if self.args.value("body") is Some(_) ||
    self.args.value("body-file") is Some(_) ||
    self.args.flag("editor") ||
    (self.args.action == "create" && self.args.value("template") is Some(_)) ||
    self.args.value("attach") is Some(_) {
    let initial = if fields.get("body") is Some(String(body)) {
      body
    } else {
      original
    }
    let content = self.body(initial~)
    if self.args.action == "create" && self.args.flag("editor") {
      fields["title"] = Json::string(
        content.before("\n").unwrap_or(content[:]).trim().to_owned(),
      )
      fields["body"] = Json::string(
        content.after("\n").unwrap_or("").trim().to_owned(),
      )
    } else {
      fields["body"] = Json::string(content)
    }
  }
  fields
}

///|
async fn Context::submit_body(self : Context, initial : String) -> String {
  let mut body = initial
  for ;; {
    match self.app.choose("What's next?", ["Submit", "Edit body", "Cancel"]) {
      0 => return body
      1 => body = (self.app.io.edit)(self.editor(), body)
      _ => raise Exit(2)
    }
  }
}

///|
/// Infer a published branch only if the exact local commit is tracked on
/// the base repository or a verified fork. An explicit --head bypasses Git.
async fn Context::publish_head(
  self : Context,
  branch : String,
  base : String,
) -> String {
  let repo = self.repository()
  let git = self.app.io.git
  let oid = git(["rev-parse", "--verify", "refs/heads/" + branch])
  guard oid =~ re"^[0-9a-f]{40}$" else {
    raise Failure("invalid branch commit")
  }
  let refs = git([
    "for-each-ref",
    "--format=%(refname)",
    "--points-at=" + oid,
    "refs/remotes",
  ])
  let forks = []
  for line in refs.split("\n") {
    guard line.strip_prefix("refs/remotes/") is Some(path) &&
      path.strip_suffix("/" + branch) is Some(remote) &&
      !remote.is_empty() &&
      !remote.has_prefix("-") else {
      continue
    }
    let url = git(["remote", "get-url", remote.to_owned()])
    let source = @github.Repository::parse(url, default_host=repo.host) catch {
      _ => continue
    }
    if source.host != repo.host {
      continue
    }
    if source.slug().equal_ignore_ascii_case(repo.slug()) {
      if branch != base {
        return branch
      }
    } else {
      forks.push(source)
    }
  }
  for source in forks {
    if @ops.repository(self.client, source)
      is { "parent": { "full_name": String(parent), .. }, .. } &&
      parent.equal_ignore_ascii_case(repo.slug()) {
      return source.owner + ":" + branch
    }
  }
  guard self.app.can_prompt() else {
    raise Diagnostic(
      "aborted: you must first push the current branch to a remote, or use the --head flag",
    )
  }
  let options = ["Cancel", "Create a fork of " + repo.slug() + " and push"]
  if base != branch {
    options.push("Push to " + repo.slug())
  }
  let destination = match
    self.app.choose("Where should we push the '\{branch}' branch?", options) {
    1 => {
      let fork = self.client.request(
        @http.Request::post("repos/\{repo.slug()}/forks").body_json({}),
      )
      guard fork is { "full_name": String(slug), "fork": true, .. } else {
        raise Failure("could not confirm fork")
      }
      let dest = @github.Repository::parse(slug, default_host=repo.host)
      guard dest.host == repo.host &&
        !dest.owner.equal_ignore_ascii_case(repo.owner) else {
        raise Failure("unexpected fork destination")
      }
      dest
    }
    2 => repo
    _ => raise Exit(2)
  }
  // Pin the commit shown by the local branch and never force a push.
  ignore(
    git([
      "push",
      "--",
      self.app.remote_url(destination),
      oid + ":refs/heads/" + branch,
    ]),
  ) catch {
    _ =>
      raise Failure(
        "could not push \{branch} to \{destination.slug()}, no pull request created",
      )
  }
  if destination.owner == repo.owner {
    branch
  } else {
    destination.owner + ":" + branch
  }
}

///|
async fn Context::create_ticket(self : Context, kind : @ops.Ticket) -> Unit {
  let repo = self.repository()
  let args = self.args
  let fields = self.content()
  let home = "https://\{repo.host}/\{repo.slug()}"
  let mut page = home + "/issues/new"
  if kind == Pull {
    let head = match args.value("head") {
      Some(h) => h
      None => self.app.io.current_branch()
    }
    let base = match args.value("base") {
      Some(b) => b
      None => @ops.text(@ops.repository(self.client, repo), "default_branch")
    }
    guard !base.is_empty() && (base != head || args.value("head") is None) else {
      raise Failure("choose a different base branch")
    }
    fields["base"] = Json::string(base)
    fields["head"] = Json::string(head)
    fields["draft"] = Json::boolean(args.flag("draft"))
    if args.flag("no-maintainer-edit") {
      fields["maintainer_can_modify"] = false
    }
    if args.flag("fill") || args.flag("fill-first") || args.flag("fill-verbose") {
      self.fill_pull(fields, head, base)
    }
    let head = if args.value("head") is None &&
      args.flag("web") &&
      !args.flag("dry-run") {
      self.publish_head(head, base)
    } else {
      head
    }
    page = home +
      "/compare/" +
      @http.percent_encode_path(base) +
      "..." +
      @http.percent_encode_path(head)
  }
  if kind == Issue && args.value("type") is Some(value) {
    fields["type"] = Json::string(value)
  }
  if args.flag("web") {
    let params = ["expand=1"]
    for key in ["title", "body", "draft"] {
      if fields.get(key) is Some(v) {
        let content = match v {
          String(s) => s
          _ => v.stringify()
        }
        params.push(key + "=" + @http.percent_encode(content))
      }
    }
    return (self.app.io.open_url)(page + "?" + params.join("&"))
  }
  if (fields.get("title") is None || fields.get("body") is None) &&
    self.app.can_prompt() {
    while fields.get("title") is (None | Some(String(""))) {
      fields["title"] = Json::string(self.app.prompt("Title:"))
    }
    let body = if fields.get("body") is Some(String(body)) {
      body
    } else {
      self.app.prompt("Body (optional):")
    }
    fields["body"] = Json::string(self.submit_body(body))
  }
  guard fields.get("title") is Some(String(title)) && !title.trim().is_empty() else {
    raise Failure("a non-empty --title is required")
  }
  if args.flag("dry-run") {
    return self.app.io.print(Json::object(fields).stringify() + "\n")
  }
  let changes = self.metadata(edit=false)
  if kind == Pull &&
    args.value("head") is None &&
    fields.get("head") is Some(String(branch)) &&
    fields.get("base") is Some(String(base)) {
    fields["head"] = Json::string(self.publish_head(branch, base))
  }
  if args.value("attach") is Some(_) {
    fields["body"] = Json::string(
      self.attach(@ops.text(Json::object(fields), "body")),
    )
  }
  if kind == Issue {
    for change in changes {
      if change.key is ("assignee" | "label") {
        fields[change.key + "s"] = @json.to_json(change.names)
      }
    }
  }
  let url = kind.create(self.client, repo, fields)
  let changes = changes.filter(change => {
    kind == Pull || !(change.key is ("assignee" | "label"))
  })
  if !changes.is_empty() {
    let n = @cli.positive(
      url.split("/").last().unwrap_or("").to_owned(),
      "created item number",
    )
    self.apply_metadata(n, changes, url)
  }
  self.app.io.print(url + "\n")
}

///|
async fn Context::fill_pull(
  self : Context,
  fields : Map[String, Json],
  head : String,
  base : String,
) -> Unit {
  let branch = head.rev_after(":").unwrap_or(head[:]).to_owned()
  let remote = self.app.default_remote().unwrap_or("origin")
  for name in [branch, base] {
    ignore((self.app.io.git)(["check-ref-format", "refs/heads/" + name]))
  }
  let range = "refs/remotes/\{remote}/\{base}..refs/heads/\{branch}"
  let raw = (self.app.io.git)([
    "log", "--reverse", "--format=%s%x00%b%x00", range, "--",
  ])
  let parts = raw.split("\u0000").collect()
  guard parts is [first, body, ..] else {
    raise Failure("no commits to fill the pull request")
  }
  let single = parts.length() <= 3 || self.args.flag("fill-first")
  if !fields.contains("title") {
    let title = if single {
      first.trim().to_owned()
    } else {
      branch.replace_all(old="-", new=" ").replace_all(old="_", new=" ")
    }
    fields["title"] = Json::string(title)
  }
  if !fields.contains("body") {
    let lines = []
    if single {
      lines.push(body.trim().to_owned())
    } else {
      for i = 0; i + 1 < parts.length(); i = i + 2 {
        lines.push("* " + parts[i].trim().to_owned())
        if self.args.flag("fill-verbose") && !parts[i + 1].trim().is_empty() {
          lines.push(parts[i + 1].trim().to_owned())
        }
      }
    }
    fields["body"] = Json::string(lines.join("\n\n"))
  }
}

///|
priv struct MetadataChange {
  key : String
  names : Array[String]
  remove : Bool
}

///|
async fn Context::metadata(
  self : Context,
  edit~ : Bool,
) -> Array[MetadataChange] {
  let changes = []
  for
    key in [
      "assignee", "label", "reviewer", "project", "blocked-by", "blocking", "sub-issue",
    ] {
    for op in (if edit { ["add-", "remove-"] } else { [""] }) {
      let names = self.args.csv(op + key)
      if names.is_empty() {
        continue
      }
      guard names.iter().all(name => !name.is_empty()) else {
        raise Failure("empty " + key)
      }
      if key == "assignee" && names.contains("@me") {
        let me = self.client.request(@http.Request::get("user"))
        guard me is { "login": String(user), .. } else {
          raise Failure("could not resolve @me")
        }
        for i, name in names {
          if name == "@me" {
            names[i] = user
          }
        }
      }
      changes.push({ key, names, remove: op == "remove-", })
    }
  }
  for key in ["milestone", "parent"] {
    if self.args.flag("remove-" + key) {
      changes.push({ key, names: [], remove: true, })
    } else if self.args.value(key) is Some(value) {
      changes.push({ key, names: [value], remove: false, })
    }
  }
  changes
}

///|
async fn Context::apply_metadata(
  self : Context,
  n : Int32,
  changes : Array[MetadataChange],
  url : String,
) -> Unit {
  for change in changes {
    let repo = self.repository()
    try {
      match change.key {
        "parent" | "blocked-by" | "blocking" | "sub-issue" =>
          @ops.relate(
            self.client,
            repo,
            n,
            change.key,
            change.names,
            remove=change.remove,
          )
        "project" =>
          @ops.assign_projects(
            self.client,
            repo,
            url,
            change.names,
            remove=change.remove,
          )
        "milestone" => {
          let milestone = if change.remove {
            Json::null()
          } else {
            let list = @ops.collect(
              self.client,
              @http.Request::get("repos/" + repo.slug() + "/milestones").query(
                "state", "all",
              ),
              @int.MAX_VALUE,
            )
            guard list.filter(row => @ops.text(row, "title") == change.names[0])
              is [item] else {
              raise Failure("unknown milestone")
            }
            @ops.field(item, "number")
          }
          ignore(
            self.client.request(
              @http.Request::patch("repos/\{repo.slug()}/issues/\{n}").body_json({
                  "milestone": milestone,
                },
              ),
            ),
          )
        }
        _ =>
          @ops.change_metadata(
            self.client,
            self.repository(),
            n,
            change.key,
            change.names,
            remove=change.remove,
          )
      }
    } catch {
      _ =>
        raise Failure(
          "could not update \{change.key} on \{url}. Check the current state before retrying.",
        )
    }
  }
}
