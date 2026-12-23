///|
pub async fn find_release(
  client : @github.Client,
  repo : @github.Repository,
  tag : String?,
) -> Json? {
  let base = "repos/\{repo.slug()}/releases"
  let path = tag.map(t => "tags/" + @http.percent_encode(t)).unwrap_or("latest")
  let reply = client.send(@http.Request::get(base + "/" + path))
  if reply.status == 404 {
    return None
  }
  client.check(reply)
  let result = reply.json()
  guard result is { "tag_name": String(_), .. } else {
    raise Failure("invalid GitHub release")
  }
  Some(result)
}

///|
pub async fn release(
  client : @github.Client,
  repo : @github.Repository,
  tag : String?,
) -> Json {
  find_release(client, repo, tag).unwrap_or_error(
    Failure("Not Found (HTTP 404)"),
  )
}

///|
pub async fn releases(
  client : @github.Client,
  repo : @github.Repository,
  count : Int32,
  exclude_drafts~ : Bool,
  exclude_prereleases~ : Bool,
) -> Array[Json] {
  collect(client, @http.Request::get("repos/\{repo.slug()}/releases"), count, keep=fn(
    row,
  ) {
    (!exclude_drafts || row is { "draft": false, .. }) &&
    (!exclude_prereleases || row is { "prerelease": false, .. })
  })
}

///|
pub async fn latest_tag(
  client : @github.Client,
  repo : @github.Repository,
) -> String? {
  find_release(client, repo, None).map(row => text(row, "tag_name"))
}

///|
pub async fn update_release(
  client : @github.Client,
  repo : @github.Repository,
  tag : String,
  fields : Map[String, Json],
  create~ : Bool,
) -> String {
  let base = "repos/\{repo.slug()}/releases"
  let req = if create {
    fields["tag_name"] = Json::string(tag)
    @http.Request::post(base)
  } else {
    guard !fields.is_empty() else { raise Failure("no changes requested") }
    let id = text(release(client, repo, Some(tag)), "id")
    guard id =~ re"^[0-9]+$" else { raise Failure("missing release ID") }
    @http.Request::patch(base + "/" + id)
  }
  url(client.request(req.body_json(Json::object(fields))))
}
