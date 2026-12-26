///|
#derive(Eq)
pub(all) enum Ticket {
  Issue
  Pull
}

///|
pub fn Ticket::path(self : Ticket, repo : @github.Repository) -> String {
  let resource = if self == Issue { "issues" } else { "pulls" }
  "repos/\{repo.slug()}/\{resource}"
}

///|
pub async fn Ticket::list(
  self : Ticket,
  client : @github.Client,
  repo : @github.Repository,
  limit : Int32,
  state~ : String,
  head? : String,
  base? : String,
  filters~ : Array[String],
  draft? : Bool,
) -> Array[Json] {
  guard state is ("open" | "closed" | "all") ||
    (self == Pull && state == "merged") else {
    raise Failure("invalid state")
  }
  if !filters.is_empty() {
    let kind = if self == Issue { "issue" } else { "pr" }
    let terms = ["repo:\{repo.slug()}", "is:\{kind}", ..filters]
    if state != "all" {
      terms.push("is:" + state)
    }
    if draft is Some(value) {
      terms.push("draft:" + value.to_string())
    }
    if head is Some(h) {
      terms.push("head:" + h)
    }
    if base is Some(b) {
      terms.push("base:" + b)
    }
    return collect(
      client,
      @http.Request::get("search/issues").query("q", terms.join(" ")),
      limit,
      envelope="items",
    )
  }
  let mut request = @http.Request::get(self.path(repo)).query(
    "state",
    if state == "merged" {
      "closed"
    } else {
      state
    },
  )
  if base is Some(branch) {
    request = request.query("base", branch)
  }
  if head is Some(branch) {
    request = request.query(
      "head",
      if branch.contains(":") {
        branch
      } else {
        "\{repo.owner}:\{branch}"
      },
    )
  }
  collect(client, request, limit, keep=fn(item) {
    if self == Issue {
      return !(item is { "pull_request": _, .. })
    }
    (
      draft is None ||
      (draft is Some(value) && field(item, "draft") == Json::boolean(value))
    ) &&
    (state != "merged" || item is { "merged_at": String(_), .. })
  })
}

///|
pub async fn Ticket::view(
  self : Ticket,
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
  allow_pull~ : Bool = false,
) -> Json {
  let result = client.request(
    @http.Request::get("\{self.path(repo)}/\{number}"),
  )
  if !allow_pull && self == Issue && result is { "pull_request": _, .. } {
    raise Failure("expected an issue, got a pull request")
  }
  guard result is { "number": Number(_), "title": String(_), .. } else {
    raise Failure("invalid issue or pull request response")
  }
  result
}

///|
pub async fn find_pull(
  client : @github.Client,
  repo : @github.Repository,
  branch : String,
) -> Json {
  let rows = Pull.list(client, repo, 1, state="open", head=branch, filters=[])
  rows
  .get(0)
  .unwrap_or_error(Failure("no pull request found for branch " + branch))
}

///|
pub async fn Ticket::create(
  self : Ticket,
  client : @github.Client,
  repo : @github.Repository,
  fields : Map[String, Json],
) -> String {
  url(
    client.request(
      @http.Request::post(self.path(repo)).body_json(Json::object(fields)),
    ),
  )
}

///|
pub async fn Ticket::edit(
  self : Ticket,
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
  fields : Map[String, Json],
) -> String {
  guard !fields.is_empty() else { raise Failure("no changes requested") }
  url(
    client.request(
      @http.Request::patch("\{self.path(repo)}/\{number}").body_json(
        Json::object(fields),
      ),
    ),
  )
}

///|
pub async fn comment(
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
  body : String,
) -> String {
  let endpoint = "\{Issue.path(repo)}/\{number}/comments"
  url(
    client.request(
      @http.Request::post(endpoint).body_json({ "body": Json::string(body) }),
    ),
  )
}

///|
pub async fn diff(
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
  patch~ : Bool,
) -> Bytes {
  let format = if patch { "patch" } else { "diff" }
  let request = @http.Request::get("\{Pull.path(repo)}/\{number}").header(
    "Accept",
    "application/vnd.github.\{format}",
  )
  let reply = client.send(request)
  client.check(reply)
  reply.bytes
}

///|
pub async fn merge(
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
  strategy : String,
  sha? : String,
  subject? : String,
  body? : String,
) -> Unit {
  let fields : Map[String, Json] = { "merge_method": Json::string(strategy) }
  if sha is Some(s) {
    fields["sha"] = Json::string(s)
  }
  if subject is Some(s) {
    fields["commit_title"] = Json::string(s)
  }
  if body is Some(s) {
    fields["commit_message"] = Json::string(s)
  }
  let result = client.request(
    @http.Request::put("\{Pull.path(repo)}/\{number}/merge").body_json(
      Json::object(fields),
    ),
  )
  guard result is { "merged": true, .. } else {
    raise Failure("pull request was not merged")
  }
}
