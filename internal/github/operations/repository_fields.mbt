///|
/// The CLI validates the field against the command's catalog. Only a single
/// GraphQL name may reach the query builder, even from a non-CLI caller.
fn repository_selection(keys : Array[String]) -> String raise {
  let fields = []
  for key in keys {
    guard key =~ re"^[A-Za-z][A-Za-z0-9]*$" else {
      raise Failure("invalid repository field")
    }
    let suffix = match key {
      "codeOfConduct" => "{key name url}"
      "contactLinks" => "{about name url}"
      "fundingLinks" => "{platform url}"
      "licenseInfo" => "{key name nickname}"
      "owner" => "{id login}"
      "parent" | "templateRepository" => "{id name owner{id login}}"
      "repositoryTopics" => "(first:100){nodes{topic{name}}}"
      "issueTemplates" => "{name title body about}"
      "pullRequestTemplates" => "{body filename}"
      "labels" => "(first:100){nodes{id color name description}}"
      "languages" => "(first:100){edges{size node{name}}}"
      "primaryLanguage" | "defaultBranchRef" => "{name}"
      "latestRelease" => "{publishedAt tagName name url}"
      "milestones" =>
        "(first:100,states:OPEN){nodes{number title description dueOn}}"
      "assignableUsers" | "mentionableUsers" =>
        "(first:100){nodes{id login name}}"
      "projects" =>
        "(first:100,states:OPEN){nodes{id name number body resourcePath}}"
      "projectsV2" =>
        "(first:100,query:\"is:open\"){nodes{id number title resourcePath closed url}}"
      "watchers" => "{totalCount}"
      "issues" | "pullRequests" => "(states:OPEN){totalCount}"
      _ => ""
    }
    fields.push(key + suffix)
  }
  fields.join(" ")
}

///|
fn export_repository(row : Json) -> Json raise {
  guard row is Object(obj) else { raise Failure("missing repository") }
  let out : Map[String, Json] = Map([])
  for key, value in obj {
    out[key] = match (key, value) {
      (
        "description"
        | "homepageUrl"
        | "mirrorUrl"
        | "securityPolicyUrl"
        | "viewerDefaultCommitEmail"
        | "viewerPermission"
        | "viewerSubscription"
        | "viewerDefaultMergeMethod",
        Null,
      ) => ""
      ("licenseInfo", Object(info)) => {
        if info.get("nickname") is Some(Null) {
          info["nickname"] = ""
        }
        value
      }
      ("repositoryTopics", { "nodes": Array(nodes), .. }) =>
        if nodes.is_empty() {
          Json::null()
        } else {
          Json::array(nodes.map(n => field(n, "topic")))
        }
      ("languages", { "edges": edges, .. }) => edges
      ("projectsV2", { "nodes": nodes, .. }) => { "Nodes": nodes }
      (_, { "nodes": Array(nodes), .. }) => {
        for node in nodes {
          if node is Object(fields) {
            if key == "assignableUsers" || key == "mentionableUsers" {
              fields["databaseId"] = 0
            }
            for name in ["name", "description"] {
              if fields.get(name) is Some(Null) {
                fields[name] = ""
              }
            }
          }
        }
        Json::array(nodes)
      }
      _ => value
    }
  }
  Json::object(out)
}

///|
pub async fn repository_fields(
  client : @github.Client,
  repo : @github.Repository,
  keys : Array[String],
) -> Json {
  let selection = repository_selection(keys)
  let query = "query Repository($owner:String!,$name:String!){repository(owner:$owner,name:$name){\{selection}}}"
  let data = client.graphql(query, Json::object(repo_variables(repo)))
  export_repository(field(data, "repository"))
}

///|
pub async fn repository_list_fields(
  client : @github.Client,
  rows : Array[Json],
  keys : Array[String],
) -> Array[Json] {
  let selection = repository_selection(keys)
  let query = "query Repositories($ids:[ID!]!){nodes(ids:$ids){...on Repository{\{selection}}}}"
  let result = []
  for start = 0; start < rows.length(); start = start + 20 {
    let ids = [
      for row in rows[start:(start + 20).min(rows.length())] => {
        field(row, "node_id")
      }
    ]
    guard client.graphql(query, { "ids": Json::array(ids) })
      is { "nodes": Array(nodes), .. } &&
      nodes.length() == ids.length() else {
      raise Failure("missing repository list fields")
    }
    for node in nodes {
      result.push(export_repository(node))
    }
  }
  result
}
