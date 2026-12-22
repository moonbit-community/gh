///|
pub async fn revert_pull(
  client : @github.Client,
  repo : @github.Repository,
  n : Int32,
  fields : Map[String, Json],
) -> String {
  let row = Pull.view(client, repo, n)
  guard row is { "node_id": id, "merged": true, .. } else {
    raise Failure("pull request must be merged")
  }
  fields["pullRequestId"] = id
  let query = "mutation Revert($input:RevertPullRequestInput!){revertPullRequest(input:$input){revertPullRequest{url}}}"
  let data = client.graphql(query, { "input": Json::object(fields) })
  guard data
    is {
      "revertPullRequest": {
        "revertPullRequest": { "url": String(url), .. },
        ..
      },
      ..
    } else {
    raise Failure("missing revert pull request URL")
  }
  url
}

///|
pub async fn issue_branches(
  client : @github.Client,
  repo : @github.Repository,
  n : Int32,
) -> Array[Json] {
  let query =
    #|query Linked($name:String!,$owner:String!,$number:Int!,$first:Int!,$after:String){
    #|  repository(owner:$owner,name:$name){
    #|    issue(number:$number){
    #|      linkedBranches(first:$first,after:$after){
    #|        pageInfo{hasNextPage endCursor} nodes{ref{name repository{nameWithOwner}}}
    #|      }
    #|    }
    #|  }
    #|}
  let vars = repo_variables(repo)
  vars["number"] = Json(n)
  connection(
    client,
    query,
    vars,
    ["repository", "issue", "linkedBranches"],
    1000,
  ).nodes
}

///|
pub async fn develop(
  client : @github.Client,
  repo : @github.Repository,
  n : Int32,
  target~ : @github.Repository,
  base? : String,
  name? : String,
) -> String {
  let issue = Issue.view(client, repo, n)
  let branch = match base {
    Some(s) => s
    None => text(repository(client, target), "default_branch")
  }
  let path = "repos/\{target.slug()}/git/ref/heads/\{@http.percent_encode_path(branch)}"
  guard client.request(@http.Request::get(path))
    is { "object": { "sha": String(sha), .. }, .. } else {
    raise Failure("missing base branch revision")
  }
  let fields = { "issueId": field(issue, "node_id"), "oid": Json::string(sha) }
  if target.slug() != repo.slug() {
    fields["repositoryId"] = field(repository(client, target), "node_id")
  }
  if name is Some(name) {
    fields["name"] = Json::string(name)
  }
  let query = "mutation Develop($input:CreateLinkedBranchInput!){createLinkedBranch(input:$input){linkedBranch{ref{name}}}}"
  let data = client.graphql(query, { "input": Json::object(fields) })
  guard data
    is {
      "createLinkedBranch": {
        "linkedBranch": { "ref": { "name": String(name), .. }, .. },
        ..
      },
      ..
    } else {
    raise Failure("missing branch name")
  }
  name
}
