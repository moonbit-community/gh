///|
pub struct Connection {
  nodes : Array[Json]
  total : Json
  next : String?
}

///|
/// A bounded selection from a GraphQL connection. Request variables belong
/// to one invocation and the caller provides a path through the query result.
pub async fn connection(
  client : @github.Client,
  query : String,
  vars : Map[String, Json],
  path : Array[String],
  count : Int32,
  keep~ : (Json) -> Bool = _ => true,
) -> Connection {
  let mut next = None
  let mut total = Json::null()
  let result = []
  let seen : Map[String, Bool] = Map([])
  while result.length() < count {
    vars["first"] = Json((count - result.length()).min(100))
    let data = client.graphql(query, Json::object(vars))
    let page = path.fold(init=data, fn(row, key) { field(row, key) })
    guard page is { "nodes": Array(items), "pageInfo": info, .. } else {
      raise Failure("invalid GraphQL collection")
    }
    total = field(page, "totalCount")
    next = None
    for row in items {
      if !(row is Null) && keep(row) {
        result.push(row)
        if result.length() >= count {
          break
        }
      }
    }
    guard info is { "hasNextPage": true, .. } else { break }
    guard info is { "endCursor": String(cursor), .. } && !seen.contains(cursor) else {
      raise Failure("invalid GraphQL cursor")
    }
    next = Some(cursor)
    seen[cursor] = true
    vars["after"] = Json::string(cursor)
  }
  { nodes: result, total, next, }
}
