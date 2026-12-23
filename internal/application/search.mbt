///|
fn qualifiers(kind : String) -> Array[String] {
  match kind {
    "issues" | "prs" =>
      [
        "app",
        "reactions",
        "team-mentions",
        "assignee",
        "author",
        "closed",
        "commenter",
        "comments",
        "created",
        "interactions",
        "involves",
        "label",
        "language",
        "match",
        "mentions",
        "milestone",
        "owner",
        "project",
        "state",
        "updated",
        "visibility",
        ..if kind == "prs" {
          [
            "checks", "base", "head", "review", "review-requested", "reviewed-by",
            "merged-at",
          ]
        } else {
          ["search-type"]
        },
      ]
    "repos" =>
      [
        "followers", "good-first-issues", "help-wanted-issues", "include-forks",
        "number-topics", "created", "forks", "language", "license", "match", "owner",
        "size", "stars", "topic", "updated", "visibility",
      ]
    "commits" =>
      [
        "visibility", "author", "author-date", "author-email", "author-name", "committer",
        "committer-date", "committer-email", "committer-name", "hash", "owner", "parent",
        "tree",
      ]
    _ => ["extension", "filename", "language", "match", "owner", "size"]
  }
}

///|
fn search_fields(item : Json, kind : String) -> Json {
  let fields = common_fields(item)
  match kind {
    "issues" | "prs" => {
      fields["isPullRequest"] = Json::boolean(item is { "pull_request": _, .. })
      fields["isDraft"] = @ops.field(item, "draft")
      fields["author"] = @ops.field(item, "user")
      fields["isLocked"] = @ops.field(item, "locked")
      fields["commentsCount"] = @ops.field(item, "comments")
      let path = @ops.text(item, "repository_url")
      if path.after("/repos/") is Some(slug) &&
        slug.split_once("/") is Some((_, name)) {
        fields["repository"] = {
          "name": Json::string(name.to_owned()),
          "nameWithOwner": Json::string(slug.to_owned()),
        }
      }
    }
    "repos" =>
      for
        (name, key) in [
          ("isArchived", "archived"),
          ("isDisabled", "disabled"),
          ("isFork", "fork"),
          ("isPrivate", "private"),
        ] {
        fields[name] = @ops.field(item, key)
      }
    _ => ()
  }
  Json::object(fields)
}

///|
async fn Context::search(self : Context, kind : String) -> Unit {
  let args = self.args
  let terms = args.values("query").copy()
  if kind == "issues" && !args.flag("include-prs") {
    terms.push("is:issue")
  }
  if kind == "prs" {
    terms.push("is:pr")
  }
  for key in ["draft", "archived", "fork", "merge"] {
    if args.flag_value(key) is Some(value) {
      terms.push(key + ":" + value.to_string())
    }
  }
  if args.flag_value("locked") is Some(value) {
    terms.push(if value { "is:locked" } else { "is:unlocked" })
  }
  for key in ["assignee", "label", "milestone", "project"] {
    if args.flag("no-" + key) {
      terms.push("no:" + key)
    }
  }
  if args.flag_value("merged") is Some(value) {
    terms.push(if value { "is:merged" } else { "is:unmerged" })
  }
  for key in ["repo", ..qualifiers(kind)] {
    if key == "search-type" {
      continue
    }
    let qualifier = match key {
      "app" => "author"
      "include-forks" => "fork"
      "checks" => "status"
      "number-topics" => "topics"
      "match" => "in"
      "owner" => "user"
      "merged-at" => "merged"
      "updated" if kind == "repos" => "pushed"
      _ => key
    }
    for term in args.values(key) {
      let term = if key == "app" { "app/" + term } else { term }
      let term = if term.contains(" ") { "\"\{term}\"" } else { term }
      terms.push("\{qualifier}:\{term}")
    }
  }
  guard !terms.is_empty() else {
    raise Failure("provide a search query or filter")
  }
  let endpoint = match kind {
    "prs" => "issues"
    "repos" => "repositories"
    _ => kind
  }
  let mut req = @http.Request::get("search/" + endpoint).query(
    "q",
    terms.join(" "),
  )
  for key in ["sort", "order"] {
    if args.value(key) is Some(v) {
      req = req.query(key, v)
    }
  }
  if args.value("search-type") is Some(mode) && mode != "lexical" {
    guard mode is ("semantic" | "hybrid") else {
      raise Failure("invalid search type")
    }
    req = req.query("search_type", mode)
  }
  if args.flag("web") {
    let params = [
      "q=" + @http.percent_encode(terms.join(" ")),
      "type=" + endpoint,
    ]
    for key in ["sort", "order", "search-type"] {
      if args.value(key) is Some(value) {
        let name = match key {
          "sort" => "s"
          "order" => "o"
          _ => "search_type"
        }
        params.push(name + "=" + @http.percent_encode(value))
      }
    }
    return (self.app.io.open_url)(
      "https://\{self.client.host}/search?" + params.join("&"),
    )
  }
  let rows = @ops.collect(
    self.client,
    req,
    args.limit(),
    envelope="items",
    search_query=terms.join(" "),
  ) catch {
    @ops.InvalidQuery(query, detail) =>
      raise Diagnostic(
        "Invalid search query " +
        Json::string(query).stringify() +
        ".\n" +
        detail,
      )
    err => raise err
  }
  self.show(Json::array(rows.map(row => search_fields(row, kind))), fn(row) {
    match kind {
      "repos" =>
        columns(
          [
            for key in ["fullName", "description", "visibility", "updatedAt"] => {
              @ops.text(row, key)
            }
          ],
        )
      "code" =>
        columns([
          @ops.text(@ops.field(row, "repository"), "full_name"),
          @ops.text(row, "path"),
        ])
      "commits" =>
        columns([
          @ops.text(@ops.field(row, "repository"), "full_name"),
          @ops.text(row, "sha"),
          @ops.text(@ops.field(row, "commit"), "message"),
        ])
      _ =>
        columns([
          @ops.text(@ops.field(row, "repository"), "nameWithOwner"),
          @ops.text(row, "number"),
          @ops.text(row, "state"),
          @ops.text(row, "title"),
          names(@ops.field(row, "labels"), "name"),
          @ops.text(row, "updatedAt"),
        ])
    }
  })
}
