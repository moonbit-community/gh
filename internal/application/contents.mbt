///|
fn content_fields(row : Json) -> Json {
  let fields = common_fields(row)
  fields["gitSHA"] = @ops.field(row, "sha")
  fields["url"] = @ops.field(row, "url")
  Json::object(fields)
}

///|
async fn Context::contents(self : Context, action : String) -> Unit {
  let args = self.args
  let path = args.value("path").unwrap_or("").trim_start(chars="/")
  if action == "read-dir" {
    let repo = self.repository()
    let data = @ops.directory(
      self.client,
      repo,
      path.to_owned(),
      args.value("ref").unwrap_or("HEAD"),
    )
    guard data is Object(tree) && tree.get("entries") is Some(Array(items)) else {
      raise Failure("missing directory entries")
    }
    let keys = args.csv("json")
    if !keys.is_empty() {
      tree["entries"] = Json::array(items.map(row => select_fields(row, keys)))
      return self.app.json(data, output_filter(args))
    }
    if items.is_empty() {
      let location = repo.slug() +
        (if path.is_empty() { "" } else { "/" + path.to_owned() })
      return (self.app.io.stderr)("No entries found in " + location + "\n")
    }
    return self.show(Json::array(items), row => {
      columns(
        [
          for key in ["type", "name", "modeOctal", "size"] => {
            @ops.text(row, key)
          }
        ],
      )
    })
  }
  let endpoint = "repos/\{self.repository().slug()}/contents/\{@http.percent_encode_path(path.to_owned())}"
  let mut req = @http.Request::get(endpoint)
  if args.value("ref") is Some(branch) {
    req = req.query("ref", branch)
  }
  if args.value("json") is Some(_) {
    let row = self.client.request(req)
    guard row is Object(_) else { raise Failure("expected file") }
    return self.show(content_fields(row), _ => "")
  }
  let response = self.client.send(
    req.header("Accept", "application/vnd.github.raw+json"),
  )
  self.client.check(response)
  if args.value("output") is Some(file) {
    return (self.app.io.write)(file, response.bytes, args.flag("clobber"))
  }
  if !args.flag("allow-escape-sequences") &&
    response.bytes.iter().any(x => x == 27) {
    raise Failure("file contains terminal escape sequences")
  }
  (self.app.io.stdout)(response.bytes)
}
