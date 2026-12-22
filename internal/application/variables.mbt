///|
async fn Context::variables(self : Context, action : String) -> Unit {
  let args = self.args
  let app = args.value("app").unwrap_or("actions")
  guard app is ("actions" | "dependabot") &&
    (app == "actions" || args.value("env") is None) else {
    raise Failure("invalid secret application or scope")
  }
  let scope = if args.value("org") is Some(org) {
    "orgs/\{@http.percent_encode(org)}/\{app}"
  } else if args.value("env") is Some(env) {
    "repos/\{self.repository().slug()}/environments/\{@http.percent_encode(env)}"
  } else {
    "repos/\{self.repository().slug()}/\{app}"
  }
  let resource = if args.command is Secret { "secrets" } else { "variables" }
  let base = scope + "/" + resource
  if action == "list" {
    let rows = @ops.collect(
      self.client,
      @http.Request::get(base),
      @int.MAX_VALUE,
      envelope=resource,
    )
    return self.show(
      Json::array(rows.map(row => Json::object(common_fields(row)))),
      fn(row) {
        let cols = [@ops.text(row, "name")]
        if args.command is Variable {
          cols.push(@ops.text(row, "value"))
        }
        cols.push(@ops.text(row, "updatedAt"))
        columns(cols)
      },
    )
  }
  let name = args.required("name")
  guard name =~ re"^[a-zA-Z_][a-zA-Z0-9_]*$" else {
    raise Failure("invalid name")
  }
  let endpoint = base + "/" + name
  match action {
    "delete" => ignore(self.client.request(@http.Request::delete(endpoint)))
    "get" => {
      let data = self.client.request(@http.Request::get(endpoint))
      self.show(Json::object(common_fields(data)), row => {
        @ops.text(row, "value")
      })
    }
    "set" => {
      let body : Map[String, Json] = Map([])
      if args.value("org") is Some(_) {
        let visibility = args.value("visibility").unwrap_or("private")
        guard visibility is ("all" | "private") else {
          raise Failure("expected all or private")
        }
        body["visibility"] = Json::string(visibility)
      }
      if args.command is Secret {
        let raw = match args.value("body") {
          Some(s) => @utf8.encode(s)
          None => {
            let bytes = (self.app.io.read)("-")
            let mut end = bytes.length()
            while end > 0 && bytes[end - 1] is (10 | 13) {
              end -= 1
            }
            bytes[:end].to_owned()
          }
        }
        guard raw.length() <= 48 * 1024 else {
          raise Failure("secret exceeds 48 KiB")
        }
        let key = self.client.request(@http.Request::get(base + "/public-key"))
        guard key is { "key_id": String(id), "key": String(public_key), .. } else {
          raise Failure("missing GitHub public key")
        }
        let encrypted = @seal.secret(public_key, raw)
        if args.flag("no-store") {
          return self.app.io.print(encrypted + "\n")
        }
        body["key_id"] = Json::string(id)
        body["encrypted_value"] = Json::string(encrypted)
        ignore(
          self.client.request(
            @http.Request::put(endpoint).body_json(Json::object(body)),
          ),
        )
        return
      }
      let content = match args.value("body") {
        Some(s) => s
        None =>
          @utf8.decode((self.app.io.read)("-"))
          .trim_end(chars="\r\n")
          .to_owned()
      }
      let existing = self.client.send(@http.Request::get(endpoint))
      let req = if existing.status == 404 {
        @http.Request::post(base)
      } else {
        self.client.check(existing)
        @http.Request::patch(endpoint)
      }
      body["name"] = Json::string(name)
      body["value"] = Json::string(content)
      ignore(self.client.request(req.body_json(Json::object(body))))
    }
    _ => raise Failure("unknown action")
  }
}
