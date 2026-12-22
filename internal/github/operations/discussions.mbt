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
) -> Array[Json] {
  let query =
    $|query Discussions($owner:String!,$name:String!,$first:Int!,$after:String,$states:[DiscussionState!],$answered:Boolean) {
    $|  repository(owner:$owner,name:$name) {
    $|    discussions(first:$first,after:$after,states:$states,answered:$answered) {
    $|      pageInfo {hasNextPage endCursor} nodes {\{DISCUSSION_FIELDS}}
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
  connection(client, query, vars, ["repository", "discussions"], count, keep=fn(
    row,
  ) {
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
) -> Json {
  let section = if comments > 0 {
    "comments(last:\{comments.min(100)}){nodes{id url body author{login} createdAt updatedAt}}"
  } else {
    ""
  }
  let query =
    $|query Discussion($owner:String!,$name:String!,$number:Int!) {
    $| repository(owner:$owner,name:$name) {discussion(number:$number){\{DISCUSSION_FIELDS} \{section}}}
    $|}
  let vars = repo_variables(repo)
  vars["number"] = Json(number)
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
  let query = "mutation Change($input:\{input_type}!){\{op}(input:$input){\{child}{url}}}"
  let data = client.graphql(query, { "input": Json::object(fields) })
  guard field(field(data, op), child) is { "url": String(url), .. } else {
    raise Failure("missing discussion URL")
  }
  url
}
