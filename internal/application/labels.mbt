///|
async fn Context::labels(self : Context, action : String) -> Unit {
  if action == "clone" {
    return self.clone_labels()
  }
  let base = "repos/\{self.repository().slug()}/labels"
  let args = self.args
  if action == "list" {
    let term = args.value("search").unwrap_or("").to_lower()
    let rows = @ops.collect(
      self.client,
      @http.Request::get(base),
      args.limit(),
      keep=fn(row) {
        term.is_empty() ||
        @ops.text(row, "name").to_lower().contains(term) ||
        @ops.text(row, "description").to_lower().contains(term)
      },
    )
    let labels = rows.map(fn(row) {
      let fields = common_fields(row)
      fields["isDefault"] = @ops.field(row, "default")
      fields["id"] = @ops.field(row, "node_id")
      Json::object(fields)
    })
    return self.show(Json::array(labels), row => {
      columns([
        @ops.text(row, "name"),
        @ops.text(row, "description"),
        "#" + @ops.text(row, "color"),
      ])
    })
  }
  let name = args.required("label")
  let endpoint = base + "/" + @http.percent_encode(name)
  if action == "delete" {
    ignore(self.client.request(@http.Request::delete(endpoint)))
    return
  }
  let fields : Map[String, Json] = Map([])
  copy_strings(args, fields, [
    ("name", "new_name"),
    ("description", "description"),
  ])
  if args.value("color") is Some(input) {
    let color = input.strip_prefix("#").unwrap_or(input[:])
    guard color.length() == 6 && color.iter().all(c => c.is_ascii_hexdigit()) else {
      raise Failure("color must be a six-digit hex value")
    }
    fields["color"] = Json::string(color.to_owned())
  }
  let create = if action == "create" && args.flag("force") {
    let response = self.client.send(@http.Request::get(endpoint))
    if response.status == 404 {
      true
    } else {
      self.client.check(response)
      false
    }
  } else {
    action == "create"
  }
  if create {
    fields["name"] = Json::string(name)
  }
  guard !fields.is_empty() else { raise Failure("no changes requested") }
  let req = if create {
    @http.Request::post(base)
  } else {
    @http.Request::patch(endpoint)
  }
  ignore(self.client.request(req.body_json(Json::object(fields))))
}
