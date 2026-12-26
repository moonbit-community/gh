///|
fn ticket_fields(row : Json) -> Json {
  let out = common_fields(row)
  out["id"] = @ops.field(row, "node_id")
  out["author"] = @ops.field(row, "user")
  out["isDraft"] = @ops.field(row, "draft")
  out["closed"] = Json::boolean(row is { "state": "closed", .. })
  let merged = row is { "merged_at": String(_), .. } ||
    row is { "pull_request": { "merged_at": String(_), .. }, .. }
  if row is { "pull_request": { "merged_at": date, .. }, .. } {
    out["mergedAt"] = date
  }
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
        for (key, kind) in names if reactions.get(key) is Some(Number(n, ..)) &&
        n > 0 => {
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
    let branch = @ops.text(row, "headRefName")
    let label = @ops.text(@ops.field(row, "head"), "label")
    let cross = @ops.text(
        @ops.field(@ops.field(row, "head"), "repo"),
        "full_name",
      ) !=
      @ops.text(@ops.field(@ops.field(row, "base"), "repo"), "full_name")
    columns([
      id,
      title,
      if cross && !label.is_empty() {
        label
      } else if row
        is {
          "isCrossRepository": true,
          "headRepositoryOwner": { "login": String(login), .. },
          ..
        } {
        login + ":" + branch
      } else {
        branch
      },
      status,
      @ops.text(row, "createdAt"),
    ])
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
fn reviewers(row : Json) -> String {
  let states : Map[String, String] = Map([])
  if row is { "reviews": Array(reviews), .. } {
    for review in reviews {
      let name = @ops.text(@ops.field(review, "author"), "login")
      if name == @ops.text(@ops.field(row, "author"), "login") {
        continue
      }
      let display = if name.is_empty() { "ghost" } else { name }
      states[display] = match @ops.text(review, "state") {
        "APPROVED" => "Approved"
        "CHANGES_REQUESTED" => "Changes requested"
        "PENDING" => ""
        _ => "Commented"
      }
    }
  }
  if row is { "reviewRequests": Array(requests), .. } {
    for request in requests {
      let name = if request is { "login": String(name), .. } {
        name
      } else {
        @ops.text(request, "name")
      }
      states[name] = "Requested"
    }
  }
  let names = states.keys().collect()
  names.sort_by(String::lexical_compare)
  let done = []
  let requested = []
  for name in names {
    let state = states[name]
    if !state.is_empty() {
      let list = if state == "Requested" { requested } else { done }
      list.push("\{name} (\{state})")
    }
  }
  done.append(requested)
  done.join(", ")
}

///|
fn ticket_view(row : Json, kind : @ops.Ticket) -> String {
  let lines = [
    "title:\t" + @ops.text(row, "title"),
    "state:\t" +
    (if row is { "isDraft": true, "state": "OPEN", .. } {
      "DRAFT"
    } else {
      @ops.text(row, "state")
    }),
    "author:\t" + @ops.text(@ops.field(row, "author"), "login"),
    "labels:\t" + names(@ops.field(row, "labels"), "name"),
    "assignees:\t" + names(@ops.field(row, "assignees"), "login"),
  ]
  if kind == Pull {
    lines.push("reviewers:\t" + reviewers(row))
    let projects = []
    if row is { "projectItems": Array(items), .. } {
      for item in items {
        let title = @ops.text(@ops.field(item, "project"), "title")
        let status = if item is { "status": { "name": String(s), .. }, .. } {
          s
        } else {
          "No Status"
        }
        projects.push("\{title} (\{status})")
      }
    }
    lines.push("projects:\t" + projects.join(", "))
    lines.push(
      "milestone:\t" + @ops.text(@ops.field(row, "milestone"), "title"),
    )
  }
  lines.push("number:\t" + @ops.text(row, "number"))
  lines.push("url:\t" + @ops.text(row, "url"))
  if kind == Pull {
    lines.push("additions:\t" + @ops.text(row, "additions"))
    lines.push("deletions:\t" + @ops.text(row, "deletions"))
    let auto = if row
      is {
        "autoMergeRequest": {
          "enabledBy": { "login": String(login), .. },
          "mergeMethod": String(method_),
          ..
        },
        ..
      } {
      "enabled\t" + login + "\t" + method_.to_lower()
    } else {
      "disabled"
    }
    lines.push("auto-merge:\t" + auto)
  }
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
  for
    key in [
      "assignee", "author", "label", "milestone", "type", "mention", "app",
    ] {
    for term in args.csv(key) {
      let name = match key {
        "mention" => "mentions"
        "app" => "author"
        _ => key
      }
      let term = if key == "app" { "app/" + term } else { term }
      filters.push("\{name}:\"\{term}\"")
    }
  }
  if args.flag("web") {
    let repo = self.repository()
    let page = if kind == Pull { "pulls" } else { "issues" }
    let state = args.value("state").unwrap_or("open")
    if state != "all" {
      filters.push("is:" + state)
    }
    if args.flag_value("draft") is Some(draft) {
      filters.push("draft:" + draft.to_string())
    }
    for key in ["base", "head"] {
      if args.value(key) is Some(value) {
        filters.push(key + ":" + value)
      }
    }
    return (self.app.io.open_url)(
      "https://\{repo.host}/\{repo.slug()}/\{page}?q=" +
      @http.percent_encode(filters.join(" ")),
    )
  }
  let rows = kind.list(
    self.client,
    self.repository(),
    args.limit(),
    state=args.value("state").unwrap_or("open"),
    base?=args.value("base"),
    head?=args.value("head"),
    filters~,
    draft?=args.flag_value("draft"),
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
  let out = rows.map(ticket_fields)
  let keys = self.args.csv("json")
  if kind == Pull &&
    keys.is_empty() &&
    rows.any(row => row is { "pull_request": _, .. }) {
    keys.append(["headRefName", "isCrossRepository", "headRepositoryOwner"])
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
  let raw = kind.view(self.client, repo, number, allow_pull=true)
  let kind : @ops.Ticket = if raw is { "pull_request": _, .. } {
    Pull
  } else {
    kind
  }
  let data = ticket_fields(raw)
  let keys = self.args.csv("json")
  if self.args.flag("comments") && !keys.contains("comments") {
    keys.push("comments")
  }
  if self.args.value("json") is None && kind == Pull {
    keys.append([
      "reviews", "reviewRequests", "autoMergeRequest", "additions", "deletions",
      "projectItems",
    ])
  }
  kind.enrich(self.client, repo, keys, [data]) catch {
    Failure(msg) if self.args.value("json") is None &&
      msg.to_lower().contains("project") =>
      kind.enrich(self.client, repo, keys.filter(k => k != "projectItems"), [
        data,
      ])
    e => raise e
  }
  self.show(data, row => ticket_view(row, kind))
}

///|
async fn Context::edit_tickets(self : Context, kind : @ops.Ticket) -> Unit {
  let args = self.args
  let repo = self.repository()
  let numbers = if kind == Issue {
    args
    .values("number")
    .map(raw => {
      @cli.positive(
        raw.strip_prefix("#").unwrap_or(raw[:]).to_owned(),
        "number",
      )
    })
  } else {
    [self.number(kind)]
  }
  let original = if args.value("attach") is Some(_) &&
    args.value("body") is None &&
    args.value("body-file") is None {
    @ops.text(kind.view(self.client, repo, numbers[0]), "body")
  } else {
    ""
  }
  let fields = self.content(original~)
  if args.flag("remove-type") {
    fields["type"] = Json::null()
  } else if args.value("type") is Some(name) {
    fields["type"] = Json::string(name)
  }
  if args.value("base") is Some(base) {
    fields["base"] = Json::string(base)
  }
  let changes = self.metadata(edit=true)
  guard !fields.is_empty() || !changes.is_empty() else {
    raise Failure("no changes requested")
  }
  let failed = []
  for n in numbers {
    let url = try {
      let url = if !fields.is_empty() {
        kind.edit(self.client, repo, n, fields)
      } else {
        @ops.url(kind.view(self.client, repo, n))
      }
      self.apply_metadata(n, changes, url)
      url
    } catch {
      Failure(msg) if numbers.length() > 1 => {
        failed.push("#\{n}: \{msg}")
        continue
      }
      e => raise e
    }
    self.app.io.print(url + "\n")
  }
  if !failed.is_empty() {
    raise Failure("could not edit " + failed.join("\n"))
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
    "edit" => return self.edit_tickets(kind)
    _ => ()
  }
  let n = self.number(kind)
  if args.flag("web") {
    let route = if kind == Issue { "issues" } else { "pull" }
    let suffix = if action == "checks" {
      "/checks"
    } else if action == "comment" {
      "#issuecomment-new"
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
    "ready" => {
      let undo = args.flag("undo")
      let row = kind.view(self.client, repo, n)
      if row is { "state": "closed", .. } {
        raise Diagnostic(
          "✗ Pull request \{repo.slug()}#\{n} is closed. Only draft pull requests can be marked as \"ready for review\"",
        )
      }
      let changed = @ops.field(row, "draft") != Json::boolean(undo)
      if changed {
        @ops.ready(self.client, row, undo~)
      }
      let icon = if changed { "✓" } else { "!" }
      let verb = if !changed {
        "already"
      } else if undo {
        "converted to"
      } else {
        "marked as"
      }
      let status = if !undo {
        "ready for review"
      } else if changed {
        "draft"
      } else {
        "in draft"
      }
      (self.app.io.stderr)(
        "\{icon} Pull request \{repo.slug()}#\{n} is \{verb} \"\{status}\"\n",
      )
    }
    "checkout" => self.checkout(n)
    "pin" | "unpin" => {
      let row = kind.view(self.client, repo, n)
      let pin = action == "pin"
      let change : @ops.TicketChange = if pin { Pin } else { Unpin }
      change.apply(self.client, repo, row)
      let verb = if pin { "Pinned" } else { "Unpinned" }
      let title = clean(@ops.text(row, "title"))
      (self.app.io.stderr)("✓ \{verb} issue \{repo.slug()}#\{n} (\{title})\n")
    }
    "develop" =>
      if args.flag("list") {
        let rows = @ops.issue_branches(self.client, repo, n)
        self.show(Json::array(rows), row => {
          @ops.text(@ops.field(row, "ref"), "name")
        })
      } else {
        let target = if args.value("branch-repo") is Some(value) {
          @github.Repository::parse(value, default_host=repo.host)
        } else {
          repo
        }
        guard target.host == repo.host else {
          raise Failure("branch repository must be on the same host")
        }
        let branch = @ops.develop(
          self.client,
          repo,
          n,
          target~,
          base?=args.value("base"),
          name?=args.value("name"),
        )
        if args.flag("checkout") || args.value("worktree") is Some(_) {
          ignore((self.app.io.git)(["check-ref-format", "--branch", branch]))
          ignore(
            (self.app.io.git)([
              "fetch",
              "--",
              self.app.remote_url(target),
              "refs/heads/" + branch,
            ]),
          )
          if args.value("worktree") is Some(path) {
            ignore(
              (self.app.io.git)([
                "worktree", "add", "-b", branch, "--", path, "FETCH_HEAD",
              ]),
            )
          } else {
            ignore((self.app.io.git)(["switch", "-c", branch, "FETCH_HEAD"]))
          }
        }
        self.app.io.print(branch + "\n")
      }
    "revert" => {
      let fields = self.content()
      fields["draft"] = Json::boolean(args.flag("draft"))
      self.app.io.print(@ops.revert_pull(self.client, repo, n, fields) + "\n")
    }
    "delete" =>
      @ops.TicketChange::apply(
        Delete,
        self.client,
        repo,
        kind.view(self.client, repo, n),
      )
    "transfer" => {
      let destination = @github.Repository::parse(
        args.required("destination"),
        default_host=repo.host,
      )
      @ops.TicketChange::apply(
        Transfer(destination),
        self.client,
        repo,
        kind.view(self.client, repo, n),
      )
    }
    "update-branch" =>
      @ops.TicketChange::apply(
        UpdateBranch(rebase=args.flag("rebase")),
        self.client,
        repo,
        kind.view(self.client, repo, n),
      )
    "lock" | "unlock" =>
      @ops.lock(
        self.client,
        repo,
        n,
        unlock=action == "unlock",
        reason?=args.value("reason"),
      )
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
      let current = kind.view(self.client, repo, n)
      let noun = if kind == Issue { "Issue" } else { "Pull request" }
      let title = clean(@ops.text(current, "title"))
      let subject = "\{repo.slug()}#\{n} (\{title})"
      let report = self.app.io.stderr
      if kind == Pull && current is { "merged_at": String(_), .. } {
        let verb = if action == "close" { "closed" } else { "reopened" }
        raise Diagnostic(
          "✗ Pull request \{subject} can't be \{verb} because it was already merged",
        )
      }
      if @ops.text(current, "state") == state {
        return report("! \{noun} \{subject} is already \{state}\n")
      }
      let verb = if action == "close" { "Closed" } else { "Reopened" }
      let message = "✓ \{verb} \{noun.to_lower()} \{subject}\n"
      if args.value("duplicate-of") is Some(value) {
        let other = @ops.issue_reference(repo, value)
        guard other.0.slug() != repo.slug() || other.1 != n else {
          raise Failure("cannot close an issue as a duplicate of itself")
        }
        let duplicate = kind.view(self.client, other.0, other.1)
        if args.value("comment") is Some(body) {
          ignore(@ops.comment(self.client, repo, n, body))
        }
        ignore(
          self.client.graphql(
            "mutation($input:CloseIssueInput!){closeIssue(input:$input){issue{id}}}",
            {
              "input": {
                "issueId": @ops.field(current, "node_id"),
                "stateReason": "DUPLICATE",
                "duplicateIssueId": @ops.field(duplicate, "node_id"),
              },
            },
          ),
        )
        return report(message)
      }
      let cleanup = if args.flag("delete-branch") {
        Some(self.pull_head(n))
      } else {
        None
      }
      if args.value("comment") is Some(body) {
        ignore(@ops.comment(self.client, repo, n, body))
      }
      ignore(kind.edit(self.client, repo, n, fields))
      report(message)
      if cleanup is Some((head, base, oid)) {
        self.delete_merged_branch(repo, head, base, oid)
      }
    }
    "comment" => self.ticket_comment(n)
    "diff" => self.pull_diff(n)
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
