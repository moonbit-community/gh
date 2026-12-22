///|
fn ticket_fields(row : Json) -> Json {
  let out = common_fields(row)
  out["id"] = @ops.field(row, "node_id")
  out["author"] = @ops.field(row, "user")
  out["isDraft"] = @ops.field(row, "draft")
  out["closed"] = Json::boolean(row is { "state": "closed", .. })
  let merged = row is { "merged_at": String(_), .. } ||
    row is { "pull_request": { "merged_at": String(_), .. }, .. }
  out["state"] = Json::string(
    if merged {
      "MERGED"
    } else {
      @ops.text(row, "state").to_upper()
    },
  )
  for reference in ["head", "base"] {
    let branch = @ops.field(row, reference)
    out[reference + "RefName"] = @ops.field(branch, "ref")
    out[reference + "RefOid"] = @ops.field(branch, "sha")
  }
  out["changedFiles"] = @ops.field(row, "changed_files")
  if row is { "state_reason": String(reason), .. } {
    out["stateReason"] = Json::string(reason.to_upper())
  }
  if row is { "reactions": Object(reactions), .. } {
    let names = [
      ("+1", "THUMBS_UP"),
      ("-1", "THUMBS_DOWN"),
      ("laugh", "LAUGH"),
      ("hooray", "HOORAY"),
      ("confused", "CONFUSED"),
      ("heart", "HEART"),
      ("rocket", "ROCKET"),
      ("eyes", "EYES"),
    ]
    out["reactionGroups"] = Json::array(
      [
        for (key, kind) in names => {
          {
            "content": Json::string(kind),
            "users": { "totalCount": reactions.get(key).unwrap_or(0) },
          }
        }
      ],
    )
  }
  Json::object(out)
}

///|
fn ticket_row(row : Json, kind : @ops.Ticket) -> String {
  let id = @ops.text(row, "number")
  let title = @ops.text(row, "title")
  let state = @ops.text(row, "state")
  let updated = @ops.text(row, "updatedAt")
  if kind == Pull {
    let status = if row is { "isDraft": true, "state": "OPEN", .. } {
      "DRAFT"
    } else {
      state
    }
    columns([id, title, @ops.text(row, "headRefName"), status, updated])
  } else {
    columns([
      id,
      state,
      title,
      names(@ops.field(row, "labels"), "name"),
      updated,
    ])
  }
}

///|
fn ticket_view(row : Json, kind : @ops.Ticket) -> String {
  let lines = [
    "title:\t" + @ops.text(row, "title"),
    "state:\t" + @ops.text(row, "state"),
    "author:\t" + @ops.text(@ops.field(row, "author"), "login"),
    "labels:\t" + names(@ops.field(row, "labels"), "name"),
    "assignees:\t" + names(@ops.field(row, "assignees"), "login"),
  ]
  if kind == Pull {
    lines.push("base:\t" + @ops.text(row, "baseRefName"))
    lines.push("head:\t" + @ops.text(row, "headRefName"))
  }
  lines.push("number:\t" + @ops.text(row, "number"))
  lines.push("url:\t" + @ops.text(row, "url"))
  lines.push("--")
  lines.push(@ops.text(row, "body"))
  if row is { "comments": Array(comments), .. } {
    for comment in comments {
      lines.push("--")
      lines.push(
        "author:\t" + @ops.text(@ops.field(comment, "author"), "login"),
      )
      lines.push("--")
      lines.push(@ops.text(comment, "body"))
    }
  }
  lines.join("\n")
}

///|
async fn Context::ticket_list(self : Context, kind : @ops.Ticket) -> Unit {
  let args = self.args
  let filters = args.values("search").copy()
  for name in ["assignee", "author", "label"] {
    for term in args.csv(name) {
      filters.push("\{name}:\"\{term}\"")
    }
  }
  let rows = kind.list(
    self.client,
    self.repository(),
    args.limit(),
    state=args.value("state").unwrap_or("open"),
    base?=args.value("base"),
    head?=args.value("head"),
    filters~,
    draft=args.flag("draft"),
  )
  let out = self.ticket_rows(kind, rows)
  self.show(Json::array(out), row => ticket_row(row, kind))
}

///|
async fn Context::ticket_rows(
  self : Context,
  kind : @ops.Ticket,
  rows : Array[Json],
) -> Array[Json] {
  let out = []
  let keys = self.args.csv("json")
  let need_detail = self.args.flag("anonymous") &&
    keys.any(key => key is ("changedFiles" | "additions" | "deletions"))
  let need_refs = keys.is_empty() ||
    keys.any(key => {
      key.has_prefix("head") || key.has_prefix("base") || key == "mergedAt"
    })
  for row in rows {
    let item = if kind == Pull &&
      ((need_refs && row is { "pull_request": _, .. }) || need_detail) {
      kind.view(
        self.client,
        self.repository(),
        @cli.positive(@ops.text(row, "number"), "number"),
      )
    } else {
      row
    }
    let data = ticket_fields(item)
    if keys.contains("comments") {
      self.comments(data, @cli.positive(@ops.text(item, "number"), "number"))
    }
    out.push(data)
  }
  kind.enrich(self.client, self.repository(), keys, out)
  out
}

///|
async fn Context::number(self : Context, kind : @ops.Ticket) -> Int32 {
  let input = self.args.value("number")
  if input is Some(raw) {
    let n = raw.strip_prefix("#").unwrap_or(raw[:]).to_owned()
    if n =~ re"^[0-9]+$" || kind == Issue {
      return @cli.positive(n, "number")
    }
  }
  let branch = match input {
    Some(b) => b
    None => self.app.io.current_branch()
  }
  let pull = @ops.find_pull(self.client, self.repository(), branch)
  @cli.positive(@ops.text(pull, "number"), "number")
}

///|
async fn Context::ticket_view(
  self : Context,
  kind : @ops.Ticket,
  number : Int32,
) -> Unit {
  let repo = self.repository()
  let data = ticket_fields(kind.view(self.client, repo, number))
  let keys = self.args.csv("json")
  kind.enrich(self.client, repo, keys, [data])
  if self.args.flag("comments") || keys.contains("comments") {
    self.comments(data, number)
  }
  self.show(data, row => ticket_view(row, kind))
}

///|
async fn Context::comments(self : Context, data : Json, number : Int32) -> Unit {
  let repo = self.repository()
  if data is Object(obj) {
    let comments = @ops.collect(
      self.client,
      @http.Request::get("repos/\{repo.slug()}/issues/\{number}/comments"),
      @int.MAX_VALUE,
    )
    obj["comments"] = Json::array(
      comments.map(fn(row) {
        let fields = common_fields(row)
        fields["author"] = @ops.field(row, "user")
        Json::object(fields)
      }),
    )
  }
}

///|
async fn Context::tickets(
  self : Context,
  kind : @ops.Ticket,
  action : String,
) -> Unit {
  let repo = self.repository()
  let args = self.args
  match action {
    "list" => return self.ticket_list(kind)
    "create" => return self.create_ticket(kind)
    _ => ()
  }
  let n = self.number(kind)
  if args.flag("web") {
    let route = if kind == Issue { "issues" } else { "pull" }
    let suffix = if action == "checks" {
      "/checks"
    } else if action == "diff" {
      "/files"
    } else {
      ""
    }
    return (self.app.io.open_url)(
      "https://\{repo.host}/\{repo.slug()}/\{route}/\{n}\{suffix}",
    )
  }
  match action {
    "view" => self.ticket_view(kind, n)
    "checks" => self.checks(n)
    "ready" => @ops.ready(self.client, repo, n, undo=args.flag("undo"))
    "checkout" => self.checkout(n)
    "pin" => @ops.TicketChange::apply(Pin, self.client, repo, n)
    "develop" =>
      if args.flag("list") {
        let rows = @ops.issue_branches(self.client, repo, n)
        self.show(Json::array(rows), row => {
          @ops.text(@ops.field(row, "ref"), "name")
        })
      } else {
        let branch = @ops.develop(
          self.client,
          repo,
          n,
          base?=args.value("base"),
          name?=args.value("name"),
        )
        self.app.io.print(branch + "\n")
      }
    "revert" => {
      let fields = self.content()
      fields["draft"] = Json::boolean(args.flag("draft"))
      self.app.io.print(@ops.revert_pull(self.client, repo, n, fields) + "\n")
    }
    "unpin" => @ops.TicketChange::apply(Unpin, self.client, repo, n)
    "delete" => @ops.TicketChange::apply(Delete, self.client, repo, n)
    "transfer" => {
      let destination = @github.Repository::parse(
        args.required("destination"),
        default_host=repo.host,
      )
      @ops.TicketChange::apply(Transfer(destination), self.client, repo, n)
    }
    "update-branch" =>
      @ops.TicketChange::apply(
        UpdateBranch(rebase=args.flag("rebase")),
        self.client,
        repo,
        n,
      )
    "lock" | "unlock" =>
      @ops.lock(
        self.client,
        repo,
        n,
        unlock=action == "unlock",
        reason?=args.value("reason"),
      )
    "edit" => {
      let fields = self.content()
      if args.value("base") is Some(base) {
        fields["base"] = Json::string(base)
      }
      let changes = self.metadata(edit=true)
      let url = if !fields.is_empty() {
        kind.edit(self.client, repo, n, fields)
      } else {
        guard !changes.is_empty() else { raise Failure("no changes requested") }
        @ops.url(kind.view(self.client, repo, n))
      }
      self.apply_metadata(n, changes, url)
      self.app.io.print(url + "\n")
    }
    "close" | "reopen" => {
      let state = if action == "close" { "closed" } else { "open" }
      let fields = { "state": Json::string(state) }
      if args.value("reason") is Some(reason) {
        guard reason is ("completed" | "not planned" | "duplicate") else {
          raise Failure("invalid close reason")
        }
        fields["state_reason"] = Json::string(
          reason.replace_all(old=" ", new="_"),
        )
      }
      if args.value("comment") is Some(body) {
        ignore(@ops.comment(self.client, repo, n, body))
      }
      ignore(kind.edit(self.client, repo, n, fields))
    }
    "comment" =>
      self.app.io.print(@ops.comment(self.client, repo, n, self.body()) + "\n")
    "diff" =>
      if args.flag("name-only") {
        let files = @ops.collect(
          self.client,
          @http.Request::get("\{kind.path(repo)}/\{n}/files"),
          @int.MAX_VALUE,
        )
        for file in files {
          self.app.io.print(@ops.text(file, "filename") + "\n")
        }
      } else {
        (self.app.io.stdout)(
          @ops.diff(self.client, repo, n, patch=args.flag("patch")),
        )
      }
    "merge" => self.merge_pull(n)
    "review" => {
      let event = if args.flag("approve") {
        "APPROVE"
      } else if args.flag("request-changes") {
        "REQUEST_CHANGES"
      } else {
        "COMMENT"
      }
      let fields = self.content()
      if event != "APPROVE" && !fields.contains("body") {
        raise Failure("a review body is required")
      }
      fields["event"] = Json::string(event)
      ignore(
        self.client.request(
          @http.Request::post("\{kind.path(repo)}/\{n}/reviews").body_json(
            Json::object(fields),
          ),
        ),
      )
    }
    _ => raise Failure("unknown issue or pull request action")
  }
}
