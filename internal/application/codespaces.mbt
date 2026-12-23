///|
fn space_fields(row : Json, list~ : Bool = false) -> Json {
  // Only export the documented fields. The raw connection contains credentials.
  let keys = [
    "name", "displayName", "state", "createdAt", "lastUsedAt", "vscsTarget",
  ]
  let fields = common_fields(row)
  let out : Map[String, Json] = Map([])
  for k in keys {
    out[k] = fields.get(k).unwrap_or(Json::null())
  }
  out["owner"] = @ops.field(@ops.field(row, "owner"), "login")
  out["repository"] = @ops.field(@ops.field(row, "repository"), "full_name")
  let machine = @ops.field(row, "machine")
  out["machineName"] = @ops.field(machine, "name")
  let git = common_fields(@ops.field(row, "git_status"))
  out["gitStatus"] = {
    "ref": git.get("ref").unwrap_or(""),
    "hasUncommittedChanges": git.get("hasUncommittedChanges").unwrap_or(false),
    "hasUnpushedChanges": git.get("hasUnpushedChanges").unwrap_or(false),
    "ahead": git.get("ahead").unwrap_or(0),
    "behind": git.get("behind").unwrap_or(0),
  }
  if list {
    return Json::object(out)
  }
  for
    key in [
      "billableOwner", "location", "devcontainerPath", "prebuild", "idleTimeoutMinutes",
      "retentionExpiresAt", "recentFolders", "environmentId",
    ] {
    out[key] = fields.get(key).unwrap_or(Json::null())
  }
  out["machineDisplayName"] = @ops.field(machine, "display_name")
  let minutes = @string.parse_int(@ops.text(row, "retention_period_minutes")) catch {
    _ => 0
  }
  out["retentionPeriodDays"] = @json.to_json(minutes / 1440)
  Json::object(out)
}

///|
fn space_branch(row : Json) -> String {
  let git = @ops.field(row, "gitStatus")
  @ops.text(git, "ref") +
  (if git
    is ({ "hasUncommittedChanges": true, .. }
    | { "hasUnpushedChanges": true, .. }) {
    "*"
  } else {
    ""
  })
}

///|
fn space_detail(row : Json) -> String {
  let git = @ops.field(row, "gitStatus")
  fn count(value : String, unit : String) -> String {
    value + " " + unit + (if value == "1" { "" } else { "s" })
  }
  let status = space_branch(row) +
    " - " +
    count(@ops.text(git, "ahead"), "commit") +
    " ahead, " +
    count(@ops.text(git, "behind"), "commit") +
    " behind"
  let days = @ops.text(row, "retentionPeriodDays")
  [
    for
      (label, value) in [
        ("Name", @ops.text(row, "name")),
        ("State", @ops.text(row, "state")),
        ("Repository", @ops.text(row, "repository")),
        ("Git Status", status),
        ("Devcontainer Path", @ops.text(row, "devcontainerPath")),
        ("Machine Display Name", @ops.text(row, "machineDisplayName")),
        ("Idle Timeout", @ops.text(row, "idleTimeoutMinutes") + " minutes"),
        ("Created At", @ops.text(row, "createdAt")),
        ("Retention Period", if days == "0" { "" } else { count(days, "day") }),
      ] => columns([label, value])
  ].join("\n")
}

///|
async fn Context::create_space(self : Context) -> Unit {
  let args = self.args
  let base = "https://\{self.client.host}/codespaces/new"
  if args.flag("web") && args.value("repo") is None {
    return (self.app.io.open_url)(base)
  }
  let repo = @github.Repository::parse(
    args.required("repo"),
    default_host=self.client.host,
  )
  guard repo.host == self.client.host else {
    raise Failure("repository host mismatch")
  }
  let row = @ops.repository(self.client, repo)
  guard row is { "id": Number(_) as id, .. } else {
    raise Failure("expected repository ID")
  }
  let branch = args.value("branch").unwrap_or(@ops.text(row, "default_branch"))
  if args.flag("web") {
    let query = @http.Request::get(base)
      .query("repo", id.stringify())
      .query("ref", branch)
      .query("machine", args.value("machine").unwrap_or(""))
      .query("location", args.value("location").unwrap_or(""))
    return (self.app.io.open_url)(query.url)
  }
  let fields : Map[String, Json] = {
    "repository_id": id,
    "ref": Json::string(branch),
    "multi_repo_permissions_opt_out": Json::boolean(
      args.flag("default-permissions"),
    ),
  }
  copy_strings(args, fields, [
    ("machine", "machine"),
    ("location", "location"),
    ("display-name", "display_name"),
    ("devcontainer-path", "devcontainer_path"),
  ])
  for
    (flag, key) in [
      ("idle-timeout", "idle_timeout_minutes"),
      ("retention-period", "retention_period_minutes"),
    ] {
    if args.value(flag) is Some(s) {
      let ms = cache_duration(s)
      guard ms % 60000UL == 0UL else { raise Failure("expected whole minutes") }
      fields[key] = @json.parse((ms / 60000UL).to_string())
    }
  }
  let result = self.client.request(
    @http.Request::post("user/codespaces").body_json(Json::object(fields)),
  )
  guard result is { "name": String(name), .. } else {
    raise Failure("missing codespace name")
  }
  self.app.io.print(name + "\n")
  if args.flag("status") {
    (self.app.io.stderr)(@ops.text(result, "state") + "\n")
  }
}

///|
async fn Context::codespaces(self : Context, action : String) -> Unit {
  let args = self.args
  if action == "create" {
    return self.create_space()
  }
  let org = args.value("org")
  let user = args.value("user")
  let owner = args.value("repo-owner")
  let repo = args.value("repo")
  guard org is None ||
    (repo is None && !args.flag("web") && (user is Some(_) || action == "list")) else {
    raise Failure("invalid organization, user or repository selection")
  }
  let base = match (org, user) {
    (Some(o), Some(u)) =>
      "orgs/\{@http.percent_encode(o)}/members/\{@http.percent_encode(u)}/codespaces"
    (Some(o), None) => "orgs/\{@http.percent_encode(o)}/codespaces"
    _ => "user/codespaces"
  }
  let web = "https://\{self.client.host}/codespaces"
  if action == "list" && args.flag("web") && repo is None {
    return (self.app.io.open_url)(web)
  }
  let filter = if repo is Some(slug) {
    let r = @github.Repository::parse(slug, default_host=self.client.host)
    guard r.host == self.client.host else {
      raise Failure("repository host mismatch")
    }
    Some(r.slug())
  } else {
    None
  }
  let name = args.value("codespace")
  let many = args.flag("all") || args.value("days") is Some(_)
  guard (name is None || (owner is None && repo is None)) &&
    (owner is None || repo is None) else {
    raise Failure("select by codespace, repository or owner")
  }
  if action is ("ssh" | "cp" | "logs" | "jupyter" | "rebuild") ||
    (action == "ports" && args.nested == "forward") {
    return self.connect_spaces(name, owner, filter)
  }
  let scoped_delete = action == "delete" && org is Some(_)
  let rows = if name is None || scoped_delete {
    let path = if filter is Some(slug) {
      "repos/" + slug + "/codespaces"
    } else {
      base
    }
    @ops.collect(
      self.client,
      @http.Request::get(path),
      if action == "list" {
        args.limit()
      } else if many || scoped_delete {
        @int.MAX_VALUE
      } else {
        2
      },
      envelope="codespaces",
      keep=fn(row) {
        let repository = @ops.text(@ops.field(row, "repository"), "full_name")
        (name is None || name == Some(@ops.text(row, "name"))) &&
        (
          owner is None ||
          owner.map(s => repository.to_lower().has_prefix(s.to_lower() + "/")) ==
          Some(true)
        ) &&
        (
          filter is None ||
          filter.map(s => s.to_lower()) == Some(repository.to_lower())
        )
      },
    )
  } else {
    []
  }
  if action == "list" {
    if args.flag("web") {
      guard rows is [{ "repository": { "id": Number(_) as id, .. }, .. }, ..] else {
        raise Failure("no codespaces found")
      }
      return (self.app.io.open_url)(web + "?repository_id=" + id.stringify())
    }
    return self.show(
      Json::array(rows.map(row => space_fields(row, list=true))),
      fn(row) {
        let values = [@ops.text(row, "name"), @ops.text(row, "displayName")]
        if org is Some(_) {
          values.push(@ops.text(row, "owner"))
        }
        columns(
          [
            ..values,
            @ops.text(row, "repository"),
            space_branch(row),
            @ops.text(row, "state"),
            @ops.text(row, "createdAt"),
          ],
        )
      },
    )
  }
  if scoped_delete && rows.is_empty() {
    raise Failure("no matching codespaces found")
  }
  guard many || name is Some(_) || rows.length() == 1 else {
    raise Failure("specify a codespace with --codespace")
  }
  let cutoff = args
    .value("days")
    .map(s => {
      @env.now().reinterpret_as_int64() / 1000L -
      @cli.positive(s, "days").to_int64() * 86400L
    })
  let names = if name is Some(n) {
    [n]
  } else {
    rows.map(r => @ops.text(r, "name"))
  }
  for i, n in names {
    guard n =~ re"^[a-zA-Z0-9][a-zA-Z0-9\-]*$" else {
      raise Failure("invalid codespace name")
    }
    let endpoint = base + "/" + n
    if action == "edit" {
      let fields : Map[String, Json] = Map([])
      copy_strings(args, fields, [
        ("machine", "machine"),
        ("display-name", "display_name"),
      ])
      guard !fields.is_empty() else {
        raise Failure("provide --machine or --display-name")
      }
      ignore(
        self.client.request(
          @http.Request::patch(endpoint).body_json(Json::object(fields)),
        ),
      )
      return
    }
    if action == "stop" {
      ignore(self.client.request(@http.Request::post(endpoint + "/stop")))
      return
    }
    if action == "ports" {
      return self.manage_ports(n)
    }
    let row = if name is None || scoped_delete {
      rows[i]
    } else {
      self.client.request(@http.Request::get("user/codespaces/" + n))
    }
    match action {
      "delete" => {
        if cutoff is Some(t) {
          let last = @date.parse(@ops.text(row, "last_used_at"))
            .epoch()
            .unwrap_or_error(Failure("invalid last used date"))
          if last > t {
            continue
          }
        }
        if !args.flag("force") &&
          !(row
          is {
            "git_status": {
              "has_uncommitted_changes": false,
              "has_unpushed_changes": false,
              ..
            },
            ..
          }) {
          raise Failure("check for unsaved changes or use --force")
        }
        ignore(self.client.request(@http.Request::delete(endpoint)))
      }
      "view" => self.show(space_fields(row), space_detail)
      "code" => {
        let insiders = args.flag("insiders")
        let url = if args.flag("web") {
          let url = @ops.text(row, "web_url")
          guard url.has_prefix("https://") else {
            raise Failure("invalid codespace URL")
          }
          if insiders {
            url + "?vscodeChannel=insiders"
          } else {
            url
          }
        } else {
          let scheme = if insiders { "vscode-insiders" } else { "vscode" }
          "\{scheme}://github.codespaces/connect?name=\{n}&windowId=_blank"
        }
        (self.app.io.open_url)(url)
      }
      _ => raise Failure("unknown codespace command")
    }
  }
}
