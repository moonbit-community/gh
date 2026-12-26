///|
pub struct MergeTarget {
  id : String
  oid : String
  queue : Bool
  queued : Bool
  ready : Bool
}

///|
pub async fn merge_target(
  client : @github.Client,
  repo : @github.Repository,
  n : Int32,
) -> MergeTarget {
  let vars = repo_variables(repo)
  vars["number"] = Json(n)
  let query =
    #|query MergeTarget($owner:String!,$name:String!,$number:Int!){
    #|  repository(owner:$owner,name:$name){
    #|    pullRequest(number:$number){id headRefOid state isMergeQueueEnabled isInMergeQueue mergeStateStatus}
    #|  }
    #|}
  let data = client.graphql(query, Json::object(vars))
  guard data
    is {
      "repository": {
        "pullRequest": {
          "id": String(id),
          "headRefOid": String(oid),
          "state": "OPEN",
          "isMergeQueueEnabled": enabled,
          ..
        },
        ..
      },
      ..
    } else {
    raise Failure("missing open pull request or merge policy")
  }
  let pr = field(field(data, "repository"), "pullRequest")
  guard oid =~ re"^[0-9a-f]{40}$" && enabled is (true | false) else {
    raise Failure("invalid pull request head or merge policy")
  }
  {
    id,
    oid,
    queue: enabled is true,
    queued: pr is { "isInMergeQueue": true, .. },
    ready: pr is { "mergeStateStatus": "CLEAN" | "HAS_HOOKS" | "UNSTABLE", .. },
  }
}

///|
pub async fn merge_graphql(
  client : @github.Client,
  id : String,
  disable~ : Bool,
  direct~ : Bool,
  email? : String,
  method_? : String,
  sha? : String,
  subject? : String,
  body? : String,
) -> Unit {
  let input = { "pullRequestId": Json::string(id) }
  let (op, ty) = if disable {
    ("disablePullRequestAutoMerge", "DisablePullRequestAutoMergeInput")
  } else {
    if method_ is Some(method_) {
      input["mergeMethod"] = Json::string(method_.to_upper())
    }
    if sha is Some(s) {
      input["expectedHeadOid"] = Json::string(s)
    }
    if subject is Some(s) {
      input["commitHeadline"] = Json::string(s)
    }
    if body is Some(s) {
      input["commitBody"] = Json::string(s)
    }
    if email is Some(value) {
      input["authorEmail"] = Json::string(value)
    }
    if direct {
      ("mergePullRequest", "MergePullRequestInput")
    } else {
      ("enablePullRequestAutoMerge", "EnablePullRequestAutoMergeInput")
    }
  }
  let result = if direct { "id merged" } else { "id" }
  let query = "mutation Merge($input:\{ty}!){result:\{op}(input:$input){pullRequest{\{result}}}}"
  guard client.graphql(query, { "input": Json::object(input) })
    is {
      "result": { "pullRequest": { "id": String(value), .. } as merged, .. },
      ..
    } &&
    value == id &&
    (!direct || merged is { "merged": true, .. }) else {
    raise Failure("GitHub did not confirm the requested merge operation")
  }
}
