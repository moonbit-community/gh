///|
pub async fn merge_graphql(
  client : @github.Client,
  repo : @github.Repository,
  n : Int32,
  disable~ : Bool,
  direct~ : Bool,
  email? : String,
  method_~ : String,
  sha? : String,
  subject? : String,
  body? : String,
) -> Unit {
  let row = Pull.view(client, repo, n)
  guard row is { "node_id": String(id), .. } else {
    raise Failure("missing pull request ID")
  }
  let input = { "pullRequestId": Json::string(id) }
  let (op, ty) = if disable {
    ("disablePullRequestAutoMerge", "DisablePullRequestAutoMergeInput")
  } else {
    input["mergeMethod"] = Json::string(method_.to_upper())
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
