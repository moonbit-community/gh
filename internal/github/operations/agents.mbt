///|
pub async fn agent_request(
  client : @github.Client,
  req : @http.Request,
) -> @github.Reply {
  let reply = client.send(
    req
    .header("Copilot-Integration-Id", "copilot-4-cli")
    .header("X-GitHub-Api-Version", "2026-01-09"),
  )
  client.check(reply)
  reply
}

///|
pub async fn agent_sessions(
  client : @github.Client,
  limit : Int32,
) -> Array[Json] {
  let sessions = []
  let seen : Map[String, Bool] = Map([])
  for page = 1; ; page = page + 1 {
    let request = @http.Request::get("agents/sessions")
      .query("page_size", "50")
      .query("page_number", page.to_string())
      .query("sort", "last_updated_at,desc")
    guard agent_request(client, request).json()
      is { "sessions": Array(rows), .. } else {
      raise Failure("invalid agent session list")
    }
    let count = sessions.length()
    for row in rows {
      let key = text(row, "resource_id")
      if !key.is_empty() && seen.contains(key) {
        continue
      }
      seen[key] = true
      sessions.push(row)
      if sessions.length() == limit {
        return sessions
      }
    }
    if rows.length() < 50 || sessions.length() == count {
      return sessions
    }
  }
}

///|
pub async fn session_resources(
  client : @github.Client,
  rows : Array[Json],
) -> Map[String, Json] {
  let ids : Map[String, Bool] = Map([])
  for row in rows {
    if row is { "resource_global_id": String(id), .. } && !id.is_empty() {
      ids[id] = true
    }
    if row is { "user_id": Number(_) as id, .. } {
      ids[@base64.encode(@utf8.encode("04:User" + id.stringify()))] = true
    }
  }
  let resources = Map([])
  if !ids.is_empty() {
    let keys = ids.keys().collect()
    let query = "query AgentResources($ids:[ID!]!) {nodes(ids:$ids){ ... on PullRequest { id number url title state repository { nameWithOwner } } ... on User { databaseId login } }}"
    let data = client.graphql(query, { "ids": @json.to_json(keys) })
    guard data is { "nodes": Array(nodes), .. } else {
      raise Failure("missing agent resources")
    }
    for i, node in nodes {
      if keys.get(i) is Some(key) {
        resources[key] = node
      }
      if node is { "databaseId": Number(_) as n, .. } {
        resources[n.stringify()] = node
      }
    }
  }
  resources
}
