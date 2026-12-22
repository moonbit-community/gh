///|
pub async fn auto_merge(
  client : @github.Client,
  repo : @github.Repository,
  n : Int32,
  disable~ : Bool,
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
    ("enablePullRequestAutoMerge", "EnablePullRequestAutoMergeInput")
  }
  let query = "mutation AutoMerge($input:\{ty}!){result:\{op}(input:$input){pullRequest{id}}}"
  guard client.graphql(query, { "input": Json::object(input) })
    is { "result": { "pullRequest": { "id": String(value), .. }, .. }, .. } &&
    value == id else {
    raise Failure("GitHub did not confirm auto-merge")
  }
}
