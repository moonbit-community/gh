///|
const DISCUSSION_FIELDS = "id number title body url createdAt updatedAt locked closed closedAt stateReason answered:isAnswered answerChosenAt answerChosenBy{login} author{login} category{id name slug} labels(first:100){nodes{id name color description}}"

///|
fn repo_variables(repo : @github.Repository) -> Map[String, Json] {
  { "owner": Json::string(repo.owner), "name": Json::string(repo.name) }
}

///|
pub async fn discussions(
  client : @github.Client,
  repo : @github.Repository,
  count : Int32,
  state~ : String,
  category? : String,
  author? : String,
  answered~ : Bool,
  after? : String,
  sort~ : String,
  order~ : String,
  labels~ : Array[String],
  search? : String,
) -> Connection {
  guard sort is ("created" | "updated") && order is ("asc" | "desc") else {
    raise Failure("invalid discussion sort or order")
  }
  let field_name = sort.to_upper() + "_AT"
  let direction = order.to_upper()
  let query =
    $|query Discussions($owner:String!,$name:String!,$first:Int!,$after:String,$states:[DiscussionState!],$answered:Boolean) {
    $|  repository(owner:$owner,name:$name) {
    $|    discussions(first:$first,after:$after,states:$states,answered:$answered,orderBy:{field:\{field_name},direction:\{direction}}) {
    $|      totalCount pageInfo {hasNextPage endCursor} nodes {\{DISCUSSION_FIELDS}}
    $|    }
    $|  }
    $|}
  let vars = repo_variables(repo)
  guard state is ("open" | "closed" | "all") else {
    raise Failure("invalid state")
  }
  if state != "all" {
    vars["states"] = [Json::string(state.to_upper())]
  }
  if answered {
    vars["answered"] = true
  }
  if after is Some(cursor) {
    vars["after"] = Json::string(cursor)
  }
  let (query, vars, path) = if search is Some(_) || !labels.is_empty() {
    let terms = [
      "repo:" + repo.slug(),
      search.unwrap_or(""),
      "sort:" + sort + "-" + order,
    ]
    for name in labels {
      terms.push("label:\"" + name + "\"")
    }
    if state != "all" {
      terms.push("is:" + state)
    }
    if answered {
      terms.push("is:answered")
    }
    if author is Some(login) {
      terms.push("author:" + login)
    }
    if category is Some(name) {
      terms.push("category:\"" + name + "\"")
    }
    let params = { "q": Json::string(terms.join(" ")) }
    if after is Some(cursor) {
      params["after"] = Json::string(cursor)
    }
    (
      "query($q:String!,$first:Int!,$after:String){search(query:$q,type:DISCUSSION,first:$first,after:$after){totalCount:discussionCount pageInfo{hasNextPage endCursor} nodes{... on Discussion{\{DISCUSSION_FIELDS}}}}}",
      params,
      ["search"],
    )
  } else {
    (query, vars, ["repository", "discussions"])
  }
  connection(client, query, vars, path, count, keep=fn(row) {
    let cat = field(row, "category")
    (
      category is None ||
      category == Some(text(cat, "name")) ||
      category == Some(text(cat, "slug"))
    ) &&
    (author is None || author == Some(text(field(row, "author"), "login")))
  })
}

///|
pub async fn discussion(
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
  comments~ : Int32 = 0,
  order~ : String = "newest",
  after? : String,
) -> Json {
  let section = if comments > 0 {
    let page = if order == "oldest" {
      "first:\{comments.min(100)},after:$cursor"
    } else {
      "last:\{comments.min(100)},before:$cursor"
    }
    "comments(\{page}){nodes{id url body author{login} createdAt updatedAt}}"
  } else {
    ""
  }
  let param = if comments > 0 { ",$cursor:String" } else { "" }
  let query =
    $|query Discussion($owner:String!,$name:String!,$number:Int!\{param}) {
    $| repository(owner:$owner,name:$name) {discussion(number:$number){\{DISCUSSION_FIELDS} \{section}}}
    $|}
  let vars = repo_variables(repo)
  vars["number"] = Json(number)
  if after is Some(cursor) {
    vars["cursor"] = Json::string(cursor)
  }
  let result = client.graphql(query, Json::object(vars))
  guard result is { "repository": { "discussion": Object(data), .. }, .. } else {
    raise Failure("discussion not found")
  }
  Json::object(data)
}

///|
pub async fn change_discussion(
  client : @github.Client,
  repo : @github.Repository,
  number : Int32?,
  fields : Map[String, Json],
  category? : String,
  comment~ : Bool,
  add~ : Array[String],
  remove~ : Array[String],
) -> String {
  let (op, input_type, child) = if number is Some(n) {
    let row = discussion(client, repo, n)
    fields["discussionId"] = field(row, "id")
    if comment {
      ("addDiscussionComment", "AddDiscussionCommentInput", "comment")
    } else {
      ("updateDiscussion", "UpdateDiscussionInput", "discussion")
    }
  } else {
    ("createDiscussion", "CreateDiscussionInput", "discussion")
  }
  if category is Some(name) {
    let result = client.graphql(
      "query Categories($owner:String!,$name:String!){repository(owner:$owner,name:$name){id discussionCategories(first:100){nodes{id name slug}}}}",
      Json::object(repo_variables(repo)),
    )
    guard result
      is {
        "repository": {
          "id": id,
          "discussionCategories": { "nodes": Array(categories), .. },
          ..
        },
        ..
      } else {
      raise Failure("missing discussion categories")
    }
    guard categories
      .iter()
      .filter(c => text(c, "name") == name || text(c, "slug") == name)
      .next()
      is Some(cat) else {
      raise Failure("unknown discussion category")
    }
    if number is None {
      fields["repositoryId"] = id
    }
    fields["categoryId"] = field(cat, "id")
  }
  let node = if fields.length() == 1 && number is Some(n) && !comment {
    discussion(client, repo, n)
  } else {
    let query = "mutation Change($input:\{input_type}!){\{op}(input:$input){\{child}{id url}}}"
    let data = client.graphql(query, { "input": Json::object(fields) })
    field(field(data, op), child)
  }
  guard node is { "url": String(url), .. } else {
    raise Failure("missing discussion URL")
  }
  for
    (op, input, names) in [
      ("addLabelsToLabelable", "AddLabelsToLabelableInput", add),
      ("removeLabelsFromLabelable", "RemoveLabelsFromLabelableInput", remove),
    ] {
    if names.is_empty() {
      continue
    }
    let ids = []
    for name in names {
      let data = client.request(
        @http.Request::get(
          "repos/" + repo.slug() + "/labels/" + @http.percent_encode(name),
        ),
      )
      ids.push(field(data, "node_id"))
    }
    ignore(
      client.graphql(
        "mutation($input:\{input}!){\{op}(input:$input){clientMutationId}}",
        {
          "input": {
            "labelableId": field(node, "id"),
            "labelIds": Json::array(ids),
          },
        },
      ),
    )
  }
  url
}
