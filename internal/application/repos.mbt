///|
fn repo_fields(row : Json) -> Json {
  let out = common_fields(row)
  for
    (name, key) in [
      ("nameWithOwner", "full_name"),
      ("id", "node_id"),
      ("isFork", "fork"),
      ("isPrivate", "private"),
      ("isArchived", "archived"),
      ("stargazerCount", "stargazers_count"),
      ("forkCount", "forks_count"),
      ("diskUsage", "size"),
      ("homepageUrl", "homepage"),
      ("hasIssuesEnabled", "has_issues"),
      ("hasDiscussionsEnabled", "has_discussions"),
      ("hasWikiEnabled", "has_wiki"),
      ("hasProjectsEnabled", "has_projects"),
      ("licenseInfo", "license"),
      ("mergeCommitAllowed", "allow_merge_commit"),
      ("squashMergeAllowed", "allow_squash_merge"),
      ("rebaseMergeAllowed", "allow_rebase_merge"),
      ("isTemplate", "is_template"),
    ] {
    out[name] = @ops.field(row, key)
  }
  out["visibility"] = Json::string(@ops.text(row, "visibility").to_upper())
  out["isInOrganization"] = Json::boolean(
    row is { "owner": { "type": "Organization", .. }, .. },
  )
  out["isMirror"] = Json::boolean(row is { "mirror_url": String(_), .. })
  out["parent"] = @ops.field(row, "parent")
  if out.get("parent") is Some(Object(parent)) &&
    parent.get("full_name") is Some(slug) {
    parent["nameWithOwner"] = slug
  }
  if row is { "topics": Array(topics), .. } {
    out["repositoryTopics"] = Json::array(topics.map(t => { "name": t }))
  }
  if row is { "permissions": permissions, .. } {
    out["viewerCanAdminister"] = @ops.field(permissions, "admin")
    out["viewerPermission"] = Json::string(
      match permissions {
        { "admin": true, .. } => "ADMIN"
        { "maintain": true, .. } => "MAINTAIN"
        { "push": true, .. } => "WRITE"
        { "triage": true, .. } => "TRIAGE"
        _ => "READ"
      },
    )
  }
  out["defaultBranchRef"] = { "name": @ops.field(row, "default_branch") }
  out["primaryLanguage"] = if row is { "language": String(lang), .. } {
    { "name": Json::string(lang) }
  } else {
    Json::null()
  }
  Json::object(out)
}

///|
async fn Context::repos(self : Context, action : String) -> Unit {
  let args = self.args
  if action == "sync" {
    return self.sync_repo()
  }
  if action == "clone" {
    let repo = self.repository()
    let info = if args.flag("no-upstream") {
      Json::null()
    } else {
      @ops.repository(self.client, repo)
    }
    return self.app.clone(repo, args, info)
  }
  if action == "view" {
    let repo = self.repository()
    let branch = args.value("branch")
    if args.flag("web") {
      let suffix = branch
        .map(name => "/tree/" + @http.percent_encode_path(name))
        .unwrap_or("")
      return (self.app.io.open_url)(
        "https://\{repo.host}/\{repo.slug()}" + suffix,
      )
    }
    let row = @ops.repository(self.client, repo)
    let data = repo_fields(row)
    if args.value("json") is Some(_) {
      self.show(data, _ => "")
      return
    }
    let readme = self.repository_readme(repo, branch)
    self.show(data, fn(item) {
      "name:\t\{@ops.text(item,"nameWithOwner")}\ndescription:\t\{@ops.text(item,"description")}\n--\n\{readme}"
    })
  } else if action is ("read-file" | "read-dir") {
    self.contents(action)
  } else if action != "list" {
    self.change_repo(action)
  } else {
    let rows = @ops.repositories(
      self.client,
      args.value("owner"),
      args.limit(),
      visibility?=args.value("visibility"),
      forks=args.flag("fork"),
      source=args.flag("source"),
      archived=if args.flag("no-archived") {
        Some(false)
      } else {
        args.flag_value("archived")
      },
      topics=args.csv("topic"),
      language?=args.value("language"),
    )
    self.show(Json::array(rows.map(repo_fields)), fn(row) {
      columns([
        @ops.text(row, "nameWithOwner"),
        @ops.text(row, "description"),
        @ops.text(row, "visibility").to_lower(),
        @ops.text(row, "updatedAt"),
      ])
    })
  }
}

///|
async fn Context::repository_readme(
  self : Context,
  repo : @github.Repository,
  branch : String?,
) -> String {
  let req = @http.Request::get("repos/\{repo.slug()}/readme").header(
    "Accept", "application/vnd.github.raw+json",
  )
  let res = self.client.send(
    if branch is Some(ref_name) {
      req.query("ref", ref_name)
    } else {
      req
    },
  )
  if res.status == 404 {
    ""
  } else {
    self.client.check(res)
    @utf8.decode(res.bytes)
  }
}
