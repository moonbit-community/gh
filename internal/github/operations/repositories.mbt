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
  let mut req = @http.Request::get(path).query("sort", "pushed")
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

///|
/// REST contents omit modes and truncate directories after 1,000 entries.
pub async fn directory(
  client : @github.Client,
  repo : @github.Repository,
  path : String,
  ref_name : String,
) -> Json {
  let vars = repo_variables(repo)
  vars["expression"] = Json::string(ref_name + ":" + path)
  let query =
    #|query RepoReadDir($owner:String!,$name:String!,$expression:String!) {
    #|  repository(owner:$owner,name:$name) {
    #|    object(expression:$expression) {
    #|      __typename ... on Tree {
    #|        gitSHA:oid id entries {
    #|          name path nameRaw pathRaw gitType:type mode gitSHA:oid size
    #|          submodule {gitUrl branch subprojectCommitOid}
    #|        }
    #|      }
    #|    }
    #|  }
    #|}
  let data = client.graphql(query, Json::object(vars))
  guard data is { "repository": { "object": Object(tree), .. }, .. } else {
    raise Failure(
      "could not find " + path + " at " + ref_name + " in " + repo.slug(),
    )
  }
  guard tree.get("entries") is Some(Array(entries)) else {
    raise Failure("expected a directory")
  }
  tree.remove("__typename")
  for entry in entries {
    guard entry is Object(fields) else {
      raise Failure("invalid Git tree entry")
    }
    let mode = @string.parse_int(text(entry, "mode"))
    let kind = match mode & 0o170000 {
      0o040000 => "dir"
      0o100000 => "file"
      0o120000 => "symlink"
      0o160000 => "submodule"
      _ => "unknown"
    }
    fields["modeOctal"] = Json::string(
      mode.to_string(radix=8).pad_start(6, '0'),
    )
    fields["type"] = Json::string(kind)
    if fields.get("size") is (None | Some(Null)) {
      fields["size"] = 0
    }
    if fields.get("submodule") is Some(Object(sub)) &&
      sub.get("branch") is Some(Null) {
      sub["branch"] = ""
    }
  }
  Json::object(tree)
}
