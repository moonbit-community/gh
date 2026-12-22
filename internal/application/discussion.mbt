///|
fn discussion_fields(row : Json) -> Json {
  if row is Object(fields) {
    for key in ["labels", "comments"] {
      if fields.get(key) is Some({ "nodes": list, .. }) {
        fields[key] = list
      }
    }
    fields["state"] = Json::string(
      if row is { "closed": true, .. } {
        "CLOSED"
      } else {
        "OPEN"
      },
    )
  }
  row
}

///|
async fn Context::discussions(self : Context, action : String) -> Unit {
  let args = self.args
  let repo = self.repository()
  if action == "list" {
    let rows = @ops.discussions(
      self.client,
      repo,
      args.limit(),
      state=args.value("state").unwrap_or("open"),
      answered=args.flag("answered"),
      author?=args.value("author"),
      category?=args.value("category"),
      after?=args.value("after"),
    )
    return self.show(Json::array(rows.map(discussion_fields)), row => {
      columns([
        @ops.text(row, "number"),
        @ops.text(row, "title"),
        @ops.text(@ops.field(row, "category"), "name"),
        @ops.text(row, "updatedAt"),
      ])
    })
  }
  let number = args.value("number").map(n => @cli.positive(n, "number"))
  if action == "view" {
    let comments = if args.flag("comments") ||
      args.csv("json").contains("comments") {
      args.limit()
    } else {
      0
    }
    let row = @ops.discussion(
      self.client,
      repo,
      number.unwrap_or_error(Failure("missing number")),
      comments~,
    )
    return self.show(discussion_fields(row), row => ticket_view(row, Issue))
  }
  let fields = self.content()
  let category = args.value("category")
  if action == "create" &&
    (category is None || !fields.contains("title") || !fields.contains("body")) {
    raise Failure("provide --category, --title and --body")
  }
  guard !fields.is_empty() || category is Some(_) else {
    raise Failure("no changes requested")
  }
  self.app.io.print(
    @ops.change_discussion(
      self.client,
      repo,
      number,
      fields,
      category?,
      comment=action == "comment",
    ) +
    "\n",
  )
}
