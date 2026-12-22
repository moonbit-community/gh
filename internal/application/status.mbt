///|
async fn Context::status(self : Context) -> Unit {
  let command = self.args.command
  let sections = match command {
    Pull =>
      [
        ("createdBy", "Created by you", "is:pr author:@me"),
        (
          "needsReview", "Requesting a code review from you", "is:pr review-requested:@me",
        ),
      ]
    Issue =>
      [
        ("assigned", "Issues assigned to you", "is:issue assignee:@me"),
        ("mentioned", "Issues mentioning you", "is:issue mentions:@me"),
        ("createdBy", "Issues opened by you", "is:issue author:@me"),
      ]
    _ =>
      [
        ("", "Assigned Issues", "is:issue assignee:@me"),
        ("", "Assigned Pull Requests", "is:pr assignee:@me"),
        ("", "Review Requests", "is:pr review-requested:@me"),
        ("", "Mentions", "mentions:@me"),
      ]
  }
  let scope = ["is:open"]
  if !(command is Status) {
    scope.push("repo:" + self.repository().slug())
  }
  if self.args.value("org") is Some(org) {
    scope.push("org:" + org)
  }
  for slug in self.args.csv("exclude") {
    scope.push("-repo:" + slug)
  }
  let keys = self.args.csv("json")
  let payload : Map[String, Json] = Map([])
  if command is Pull && !keys.is_empty() {
    payload["currentBranch"] = Json::null()
    let branch = self.app.io.current_branch() catch { _ => "" }
    if !branch.is_empty() {
      let rows = @ops.Ticket::list(
        Pull,
        self.client,
        self.repository(),
        1,
        state="open",
        head=branch,
        filters=[],
        draft=false,
      )
      if self.ticket_rows(Pull, rows) is [pull, ..] {
        payload["currentBranch"] = select_fields(pull, keys)
      }
    }
  }
  for entry in sections {
    let (field, title, query) = entry
    let req = @http.Request::get("search/issues")
      .query("q", query + " " + scope.join(" "))
      .query("sort", "updated")
    let rows = @ops.collect(self.client, req, 10, envelope="items")
    if !keys.is_empty() {
      let kind : @ops.Ticket = if command is Pull { Pull } else { Issue }
      let data = self.ticket_rows(kind, rows)
      payload[field] = Json::array(data.map(row => select_fields(row, keys)))
      continue
    }
    if self.args.flag("conflict-status") {
      @ops.Ticket::enrich(
        Pull,
        self.client,
        self.repository(),
        ["mergeable"],
        rows,
      )
    }
    self.app.io.print(title + "\n")
    for row in rows {
      let slug = @ops.text(row, "repository_url").after("/repos/").unwrap_or("")
      let conflict = if row is { "mergeable": "CONFLICTING", .. } {
        " (merge conflicts)"
      } else {
        ""
      }
      self.app.io.print(
        "  \{slug}#\{@ops.text(row,"number")}\t\{clean(@ops.text(row,"title"))}\{conflict}\n",
      )
    }
    self.app.io.print("\n")
  }
  if !keys.is_empty() {
    self.app.json(Json::object(payload), output_filter(self.args))
  }
}
