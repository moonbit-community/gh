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
  let source = args.value("source")
  let request = if action == "create" {
    let inferred = if source is Some(dir) {
      (self.app.io.git)(["-C", dir, "rev-parse", "--show-toplevel"])
      .split("/")
      .last()
      .unwrap_or("")
      .to_owned()
    } else {
      ""
    }
    let slug = args.value("name").unwrap_or(inferred)
    let (path, name) = match slug.split("/").collect() {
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
    if args.value("team") is Some(team) {
      guard slug.split_once("/") is Some((org, _)) else {
        raise Failure("--team requires an organization")
      }
      let data = self.client.request(
        @http.Request::get(
          "orgs/" +
          @http.percent_encode(org.to_owned()) +
          "/teams/" +
          @http.percent_encode(team),
        ),
      )
      fields["team_id"] = @ops.field(data, "id")
    }
    if args.value("template") is Some(template) {
      let repo = @github.Repository::parse(
        template,
        default_host=self.client.host,
      )
      guard repo.host == self.client.host && !args.flag("internal") else {
        raise Failure("invalid template repository or visibility")
      }
      fields.remove("visibility")
      fields["private"] = Json::boolean(args.flag("private"))
      if slug.split_once("/") is Some((org, _)) {
        fields["owner"] = Json::string(org.to_owned())
      }
      fields["include_all_branches"] = Json::boolean(
        args.flag("include-all-branches"),
      )
      @http.Request::post("repos/" + repo.slug() + "/generate")
    } else {
      @http.Request::post(path)
    }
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
            ("allow-forking", "allow_forking"),
            ("allow-update-branch", "allow_update_branch"),
            ("enable-auto-merge", "allow_auto_merge"),
            ("enable-merge-commit", "allow_merge_commit"),
            ("enable-projects", "has_projects"),
            ("enable-rebase-merge", "allow_rebase_merge"),
            ("enable-squash-merge", "allow_squash_merge"),
            ("template", "is_template"),
          ] {
          if args.flag_value(name) is Some(v) {
            fields[key] = Json::boolean(v)
          }
        }
        let security : Map[String, Json] = Map([])
        for
          name in [
            "advanced-security", "secret-scanning", "secret-scanning-push-protection",
          ] {
          if args.flag_value("enable-" + name) is Some(value) {
            security[name.replace_all(old="-", new="_")] = {
              "status": Json::string(if value { "enabled" } else { "disabled" }),
            }
          }
        }
        if !security.is_empty() {
          fields["security_and_analysis"] = Json::object(security)
        }
        if args.value("squash-merge-commit-message") is Some(mode) {
          fields["squash_merge_commit_title"] = Json::string(
            if mode == "default" {
              "COMMIT_OR_PR_TITLE"
            } else {
              "PR_TITLE"
            },
          )
          fields["squash_merge_commit_message"] = match mode {
            "default" | "pr-title-commits" => "COMMIT_MESSAGES"
            "pr-title" => "BLANK"
            "pr-title-description" => "PR_BODY"
            _ => raise Failure("invalid squash merge message")
          }
        }
        let add = args.csv("add-topic")
        let remove = args.csv("remove-topic")
        if !add.is_empty() || !remove.is_empty() {
          let url = path + "/topics"
          guard self.client.request(@http.Request::get(url))
            is { "names": Array(current), .. } else {
            raise Failure("missing topics")
          }
          let topics = [
            for t in current if t is String(name) && !remove.contains(name) => t
          ]
          for name in add {
            if !topics.contains(Json::string(name)) {
              topics.push(Json::string(name))
            }
          }
          ignore(
            self.client.request(
              @http.Request::put(url).body_json({ "names": Json::array(topics) }),
            ),
          )
          if fields.is_empty() {
            return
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
    if args.flag("clone") ||
      args.flag("remote") ||
      args.value("remote-name") is Some(_) ||
      source is Some(_) {
      let repo = @github.Repository::parse(
        @ops.text(result, "full_name"),
        default_host=self.client.host,
      )
      if args.flag("clone") {
        return self.app.clone(repo, args, result)
      }
      let name = args
        .value("remote-name")
        .unwrap_or(args.value("remote").unwrap_or("origin"))
      guard !name.is_empty() && !name.has_prefix("-") else {
        raise Failure("invalid remote name")
      }
      let directory = if source is Some(dir) { ["-C", dir] } else { [] }
      ignore(
        (self.app.io.git)(
          [..directory, "remote", "add", "--", name, self.app.remote_url(repo)],
        ),
      )
      if args.flag("push") {
        ignore(
          (self.app.io.git)(
            [..directory, "push", "--set-upstream", "--", name, "HEAD"],
          ),
        )
      }
    }
  }
}
