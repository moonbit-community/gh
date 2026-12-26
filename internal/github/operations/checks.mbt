///|
pub async fn ready(client : @github.Client, pull : Json, undo~ : Bool) -> Unit {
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
    "SUCCESS" => "pass"
    "SKIPPED" | "NEUTRAL" => "skipping"
    "CANCELLED" => "cancel"
    "FAILURE" | "ERROR" | "TIMED_OUT" | "ACTION_REQUIRED" => "fail"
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
    "description": Json::string(text(node, "description")),
    "workflow": Json::string(text(field(suite, "workflow"), "name")),
    "event": Json::string(text(suite, "event")),
    "startedAt": field(node, if run { "startedAt" } else { "createdAt" }),
    "completedAt": field(node, "completedAt"),
  }
}

///|
pub(all) enum CheckResult {
  NoChecks(branch~ : String, filtered~ : Bool)
  Checks(Array[Json])
}

///|
pub async fn checks(
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
  required~ : Bool,
) -> CheckResult {
  let query =
    #|query Checks($owner:String!, $repo:String!, $number:Int!, $after:String) {
    #|  repository(owner:$owner,name:$repo) {
    #|    pullRequest(number:$number) {
    #|      headRefName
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
  let contexts = []
  let mut branch = ""
  for ;; {
    let data = client.graphql(query, Json::object(vars))
    let pull = field(field(data, "repository"), "pullRequest")
    branch = text(pull, "headRefName")
    if pull is { "commits": { "nodes": [], .. }, .. } {
      raise Failure("no commit found on the pull request")
    }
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
    contexts.append(nodes)
    guard info is { "hasNextPage": true, "endCursor": String(next), .. } else {
      break
    }
    guard vars.get("after") != Some(Json::string(next)) else {
      raise Failure("pagination cycle")
    }
    vars["after"] = Json::string(next)
  }
  // A re-run supersedes only the same check, workflow and event. Apply
  // --required after selecting the latest run, including across pages.
  // An unstarted rerun has no timestamp. Keep it pending rather than
  // reporting a previous success while GitHub schedules the new run.
  fn priority(node : Json) -> (Bool, String) {
    let start = text(node, "startedAt")
    let waiting = start.is_empty() &&
      node is { "__typename": "CheckRun", "status": String(status), .. } &&
      status != "COMPLETED"
    (waiting, start)
  }
  contexts.sort_by((a, b) => priority(b).compare(priority(a)))
  let seen = Set([])
  let result = []
  for node in contexts {
    let row = check_row(node)
    let key = (
      text(node, "__typename"),
      text(row, "name"),
      text(row, "workflow"),
      text(row, "event"),
    )
    if seen.contains(key) {
      continue
    }
    seen.insert(key)
    if !required || node is { "isRequired": true, .. } {
      result.push(row)
    }
  }
  guard !result.is_empty() else {
    return NoChecks(branch~, filtered=!contexts.is_empty())
  }
  Checks(result)
}
