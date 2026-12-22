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
  if args.flag("web") {
    let base = "https://\{repo.host}/\{repo.slug()}/discussions"
    if action == "view" {
      return (self.app.io.open_url)(
        base + "/" + @http.percent_encode(args.required("number")),
      )
    }
    let terms = args.values("search").copy()
    for key in ["category", "author", "state", "label"] {
      for term in args.csv(key) {
        terms.push(key + ":\"" + term + "\"")
      }
    }
    if args.flag("answered") {
      terms.push("is:answered")
    }
    if args.value("sort") is Some(sort) {
      terms.push("sort:" + sort + "-" + args.value("order").unwrap_or("desc"))
    }
    let suffix = if terms.is_empty() {
      ""
    } else {
      "?discussions_q=" + @http.percent_encode(terms.join(" "))
    }
    return (self.app.io.open_url)(base + suffix)
  }
  if action == "list" {
    let page = @ops.discussions(
      self.client,
      repo,
      args.limit(),
      state=args.value("state").unwrap_or("open"),
      answered=args.flag("answered"),
      author?=args.value("author"),
      category?=args.value("category"),
      after?=args.value("after"),
      sort=args.value("sort").unwrap_or("updated"),
      order=args.value("order").unwrap_or("desc"),
      labels=args.csv("label"),
      search?=args.value("search"),
    )
    let rows = page.nodes.map(discussion_fields)
    let keys = args.csv("json")
    if !keys.is_empty() {
      let out : Map[String, Json] = {
        "discussions": Json::array(rows.map(row => select_fields(row, keys))),
        "totalCount": page.total,
      }
      if page.next is Some(cursor) {
        out["next"] = Json::string(cursor)
      }
      return self.app.json(Json::object(out), output_filter(args))
    }
    return self.show(Json::array(rows), row => {
      columns([
        @ops.text(row, "number"),
        @ops.text(row, "state"),
        clean(@ops.text(row, "title")),
        @ops.text(@ops.field(row, "category"), "name"),
        names(@ops.field(row, "labels"), "name"),
        if row is { "answered": true, .. } {
          "answered"
        } else {
          ""
        },
        @ops.text(row, "updatedAt"),
      ])
    })
  }
  if action == "comment" && args.required("number").has_prefix("DC_") {
    let id = Json::string(args.required("number"))
    if args.flag("delete") {
      guard args.flag("yes") else {
        raise Failure("confirm deletion with --yes")
      }
      ignore(
        self.client.graphql(
          "mutation($id:ID!){deleteDiscussionComment(input:{id:$id}){clientMutationId}}",
          { "id": id },
        ),
      )
      return
    }
    let vars = { "id": id, "body": Json::string(self.body()) }
    let query = if args.flag("edit") {
      "mutation($id:ID!,$body:String!){result:updateDiscussionComment(input:{commentId:$id,body:$body}){comment{url}}}"
    } else {
      let node = self.client.graphql(
        "query($id:ID!){node(id:$id){... on DiscussionComment{discussion{id}}}}",
        { "id": id },
      )
      guard node
        is { "node": { "discussion": { "id": discussion_id, .. }, .. }, .. } else {
        raise Failure("invalid discussion comment")
      }
      vars["discussion"] = discussion_id
      "mutation($id:ID!,$discussion:ID!,$body:String!){result:addDiscussionComment(input:{replyToId:$id,discussionId:$discussion,body:$body}){comment{url}}}"
    }
    let response = self.client.graphql(query, Json::object(vars))
    guard response
      is { "result": { "comment": { "url": String(url), .. }, .. }, .. } else {
      raise Failure("missing comment URL")
    }
    return self.app.io.print(url + "\n")
  }
  if args.flag("edit") || args.flag("delete") {
    raise Failure("provide a discussion comment ID")
  }
  let number = args.value("number").map(n => @cli.positive(n, "number"))
  if action == "view" {
    let comments = if args.flag("comments") ||
      args.csv("json").contains("comments") {
      args.limit()
    } else {
      0
    }
    let order = args.value("order").unwrap_or("newest")
    guard order is ("oldest" | "newest") else {
      raise Failure("invalid comment order")
    }
    let row = @ops.discussion(
      self.client,
      repo,
      number.unwrap_or_error(Failure("missing number")),
      comments~,
      order~,
      after?=args.value("after"),
    )
    return self.show(discussion_fields(row), row => ticket_view(row, Issue))
  }
  let fields = self.content()
  let category = args.value("category")
  if action == "create" &&
    (category is None || !fields.contains("title") || !fields.contains("body")) {
    raise Failure("provide --category, --title and --body")
  }
  let add = args.csv(if action == "create" { "label" } else { "add-label" })
  let remove = args.csv("remove-label")
  guard !fields.is_empty() ||
    category is Some(_) ||
    !add.is_empty() ||
    !remove.is_empty() else {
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
      add~,
      remove~,
    ) +
    "\n",
  )
}
