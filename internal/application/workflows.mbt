///|
async fn Context::workflows(self : Context, action : String) -> Unit {
  let repo = self.repository()
  let args = self.args
  if action == "list" {
    let rows = @ops.workflows(
      self.client,
      repo,
      args.limit(),
      all=args.flag("all"),
    )
    if rows.is_empty() {
      return
    }
    self.show(Json::array(rows), row => {
      columns([ for key in ["name", "state", "id"] => @ops.text(row, key) ])
    })
    return
  }
  let id = @ops.workflow_id(self.client, repo, args.required("id"))
  let endpoint = "\{@ops.actions_path(repo)}/workflows/\{id}"
  match action {
    "run" => {
      let ref_name = match args.value("ref") {
        Some(branch) => branch
        None => @ops.text(@ops.repository(self.client, repo), "default_branch")
      }
      let inputs = if args.flag("json") {
        @json.parse(@utf8.decode((self.app.io.read)("-"))) catch {
          _ => raise Failure("invalid workflow input JSON")
        }
      } else {
        let inputs : Map[String, Json] = Map([])
        for option in ["field", "raw-field"] {
          for pair in args.values(option) {
            guard pair.split_once("=") is Some((key, v)) && !key.is_empty() else {
              raise Failure("expected key=value")
            }
            let text = if option == "field" && v.strip_prefix("@") is Some(path) {
              @utf8.decode((self.app.io.read)(path.to_owned()))
            } else {
              v.to_owned()
            }
            inputs[key.to_owned()] = Json::string(text)
          }
        }
        Json::object(inputs)
      }
      let url = @ops.dispatch_workflow(self.client, repo, id, ref_name, inputs)
      if url is Some(value) {
        self.app.io.print(value + "\n")
      }
    }
    "enable" | "disable" =>
      ignore(self.client.request(@http.Request::put(endpoint + "/" + action)))
    _ => {
      let row = self.client.request(@http.Request::get(endpoint))
      if args.flag("web") {
        let name = @ops.text(row, "path")
          .split("/")
          .last()
          .unwrap_or("")
          .to_owned()
        return (self.app.io.open_url)(
          "https://\{repo.host}/\{repo.slug()}/actions/workflows/\{@http.percent_encode(name)}",
        )
      }
      if args.flag("yaml") {
        guard row is { "path": String(path), .. } else {
          raise Failure("missing workflow path")
        }
        let mut req = @http.Request::get(
          "repos/\{repo.slug()}/contents/\{@http.percent_encode_path(path)}",
        ).header("Accept", "application/vnd.github.raw+json")
        if args.value("ref") is Some(branch) {
          req = req.query("ref", branch)
        }
        let result = self.client.send(req)
        self.client.check(result)
        (self.app.io.stdout)(result.bytes)
      } else {
        self.show(row, w => {
          columns([
            @ops.text(w, "name"),
            @ops.text(w, "path"),
            @ops.text(w, "state"),
          ])
        })
      }
    }
  }
}
