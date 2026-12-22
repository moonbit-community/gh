///|
fn pull_field(name : String) -> String? {
  match name {
    "additions" | "deletions" | "changedFiles" => Some(name)
    "reviewDecision"
    | "mergeStateStatus"
    | "isCrossRepository"
    | "maintainerCanModify"
    | "fullDatabaseId"
    | "mergeable" => Some(name)
    "mergeCommit" | "potentialMergeCommit" => Some(name + "{oid}")
    "headRepository" => Some("headRepository{id name nameWithOwner}")
    "headRepositoryOwner" => Some("headRepositoryOwner{id login}")
    "mergedBy" => Some("mergedBy{login}")
    "autoMergeRequest" =>
      Some(
        "autoMergeRequest{enabledAt enabledBy{login} mergeMethod commitHeadline commitBody}",
      )
    "reviews" | "latestReviews" =>
      Some(
        name +
        "(last:100){nodes{id author{login} authorAssociation body state submittedAt commit{oid} url}}",
      )
    "reviewRequests" =>
      Some(
        "reviewRequests(first:100){nodes{requestedReviewer{__typename ... on User{login} ... on Team{name slug}}}}",
      )
    "commits" =>
      Some(
        "commits(first:100){nodes{commit{oid messageHeadline messageBody authoredDate committedDate authors(first:20){nodes{name email user{login}}}}}}",
      )
    "files" =>
      Some("files(first:100){nodes{path additions deletions changeType}}")
    "statusCheckRollup" =>
      Some(
        "statusCheckRollup{contexts(first:100){nodes{__typename ... on CheckRun{name status conclusion startedAt completedAt detailsUrl checkSuite{workflowRun{workflow{name}}}} ... on StatusContext{context state targetUrl createdAt}}}}",
      )
    "closingIssuesReferences" =>
      Some(
        "closingIssuesReferences(first:100){nodes{id number url repository{nameWithOwner}}}",
      )
    _ => None
  }
}

///|
fn ticket_field(kind : Ticket, key : String) -> String? {
  match key {
    "author" => Some("author{__typename login ... on User{id name}}")
    "labels" => Some("labels(first:100){nodes{id name description color}}")
    "reactionGroups" =>
      Some("reactionGroups{content users:reactors{totalCount}}")
    "projectItems" =>
      Some(
        "projectItems(first:100){nodes{id project{title} status:fieldValueByName(name:\"Status\"){... on ProjectV2ItemFieldSingleSelectValue{id name}}}}",
      )
    _ if kind == Pull => pull_field(key)
    "isPinned" => Some("isPinned")
    "issueType" => Some("issueType{id name description color}")
    "parent" => Some("parent{id number title url}")
    "subIssues" | "blockedBy" | "blocking" | "closedByPullRequestsReferences" =>
      Some(key + "(first:100){nodes{id number title url}}")
    "subIssuesSummary" =>
      Some("subIssuesSummary{total completed percentCompleted}")
    _ => None
  }
}

///|
/// Resolve fields that REST omits with one GraphQL request per batch.
/// Both selections and aliases are controlled here, never interpolated from argv.
pub async fn Ticket::enrich(
  self : Ticket,
  client : @github.Client,
  repo : @github.Repository,
  keys : Array[String],
  rows : Array[Json],
) -> Unit {
  let fields = []
  for key in keys {
    if key is ("additions" | "deletions" | "changedFiles" | "reactionGroups") &&
      rows.all(row => !(field(row, key) is Null)) {
      continue
    }
    if ticket_field(self, key) is Some(field) {
      fields.push(field)
    }
  }
  if fields.is_empty() {
    return
  }
  let operation = if self == Pull { "pullRequest" } else { "issue" }
  for start = 0; start < rows.length(); start = start + 20 {
    let batch = rows[start:(start + 20).min(rows.length())]
    let declarations = ["$owner:String!", "$name:String!"]
    let selections = []
    let vars = repo_variables(repo)
    let labels = [
      for i in 0..<batch.length() => if i == 0 { operation } else { "item\{i}" }
    ]
    for i, row in batch {
      vars["n\{i}"] = field(row, "number")
      declarations.push("$n\{i}:Int!")
      selections.push(
        "\{labels[i]}:\{operation}(number:$n\{i}){\{fields.join(" ")}}",
      )
    }
    let query = "query Details(\{declarations.join(",")}){repository(owner:$owner,name:$name){\{selections.join(" ")}}}"
    let data = client.graphql(query, Json::object(vars))
    for i, row in batch {
      guard field(field(data, "repository"), labels[i]) is Object(details) &&
        row is Object(out) else {
        raise Failure("missing requested issue or pull request fields")
      }
      merge_fields(out, details)
    }
  }
}

///|
fn merge_fields(out : Map[String, Json], pull : Map[String, Json]) -> Unit {
  for name, value in pull {
    out[name] = match (name, value) {
      ("author", { "__typename": "Bot", "login": String(login), .. }) =>
        {
          "login": Json::string(
            "app/" + login.strip_suffix("[bot]").unwrap_or(login[:]).to_owned(),
          ),
          "is_bot": true,
        }
      ("author", Object(_)) =>
        {
          "id": field(value, "id"),
          "login": field(value, "login"),
          "name": Json::string(text(value, "name")),
          "is_bot": false,
        }
      ("labels", { "nodes": Array(items), .. }) => {
        for item in items {
          if item is Object(fields) && fields.get("description") is Some(Null) {
            fields["description"] = ""
          }
        }
        Json::array(items)
      }
      ("reviewRequests", { "nodes": Array(nodes), .. }) =>
        Json::array(nodes.map(n => field(n, "requestedReviewer")))
      ("commits", { "nodes": Array(nodes), .. }) =>
        Json::array(
          nodes.map(fn(n) {
            let commit = field(n, "commit")
            if commit is Object(map) &&
              map.get("authors") is Some({ "nodes": Array(authors), .. }) {
              map["authors"] = Json::array(
                authors.map(fn(author) {
                  {
                    "name": field(author, "name"),
                    "email": field(author, "email"),
                    "login": field(field(author, "user"), "login"),
                  }
                }),
              )
            }
            commit
          }),
        )
      ("statusCheckRollup", { "contexts": { "nodes": Array(nodes), .. }, .. }) =>
        Json::array(
          nodes.map(fn(check) {
            if check is Object(obj) && obj.get("checkSuite") is Some(suite) {
              obj["workflowName"] = field(
                field(field(suite, "workflowRun"), "workflow"),
                "name",
              )
              obj.remove("checkSuite")
            }
            check
          }),
        )
      (_, { "nodes": items, .. }) => items
      ("reviewDecision", Null) => ""
      _ => value
    }
  }
}
