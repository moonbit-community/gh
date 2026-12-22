///|
pub async fn repository(
  client : @github.Client,
  repo : @github.Repository,
) -> Json {
  let data = client.request(@http.Request::get("repos/" + repo.slug()))
  guard data is { "full_name": String(_), .. } else {
    raise Failure("invalid GitHub repository response")
  }
  data
}

///|
pub async fn repositories(
  client : @github.Client,
  owner : String?,
  limit : Int32,
  visibility? : String,
  forks~ : Bool,
  source~ : Bool,
  archived~ : Bool?,
  topics~ : Array[String],
  language? : String,
) -> Array[Json] {
  let path = match owner {
    Some(name) => "users/\{@http.percent_encode(name)}/repos"
    None => "user/repos"
  }
  let mut req = @http.Request::get(path).query("sort", "updated")
  if owner is None {
    req = req.query("affiliation", "owner")
  }
  collect(client, req, limit, keep=fn(row) {
    (!forks || row is { "fork": true, .. }) &&
    (!source || row is { "fork": false, .. }) &&
    (
      archived is None ||
      archived.map(v => Json::boolean(v)) == Some(field(row, "archived"))
    ) &&
    (
      topics.is_empty() ||
      (
        row is { "topics": Array(items), .. } &&
        topics.all(t => items.contains(Json::string(t)))
      )
    ) &&
    (visibility is None || visibility == Some(text(row, "visibility"))) &&
    (
      language is None ||
      language.map(s => s.to_lower()) == Some(text(row, "language").to_lower())
    )
  })
}
