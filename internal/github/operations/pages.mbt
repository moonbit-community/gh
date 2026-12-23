///|
/// Fetch a REST collection, counting only the rows that the caller will use.
pub async fn collect(
  client : @github.Client,
  first : @http.Request,
  limit : Int32,
  envelope? : String,
  search_query? : String,
  on_error? : (String, @github.Reply) -> Unit raise,
  keep~ : (Json) -> Bool = _ => true,
) -> Array[Json] {
  let rows = []
  let seen : Map[String, Bool] = Map([])
  let mut request = first.query("per_page", limit.min(100).to_string())
  for ;; {
    guard !seen.contains(request.url) else { raise Failure("pagination cycle") }
    seen[request.url] = true
    let reply = client.send(request)
    if reply.status == 422 &&
      search_query is Some(query) &&
      (reply.json() catch { _ => Json::null() })
      is { "errors": [{ "message": String(detail), .. }, ..], .. } {
      raise InvalidQuery(client.redact(query), client.redact(detail))
    }
    if reply.failed() && on_error is Some(report) {
      report(request.url, reply)
    }
    client.check(reply)
    let body = reply.json()
    let page = if envelope is Some(key) { field(body, key) } else { body }
    guard page is Array(items) else {
      raise Failure("expected a GitHub collection")
    }
    for item in items {
      if keep(item) {
        rows.push(item)
        if rows.length() >= limit {
          return rows
        }
      }
    }
    guard reply.next() is Some(link) else { break }
    request = @http.Request::get(link)
  }
  rows
}

///|
pub fn field(data : Json, key : String) -> Json {
  if data is Object(obj) {
    obj.get(key).unwrap_or(Json::null())
  } else {
    Json::null()
  }
}

///|
pub fn text(data : Json, key : String) -> String {
  match field(data, key) {
    String(s) => s
    Null => ""
    v => v.stringify()
  }
}

///|
pub fn url(data : Json) -> String raise {
  guard data is { "html_url": String(url), .. } && !url.is_empty() else {
    raise Failure("missing URL in GitHub response")
  }
  url
}

///|
pub suberror InvalidQuery {
  InvalidQuery(String, String)
}
