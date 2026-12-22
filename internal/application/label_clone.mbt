///|
async fn Context::clone_labels(self : Context) -> Unit {
  let dest = self.repository()
  let source = @github.Repository::parse(
    self.args.required("source"),
    default_host=dest.host,
  )
  guard source.host == dest.host else {
    raise Failure("source and destination must share a host")
  }
  let path = "repos/\{dest.slug()}/labels"
  let names : Map[String, Bool] = Map([])
  for row in @ops.collect(self.client, @http.Request::get(path), @int.MAX_VALUE) {
    names[@ops.text(row, "name").to_lower()] = true
  }
  let rows = @ops.collect(
    self.client,
    @http.Request::get("repos/\{source.slug()}/labels"),
    @int.MAX_VALUE,
  )
  for row in rows {
    let name = @ops.text(row, "name")
    guard !name.is_empty() else { raise Failure("invalid label") }
    let body = {
      "color": @ops.field(row, "color"),
      "description": @ops.field(row, "description"),
    }
    let req = if names.contains(name.to_lower()) {
      if !self.args.flag("force") {
        continue
      }
      @http.Request::patch(path + "/" + @http.percent_encode(name))
    } else {
      body["name"] = Json::string(name)
      @http.Request::post(path)
    }
    ignore(self.client.request(req.body_json(Json::object(body))))
  }
}
