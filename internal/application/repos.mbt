///|
fn repo_fields(row : Json) -> Json {
  {
    "nameWithOwner": @ops.field(row, "full_name"),
    "name": @ops.field(row, "name"),
    "description": Json::string(@ops.text(row, "description")),
    "visibility": Json::string(@ops.text(row, "visibility").to_upper()),
    "updatedAt": @ops.field(row, "updated_at"),
  }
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
    let keys = args.csv("json")
    if !keys.is_empty() {
      return self.show(@ops.repository_fields(self.client, repo, keys), _ => "")
    }
    let data = repo_fields(@ops.repository(self.client, repo))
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
    let keys = args.csv("json")
    let data = if keys.all(key => {
        key
        is ("nameWithOwner"
        | "name"
        | "description"
        | "visibility"
        | "updatedAt")
      }) {
      rows.map(repo_fields)
    } else {
      @ops.repository_list_fields(self.client, rows, keys)
    }
    self.show(Json::array(data), fn(row) {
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
