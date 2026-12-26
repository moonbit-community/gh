///|
async fn Context::change_run(
  self : Context,
  change : @ops.RunAction,
  id : String,
) -> Unit {
  let request = change.request(self.repository(), id)
  let reply = self.client.send(request)
  if reply.failed() {
    raise Diagnostic(self.client.http_error(request.url, reply))
  }
}

///|
fn failed_run(row : Json) -> Bool {
  row
  is {
    "conclusion": "action_required"
    | "failure"
    | "startup_failure"
    | "timed_out",
    ..
  }
}

///|
fn job_fields(job : Json) -> Json {
  fn status(row : Json) -> Map[String, Json] {
    let fields : Map[String, Json] = Map([])
    for key in ["name", "status", "conclusion"] {
      fields[key] = Json::string(@ops.text(row, key))
    }
    for
      (key, raw) in [
        ("startedAt", "started_at"),
        ("completedAt", "completed_at"),
      ] {
      fields[key] = match @ops.field(row, raw) {
        Null => "0001-01-01T00:00:00Z"
        ts => ts
      }
    }
    fields
  }
  let out = status(job)
  out["databaseId"] = @ops.field(job, "id")
  out["url"] = @ops.field(job, "html_url")
  out["steps"] = match @ops.field(job, "steps") {
    Array(steps) =>
      Json::array(
        steps.map(fn(step) {
          let fields = status(step)
          fields["number"] = @ops.field(step, "number")
          Json::object(fields)
        }),
      )
    _ => Json::null()
  }
  Json::object(out)
}

///|
fn run_fields(row : Json) -> Json {
  let out = common_fields(row)
  for
    (name, key) in [
      ("databaseId", "id"),
      ("workflowDatabaseId", "workflow_id"),
      ("workflowName", "name"),
      ("number", "run_number"),
      ("attempt", "run_attempt"),
      ("startedAt", "run_started_at"),
    ] {
    out[name] = @ops.field(row, key)
  }
  if out.get("conclusion") is Some(Null) {
    out["conclusion"] = ""
  }
  Json::object(out)
}

///|
fn run_duration(row : Json, start : String) -> String {
  let begin = @date.parse(start)
    .epoch()
    .unwrap_or_error(Failure("invalid timestamp")) catch {
      _ => return ""
    }
  let end = if row is { "status": "completed", .. } {
    @date.parse(@ops.text(row, "updatedAt"))
    .epoch()
    .unwrap_or_error(Failure("invalid timestamp")) catch {
      _ => return ""
    }
  } else {
    (@env.now().reinterpret_as_int64() + 500L) / 1000L
  }
  let elapsed = (end - begin).max(0L)
  let hours = if elapsed >= 3600L { "\{elapsed/3600L}h" } else { "" }
  let minutes = if elapsed >= 60L { "\{elapsed/60L%60L}m" } else { "" }
  hours + minutes + "\{elapsed%60L}s"
}

///|
fn run_row(row : Json) -> String {
  let start = if row is { "startedAt": String(s), .. } && !s.is_empty() {
    s
  } else {
    @ops.text(row, "createdAt")
  }
  let cells = [
    for
      key in [
        "status", "conclusion", "displayTitle", "workflowName", "headBranch", "event",
        "databaseId",
      ] => @ops.text(row, key)
  ]
  columns([..cells, run_duration(row, start), start])
}

///|
async fn Context::runs(self : Context, action : String) -> Unit {
  if action == "download" {
    return self.artifacts()
  }
  let repo = self.repository()
  let args = self.args
  if action == "list" {
    let filters : Map[String, String] = Map([])
    for key in ["branch", "commit", "created", "event", "status", "user"] {
      let api_key = match key {
        "user" => "actor"
        "commit" => "head_sha"
        _ => key
      }
      if args.value(key) is Some(v) {
        filters[api_key] = v
      }
    }
    let workflow = match args.value("workflow") {
      None => None
      Some(name) =>
        Some(@ops.workflow_id(self.client, repo, name, all=args.flag("all")))
    }
    let count = @cli.positive(args.value("limit").unwrap_or("20"), "limit")
    let rows = @ops.runs(self.client, repo, count, workflow?, filters~)
    if !rows.is_empty() &&
      (args.value("json") is None || args.csv("json").contains("workflowName")) {
      let names = Map([])
      for workflow in @ops.workflows(self.client, repo, 1000, all=true) {
        names[@ops.text(workflow, "id")] = @ops.field(workflow, "name")
      }
      for row in rows {
        if row is Object(fields) &&
          names.get(@ops.text(row, "workflow_id")) is Some(name) {
          fields["name"] = name
        }
      }
    }
    self.show(Json::array(rows.map(run_fields)), run_row)
    return
  }
  let job = if args.value("job") is Some(j) {
    guard j =~ re"^[1-9][0-9]*$" else { raise Failure("invalid job ID") }
    let path = "\{@ops.actions_path(repo)}/jobs/\{j}"
    if action == "rerun" {
      return self.change_run(RerunJob(debug=args.flag("debug")), j)
    }
    let job = self.client.request(@http.Request::get(path))
    if args.flag("web") {
      return (self.app.io.open_url)(@ops.url(job))
    }
    if args.flag("log") || args.flag("log-failed") {
      if !args.flag("log-failed") || job is { "conclusion": "failure", .. } {
        self.app.io.print(
          @utf8.decode(self.client.download(path + "/logs")).replace_all(
            old="\u001b",
            new="",
          ),
        )
      }
      if args.flag("exit-status") && failed_run(job) {
        raise Exit(1)
      }
      return
    }
    Some(job)
  } else {
    None
  }
  let id = if job is Some(item) {
    @ops.text(item, "run_id")
  } else {
    args.required("id")
  }
  guard id =~ re"^[1-9][0-9]*$" else { raise Failure("invalid run ID") }
  if args.flag("web") {
    return (self.app.io.open_url)(
      "https://\{repo.host}/\{repo.slug()}/actions/runs/\{id}",
    )
  }
  let change : @ops.RunAction? = match action {
    "rerun" => Some(Rerun(failed=args.flag("failed"), debug=args.flag("debug")))
    "cancel" => Some(Cancel(force=args.flag("force")))
    "delete" => Some(Delete)
    _ => None
  }
  if change is Some(change) {
    self.change_run(change, id)
    match change {
      Cancel(force~) => {
        let verb = if force { "force cancel" } else { "cancel" }
        self.app.io.print("✓ Request to \{verb} workflow \{id} submitted.\n")
      }
      Delete =>
        self.app.io.print("✓ Request to delete workflow run submitted.\n")
      Rerun(..) | RerunJob(..) => ()
    }
    return
  }
  let attempt = args
    .value("attempt")
    .map(v => "/attempts/\{@cli.positive(v,"attempt")}")
    .unwrap_or("")
  let endpoint = "\{@ops.actions_path(repo)}/runs/\{id}\{attempt}"
  if args.flag("log") || args.flag("log-failed") {
    self.logs(id, attempt)
    if args.flag("exit-status") &&
      failed_run(self.client.request(@http.Request::get(endpoint))) {
      raise Exit(1)
    }
    return
  }
  let delay = interval(args)
  for ;; {
    let row = self.client.request(@http.Request::get(endpoint))
    let data = run_fields(row)
    if (args.csv("json").contains("jobs") || args.value("json") is None) &&
      data is Object(fields) {
      let jobs = if job is Some(item) {
        [item]
      } else {
        @ops.collect(
          self.client,
          @http.Request::get(endpoint + "/jobs"),
          @int.MAX_VALUE,
          envelope="jobs",
        )
      }
      fields["jobs"] = Json::array(jobs.map(job_fields))
    }
    self.show(data, fn(run) {
      let lines = [run_row(run)]
      if run is { "jobs": Array(jobs), .. } {
        for job in jobs {
          if args.flag("compact") && job is { "conclusion": "success", .. } {
            continue
          }
          lines.push(
            columns(
              [
                for key in ["name", "status", "conclusion", "databaseId"] => {
                  @ops.text(job, key)
                }
              ],
            ),
          )
          if args.flag("verbose") && job is { "steps": Array(steps), .. } {
            for step in steps {
              lines.push(
                "  " +
                @ops.text(step, "name") +
                "\t" +
                @ops.text(step, "conclusion"),
              )
            }
          }
        }
      }
      lines.join("\n")
    })
    if action != "watch" || row is { "status": "completed", .. } {
      if args.flag("exit-status") &&
        args.value("json") is None &&
        (if action == "watch" {
          @ops.text(row, "conclusion") != "success"
        } else {
          failed_run(job.unwrap_or(row))
        }) {
        raise Exit(1)
      }
      break
    }
    @async.sleep(delay)
  }
}

///|
fn interval(args : @cli.Arguments) -> Int32 raise {
  let seconds = @cli.positive(args.value("interval").unwrap_or("3"), "interval")
  guard seconds <= @int.MAX_VALUE / 1000 else {
    raise Failure("interval too large")
  }
  seconds * 1000
}
