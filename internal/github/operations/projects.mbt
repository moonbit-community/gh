///|
const PROJECT_FIELDS = "id number title url closed public readme shortDescription owner{__typename ... on User{login} ... on Organization{login}} items{totalCount} fields{totalCount}"

///|
pub async fn owner_id(client : @github.Client, owner : String) -> Json {
  let result = if owner == "@me" {
    client.graphql("query Owner {owner: viewer {id}}", Json::empty_object())
  } else {
    client.graphql(
      "query Owner($login:String!){owner:repositoryOwner(login:$login){id}}",
      { "login": Json::string(owner) },
    )
  }
  guard result is { "owner": { "id": String(id), .. }, .. } else {
    raise Failure("unknown project owner")
  }
  Json::string(id)
}

///|
pub async fn projects(
  client : @github.Client,
  owner : String,
  count : Int32,
  closed~ : Bool,
) -> Array[Json] {
  let query =
    $|query Projects($id:ID!,$first:Int!,$after:String) {
    $|  node(id:$id) { ... on ProjectV2Owner {
    $|    projectsV2(first:$first,after:$after) {
    $|      pageInfo {hasNextPage endCursor} nodes {\{PROJECT_FIELDS}}
    $|    }
    $|  }}
    $|}
  connection(
    client,
    query,
    { "id": owner_id(client, owner) },
    ["node", "projectsV2"],
    count,
    keep=row => closed || row is { "closed": false, .. },
  ).nodes
}

///|
pub async fn project(
  client : @github.Client,
  owner : String,
  number : Int32,
) -> Json {
  let query = "query Project($id:ID!,$number:Int!){node(id:$id){... on ProjectV2Owner {projectV2(number:$number){\{PROJECT_FIELDS}}}}}"
  let result = client.graphql(query, {
    "id": owner_id(client, owner),
    "number": Json(number),
  })
  guard result is { "node": { "projectV2": Object(data), .. }, .. } else {
    raise Failure("project not found")
  }
  Json::object(data)
}

///|
pub async fn project_rows(
  client : @github.Client,
  id : Json,
  count : Int32,
  fields~ : Bool,
  filter? : String,
  values~ : Bool = false,
) -> Array[Json] {
  let (key, selection) = if fields {
    (
      "fields", "__typename ... on ProjectV2FieldCommon { id name dataType } ... on ProjectV2SingleSelectField {options{id name}}",
    )
  } else {
    (
      "items", "id type isArchived content{__typename ... on Issue{title body url number repository{nameWithOwner}} ... on PullRequest{title body url number repository{nameWithOwner}} ... on DraftIssue{title body}}",
    )
  }
  let selection = if values {
    selection +
    " fieldValues(first:100){nodes{... on ProjectV2ItemFieldTextValue{text field{... on ProjectV2FieldCommon{id name}}} ... on ProjectV2ItemFieldNumberValue{number field{... on ProjectV2FieldCommon{id name}}} ... on ProjectV2ItemFieldDateValue{date field{... on ProjectV2FieldCommon{id name}}} ... on ProjectV2ItemFieldSingleSelectValue{name field{... on ProjectV2FieldCommon{id name}}} ... on ProjectV2ItemFieldIterationValue{title field{... on ProjectV2FieldCommon{id name}}}}}"
  } else {
    selection
  }
  let vars = { "id": id }
  let (declaration, argument) = if filter is Some(input) {
    vars["filter"] = Json::string(input)
    (",$filter:String", ",query:$filter")
  } else {
    ("", "")
  }
  let query =
    $|query Rows($id:ID!, $first:Int!, $after:String\{declaration}) {
    $|  node(id:$id) {... on ProjectV2 {
    $|    \{key}(first:$first,after:$after\{argument}) {pageInfo {hasNextPage endCursor} nodes {\{selection}}}
    $|  }}
    $|}
  connection(client, query, vars, ["node", key], count).nodes
}

///|
pub async fn save_project(
  client : @github.Client,
  inputs : Map[String, Json],
  create~ : Bool,
) -> Json {
  let (op, input_type) = if create {
    ("createProjectV2", "CreateProjectV2Input")
  } else {
    ("updateProjectV2", "UpdateProjectV2Input")
  }
  let query = "mutation SaveProject($input:\{input_type}!){\{op}(input:$input){projectV2{\{PROJECT_FIELDS}}}}"
  let data = client.graphql(query, { "input": Json::object(inputs) })
  guard field(data, op) is { "projectV2": Object(item), .. } else {
    raise Failure("missing project")
  }
  Json::object(item)
}

///|
pub async fn add_item(
  client : @github.Client,
  project_id : Json,
  url? : String,
  title? : String,
  body? : String,
) -> Json {
  let inputs : Map[String, Json] = { "projectId": project_id }
  let query = if url is Some(url) {
    let data = client.graphql(
      "query Item($url:URI!){resource(url:$url){... on Issue{id} ... on PullRequest{id}}}",
      { "url": Json::string(url) },
    )
    guard data is { "resource": { "id": id, .. }, .. } else {
      raise Failure("expected issue or PR URL")
    }
    inputs["contentId"] = id
    "mutation Add($input:AddProjectV2ItemByIdInput!){result:addProjectV2ItemById(input:$input){item{id type}}}"
  } else {
    inputs["title"] = Json::string(
      title.unwrap_or_error(Failure("missing title")),
    )
    if body is Some(body) {
      inputs["body"] = Json::string(body)
    }
    "mutation Add($input:AddProjectV2DraftIssueInput!){result:addProjectV2DraftIssue(input:$input){item:projectItem{id type}}}"
  }
  let result = client.graphql(query, { "input": Json::object(inputs) })
  guard result is { "result": { "item": Object(row), .. }, .. } else {
    raise Failure("missing project item")
  }
  Json::object(row)
}
