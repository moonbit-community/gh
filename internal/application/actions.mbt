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
fn run_row(row : Json) -> String {
  columns(
    [
      for
        key in [
          "status", "conclusion", "displayTitle", "workflowName", "headBranch", "event",
          "databaseId", "createdAt",
        ] => @ops.text(row, key)
    ],
  )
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
      Some(name) => Some(@ops.workflow_id(self.client, repo, name))
    }
    let count = @cli.positive(args.value("limit").unwrap_or("20"), "limit")
    let rows = @ops.runs(self.client, repo, count, workflow?, filters~)
    self.show(Json::array(rows.map(run_fields)), run_row)
    return
  }
  let id = args.required("id")
  guard id =~ re"^[1-9][0-9]*$" else { raise Failure("invalid run ID") }
  if args.flag("web") {
    return (self.app.io.open_url)(
      "https://\{repo.host}/\{repo.slug()}/actions/runs/\{id}",
    )
  }
  let change : @ops.RunAction? = match action {
    "rerun" => Some(Rerun(failed=args.flag("failed"), debug=args.flag("debug")))
    "cancel" => Some(Cancel)
    "delete" => Some(Delete)
    _ => None
  }
  if change is Some(change) {
    return change.execute(self.client, repo, id)
  }
  let attempt = args
    .value("attempt")
    .map(v => "/attempts/\{@cli.positive(v,"attempt")}")
    .unwrap_or("")
  let endpoint = "\{@ops.actions_path(repo)}/runs/\{id}\{attempt}"
  if args.flag("log") || args.flag("log-failed") {
    self.logs(id, attempt)
    if args.flag("exit-status") &&
      self.client.request(@http.Request::get(endpoint))
      is { "conclusion": String(outcome), .. } &&
      outcome != "success" {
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
      let jobs = @ops.collect(
        self.client,
        @http.Request::get(endpoint + "/jobs"),
        @int.MAX_VALUE,
        envelope="jobs",
      )
      fields["jobs"] = Json::array(
        jobs.map(fn(job) {
          let fields = common_fields(job)
          fields["databaseId"] = @ops.field(job, "id")
          Json::object(fields)
        }),
      )
    }
    self.show(data, fn(run) {
      let lines = [run_row(run)]
      if run is { "jobs": Array(jobs), .. } {
        for job in jobs {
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
        row is { "conclusion": String(outcome), .. } &&
        outcome != "success" {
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
