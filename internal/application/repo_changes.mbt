///|
fn copy_strings(
  args : @cli.Arguments,
  fields : Map[String, Json],
  keys : Array[(String, String)],
) -> Unit {
  for (name, key) in keys {
    if args.value(name) is Some(s) {
      fields[key] = Json::string(s)
    }
  }
}

///|
async fn Context::change_repo(self : Context, action : String) -> Unit {
  let args = self.args
  let fields : Map[String, Json] = Map([])
  copy_strings(args, fields, [
    ("description", "description"),
    ("homepage", "homepage"),
  ])
  let request = if action == "create" {
    let (path, name) = match args.required("name").split("/").collect() {
      [owner, name] =>
        ("orgs/\{@http.percent_encode(owner.to_owned())}/repos", name)
      [name] => ("user/repos", name)
      _ => raise Failure("expected [OWNER/]NAME")
    }
    guard !name.is_empty() else { raise Failure("empty repository name") }
    fields["name"] = Json::string(name.to_owned())
    if path == "user/repos" {
      guard !args.flag("internal") else {
        raise Failure("internal visibility requires an organization")
      }
      fields["private"] = Json::boolean(args.flag("private"))
    } else {
      fields["visibility"] = Json::string(
        if args.flag("private") {
          "private"
        } else if args.flag("internal") {
          "internal"
        } else {
          "public"
        },
      )
    }
    copy_strings(args, fields, [
      ("license", "license_template"),
      ("gitignore", "gitignore_template"),
    ])
    if args.flag("disable-issues") {
      fields["has_issues"] = false
    }
    if args.flag("disable-wiki") {
      fields["has_wiki"] = false
    }
    if args.flag("add-readme") {
      fields["auto_init"] = true
    }
    @http.Request::post(path)
  } else {
    let repo = self.repository()
    let path = "repos/" + repo.slug()
    match action {
      "delete" => {
        ignore(self.client.request(@http.Request::delete(path)))
        return
      }
      "fork" => {
        copy_strings(args, fields, [
          ("org", "organization"),
          ("fork-name", "name"),
        ])
        fields["default_branch_only"] = Json::boolean(
          args.flag("default-branch-only"),
        )
        @http.Request::post(path + "/forks")
      }
      "rename" => {
        fields["name"] = Json::string(args.required("name"))
        @http.Request::patch(path)
      }
      "archive" | "unarchive" => {
        fields["archived"] = Json::boolean(action == "archive")
        @http.Request::patch(path)
      }
      "edit" => {
        if args.value("visibility") is Some(_) &&
          !args.flag("accept-visibility-change-consequences") {
          raise Failure(
            "confirm visibility change with --accept-visibility-change-consequences",
          )
        }
        copy_strings(args, fields, [
          ("visibility", "visibility"),
          ("default-branch", "default_branch"),
        ])
        for
          (name, key) in [
            ("delete-branch-on-merge", "delete_branch_on_merge"),
            ("enable-wiki", "has_wiki"),
            ("enable-issues", "has_issues"),
            ("enable-discussions", "has_discussions"),
          ] {
          if args.flag_value(name) is Some(v) {
            fields[key] = Json::boolean(v)
          }
        }
        guard !fields.is_empty() else { raise Failure("no changes requested") }
        @http.Request::patch(path)
      }
      _ => raise Failure("unknown repository action")
    }
  }
  let result = self.client.request(request.body_json(Json::object(fields)))
  if action is ("create" | "fork") {
    self.app.io.print(@ops.url(result) + "\n")
    if args.flag("clone") {
      let repo = @github.Repository::parse(
        @ops.text(result, "full_name"),
        default_host=self.client.host,
      )
      self.app.clone(repo, args)
    }
  }
}
