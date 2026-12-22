///|
async fn Context::templates(
  self : Context,
  resource : String,
  action : String,
) -> Unit {
  let license = resource == "license"
  let base = if license { "licenses" } else { "gitignore/templates" }
  if action == "list" {
    let data = self.client.request(@http.Request::get(base))
    guard data is Array(_) else { raise Failure("expected templates") }
    return self.show(data, fn(row) {
      if row is String(name) {
        name
      } else {
        columns([
          @ops.text(row, "key"),
          @ops.text(row, "spdx_id"),
          @ops.text(row, "name"),
        ])
      }
    })
  }
  let name = self.args.required("name")
  let key = if license { name.to_lower() } else { name }
  let row = self.client.request(
    @http.Request::get(base + "/" + @http.percent_encode(key)),
  )
  if self.args.flag("web") {
    return (self.app.io.open_url)(
      "https://choosealicense.com/licenses/" + @http.percent_encode(key),
    )
  }
  let content = @ops.field(row, if license { "body" } else { "source" })
  guard content is String(source) else {
    raise Failure("missing template content")
  }
  self.app.io.print(source)
}

///|
async fn Context::repo_resource(
  self : Context,
  resource : String,
  action : String,
) -> Unit {
  if resource is ("license" | "gitignore") {
    return self.templates(resource, action)
  }
  if self.args.flag("web") {
    return (self.app.io.open_url)(
      "https://\{self.client.host}/\{self.repository().slug()}/settings/key_links",
    )
  }
  let args = self.args
  let link = resource == "autolink"
  let base = "repos/" +
    self.repository().slug() +
    (if link { "/autolinks" } else { "/keys" })
  let url = if args.value("id") is Some(id) {
    guard id =~ re"^[1-9][0-9]*$" else { raise Failure("invalid ID") }
    base + "/" + id
  } else {
    base
  }
  match action {
    "delete" => ignore(self.client.request(@http.Request::delete(url)))
    "create" => {
      let template = args.required("url")
      guard template.contains("<num>") else {
        raise Failure("the URL template must contain <num>")
      }
      let data : Json = {
        "key_prefix": Json::string(args.required("name")),
        "url_template": Json::string(template),
        "is_alphanumeric": Json::boolean(!args.flag("numeric")),
      }
      let row = self.client.request(@http.Request::post(url).body_json(data))
      guard row is { "id": Number(_) as id, .. } else {
        raise Failure("missing autolink ID")
      }
      self.app.io.print(
        "✓ Created repository autolink " +
        id.stringify() +
        " on " +
        self.repository().slug() +
        "\n",
      )
    }
    "add" => {
      let key = self.ssh_public_key(args.required("name"))
      let fields = {
        "key": Json::string(key),
        "read_only": Json::boolean(!args.flag("allow-write")),
      }
      copy_strings(args, fields, [("title", "title")])
      ignore(
        self.client.request(
          @http.Request::post(url).body_json(Json::object(fields)),
        ),
      )
    }
    _ => {
      let rows = if action == "view" {
        Json::object(
          common_fields(self.client.request(@http.Request::get(url))),
        )
      } else {
        let items = @ops.collect(
          self.client,
          @http.Request::get(base),
          @int.MAX_VALUE,
        )
        if !link {
          return self.deploy_keys(items)
        }
        Json::array(items.map(row => Json::object(common_fields(row))))
      }
      let keys = ["id", "keyPrefix", "urlTemplate"]
      self.show(rows, row => columns([ for key in keys => @ops.text(row, key) ]))
    }
  }
}

///|
/// gh 2.102 exports the complete REST deploy-key record after checking
/// the requested field names. Its JSON tags differ from the CLI names.
async fn Context::deploy_keys(self : Context, rows : Array[Json]) -> Unit {
  if self.args.value("json") is Some(_) {
    for field in self.args.csv("json") {
      guard field is ("id" | "key" | "title" | "createdAt" | "readOnly") else {
        raise Failure("unknown JSON field: " + field)
      }
    }
    let data : Array[Json] = rows.map(row => {
      "id": @ops.field(row, "id"),
      "key": @ops.field(row, "key"),
      "title": @ops.field(row, "title"),
      "created_at": @ops.field(row, "created_at"),
      "read_only": @ops.field(row, "read_only"),
    })
    return self.app.json(Json::array(data), output_filter(self.args))
  }
  self.show(Json::array(rows), row => {
    columns([
      @ops.text(row, "id"),
      @ops.text(row, "title"),
      if row is { "read_only": true, .. } {
        "read-only"
      } else {
        "read-write"
      },
      @ops.text(row, "key"),
      @ops.text(row, "created_at"),
    ])
  })
}
