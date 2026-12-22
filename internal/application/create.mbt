///|
async fn Context::body(self : Context) -> String {
  if self.args.value("body-file") is Some(path) {
    return @utf8.decode((self.app.io.read)(path))
  }
  self.args.required("body")
}

///|
async fn Context::content(self : Context) -> Map[String, Json] {
  let fields : Map[String, Json] = Map([])
  if self.args.value("title") is Some(title) {
    fields["title"] = Json::string(title)
  }
  if self.args.value("body") is Some(_) ||
    self.args.value("body-file") is Some(_) {
    fields["body"] = Json::string(self.body())
  }
  fields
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
    guard !base.is_empty() && base != head else {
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
    page = home +
      "/compare/" +
      @http.percent_encode_path(base) +
      "..." +
      @http.percent_encode_path(head)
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
  guard fields.get("title") is Some(String(title)) && !title.trim().is_empty() else {
    raise Failure("a non-empty --title is required")
  }
  if args.flag("dry-run") {
    return self.app.io.print(Json::object(fields).stringify() + "\n")
  }
  let changes = self.metadata(edit=false)
  if kind == Issue {
    for change in changes {
      fields[change.key + "s"] = @json.to_json(change.names)
    }
  }
  let url = kind.create(self.client, repo, fields)
  if kind == Pull && !changes.is_empty() {
    let n = @cli.positive(
      url.split("/").last().unwrap_or("").to_owned(),
      "created PR number",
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
  for key in ["assignee", "label", "reviewer"] {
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
    @ops.change_metadata(
      self.client,
      self.repository(),
      n,
      change.key,
      change.names,
      remove=change.remove,
    ) catch {
      _ =>
        raise Failure(
          "could not update \{change.key} on \{url}. Check the current state before retrying.",
        )
    }
  }
}
