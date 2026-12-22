///|
pub async fn ready(
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
  undo~ : Bool,
) -> Unit {
  let pull = Pull.view(client, repo, number)
  guard pull is { "node_id": String(id), .. } else {
    raise Failure("missing pull request node ID")
  }
  let action = if undo {
    "convertPullRequestToDraft"
  } else {
    "markPullRequestReadyForReview"
  }
  let query = "mutation ChangeDraft($id:ID!){ \{action}(input:{pullRequestId:$id}){pullRequest{isDraft}} }"
  let data = client.graphql(query, { "id": Json::string(id) })
  guard field(data, action) is { "pullRequest": { "isDraft": draft, .. }, .. } &&
    draft == Json::boolean(undo) else {
    raise Failure("GitHub did not confirm the requested draft state")
  }
}

///|
fn check_bucket(state : String) -> String {
  match state {
    "SUCCESS" | "NEUTRAL" => "pass"
    "SKIPPED" => "skipping"
    "CANCELLED" => "cancel"
    "FAILURE"
    | "ERROR"
    | "TIMED_OUT"
    | "ACTION_REQUIRED"
    | "STARTUP_FAILURE"
    | "STALE" => "fail"
    _ => "pending"
  }
}

///|
fn check_row(node : Json) -> Json {
  let run = node is { "__typename": "CheckRun", .. }
  let suite = field(field(node, "checkSuite"), "workflowRun")
  let state = if run {
    if node is { "conclusion": String(s), .. } {
      s
    } else {
      text(node, "status")
    }
  } else {
    text(node, "state")
  }
  {
    "name": field(node, if run { "name" } else { "context" }),
    "state": Json::string(state),
    "bucket": Json::string(check_bucket(state)),
    "link": field(node, if run { "detailsUrl" } else { "targetUrl" }),
    "description": field(node, "description"),
    "workflow": Json::string(text(field(suite, "workflow"), "name")),
    "event": Json::string(text(suite, "event")),
    "startedAt": field(node, if run { "startedAt" } else { "createdAt" }),
    "completedAt": field(node, "completedAt"),
  }
}

///|
pub async fn checks(
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
  required~ : Bool,
) -> Array[Json] {
  let query =
    #|query Checks($owner:String!, $repo:String!, $number:Int!, $after:String) {
    #|  repository(owner:$owner,name:$repo) {
    #|    pullRequest(number:$number) {
    #|      commits(last:1) { nodes { commit { statusCheckRollup {
    #|        contexts(first:100,after:$after) {
    #|          pageInfo { hasNextPage endCursor }
    #|          nodes {
    #|            __typename
    #|            ... on CheckRun {
    #|              name status conclusion detailsUrl startedAt completedAt
    #|              isRequired(pullRequestNumber:$number)
    #|              checkSuite { workflowRun { event workflow { name } } }
    #|            }
    #|            ... on StatusContext {
    #|              context state description targetUrl createdAt
    #|              isRequired(pullRequestNumber:$number)
    #|            }
    #|          }
    #|        }
    #|      } } } }
    #|    }
    #|  }
    #|}
  let vars : Map[String, Json] = {
    "owner": Json::string(repo.owner),
    "repo": Json::string(repo.name),
    "number": Json(number),
  }
  let result = []
  for ;; {
    let data = client.graphql(query, Json::object(vars))
    guard data
      is {
        "repository": {
          "pullRequest": {
            "commits": {
              "nodes": [{ "commit": { "statusCheckRollup": rollup, .. }, .. }],
              ..
            },
            ..
          },
          ..
        },
        ..
      } else {
      raise Failure("missing pull request checks")
    }
    if rollup is Null {
      break
    }
    guard rollup
      is { "contexts": { "nodes": Array(nodes), "pageInfo": info, .. }, .. } else {
      raise Failure("missing check contexts")
    }
    for node in nodes {
      if !required || node is { "isRequired": true, .. } {
        result.push(check_row(node))
      }
    }
    guard info is { "hasNextPage": true, "endCursor": String(next), .. } else {
      break
    }
    guard vars.get("after") != Some(Json::string(next)) else {
      raise Failure("pagination cycle")
    }
    vars["after"] = Json::string(next)
  }
  result
}
