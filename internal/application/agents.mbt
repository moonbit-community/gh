///|
async fn Context::agent_rows(
  self : Context,
  rows : Array[Json],
  list : Bool,
) -> Unit {
  let resources = @ops.session_resources(self.client, rows)
  let result = []
  for row in rows {
    let pr = resources
      .get(@ops.text(row, "resource_global_id"))
      .unwrap_or(Json::null())
    let user = resources.get(@ops.text(row, "user_id")).unwrap_or(Json::null())
    let item : Json = {
      "id": @ops.field(row, "id"),
      "name": @ops.field(row, "name"),
      "state": @ops.field(row, "state"),
      "repository": @ops.field(@ops.field(pr, "repository"), "nameWithOwner"),
      "user": @ops.field(user, "login"),
      "createdAt": @ops.field(row, "created_at"),
      "updatedAt": @ops.field(row, "last_updated_at"),
      "completedAt": @ops.field(row, "completed_at"),
      "pullRequestNumber": @ops.field(pr, "number"),
      "pullRequestUrl": @ops.field(pr, "url"),
      "pullRequestTitle": @ops.field(pr, "title"),
      "pullRequestState": @ops.field(pr, "state"),
    }
    result.push(item)
  }
  self.show(if list { Json::array(result) } else { result[0] }, fn(row) {
    let state = match @ops.text(row, "state") {
      "completed" => "Ready for review"
      "in_progress" => "In progress"
      "waiting_for_user" => "Waiting for user"
      "timed_out" => "Timed out"
      other =>
        if other.is_empty() {
          ""
        } else {
          other[:1].to_upper().to_owned() + other[1:].to_owned()
        }
    }
    columns([
      @ops.text(row, "name"),
      "#" + @ops.text(row, "pullRequestNumber"),
      @ops.text(row, "repository"),
      state,
      @ops.text(row, "createdAt"),
    ])
  })
}

///|
async fn Context::agent_tasks(self : Context, action : String) -> Unit {
  let args = self.args
  let io = self.app.io
  let home = "https://github.com/copilot/agents"
  if action == "list" && args.flag("web") {
    return (io.open_url)(home)
  }
  let api = self.client.copilot()
  if action == "list" {
    return self.agent_rows(@ops.agent_sessions(api, args.limit()), true)
  }
  let id = if action == "create" {
    let repo = self.repository()
    let prompt = if args.value("from-file") is Some(file) {
      @utf8.decode((io.read)(file))
    } else {
      args.required("prompt")
    }
    guard !prompt.trim().is_empty() else {
      raise Failure("provide a task description")
    }
    let pr : Map[String, Json] = Map([])
    if args.value("base") is Some(branch) {
      pr["base_ref"] = Json::string("refs/heads/" + branch)
    }
    let body : Map[String, Json] = {
      "problem_statement": Json::string(prompt),
      "event_type": "gh_cli",
      "pull_request": Json::object(pr),
    }
    copy_strings(args, body, [("custom-agent", "custom_agent")])
    let path = "agents/swe/v1/jobs/" + repo.slug()
    let job = @ops.agent_request(
      api,
      @http.Request::post(path).body_json(Json::object(body)),
    ).json()
    guard job is { "job_id": String(job_id), .. } else {
      raise Failure("missing agent job ID")
    }
    let mut current = job
    for retry in 0..<5 {
      if current is { "pull_request": { "number": Number(_) as num, .. }, .. } &&
        num.stringify() != "0" {
        let link = "https://github.com/\{repo.slug()}/pull/\{num.stringify()}"
        let session = @ops.text(current, "session_id")
        if !args.flag("follow") {
          return io.print(
            link +
            (if session.is_empty() { "" } else { "/agent-sessions/" + session }) +
            "\n",
          )
        }
        if !session.is_empty() {
          break
        }
      }
      if retry == 4 {
        break
      }
      @async.sleep(500 * (1 << retry))
      current = @ops.agent_request(
        api,
        @http.Request::get(path + "/" + @http.percent_encode(job_id)),
      ).json()
    }
    if !args.flag("follow") || @ops.text(current, "session_id").is_empty() {
      return io.print("job \{job_id} queued. View progress: \{home}\n")
    }
    @ops.text(current, "session_id")
  } else {
    let value = args.required("session")
    let target = value.after("/agent-sessions/").unwrap_or(value[:]).to_owned()
    if target =~ re"^[a-fA-F0-9\-]{36}$" {
      target
    } else {
      let repo = self.repository()
      let number = if target =~ re"^[0-9]+$" {
        target
      } else if target.strip_prefix(
          "https://github.com/" + repo.slug() + "/pull/",
        )
        is Some(n) {
        n.to_owned()
      } else {
        raise Failure("provide a session ID or pull request number")
      }
      ignore(@cli.positive(number, "pull request"))
      let pr = self.client.request(
        @http.Request::get("repos/" + repo.slug() + "/pulls/" + number),
      )
      guard pr is { "id": Number(_) as n, .. } else {
        raise Failure("missing pull request ID")
      }
      let resource = @ops.agent_request(
        api,
        @http.Request::get("agents/resource/pull/" + n.stringify()),
      ).json()
      guard resource is { "sessions": [{ "id": String(key), .. }, ..], .. } else {
        raise Failure("no agent session found")
      }
      key
    }
  }
  guard id =~ re"^[a-zA-Z0-9\-]+$" else { raise Failure("invalid session ID") }
  let path = "agents/sessions/" + id
  let mut previous = ""
  for ;; {
    let row = @ops.agent_request(api, @http.Request::get(path)).json()
    if args.flag("web") {
      return (io.open_url)("https://github.com/agent-sessions/" + id)
    }
    if !args.flag("log") && !args.flag("follow") {
      return self.agent_rows([row], false)
    }
    let text = @utf8.decode(
      @ops.agent_request(api, @http.Request::get(path + "/logs")).bytes,
    ).replace_all(old="\u001b", new="")
    io.print(text.strip_prefix(previous).unwrap_or(text[:]).to_owned())
    if !args.flag("follow") ||
      !(@ops.text(row, "state") is ("queued" | "in_progress")) {
      return
    }
    previous = text
    @async.sleep(2000)
  }
}
