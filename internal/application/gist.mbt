///|
fn gist_id(text : String) -> String raise {
  let id = text.split("/").last().unwrap_or("")
  guard !id.is_empty() && id.iter().all(c => c.is_ascii_hexdigit()) else {
    raise Failure("invalid gist ID")
  }
  id.to_owned()
}

///|
async fn Context::gists(self : Context, action : String) -> Unit {
  let args = self.args
  if action == "list" {
    let count = @cli.positive(args.value("limit").unwrap_or("10"), "limit")
    let rows = @ops.collect(self.client, @http.Request::get("gists"), count, keep=fn(
      row,
    ) {
      (!args.flag("public") || row is { "public": true, .. }) &&
      (!args.flag("secret") || row is { "public": false, .. })
    })
    return self.show(Json::array(rows), fn(row) {
      let files = if row is { "files": Object(map), .. } {
        map.length()
      } else {
        0
      }
      let visibility = if row is { "public": true, .. } {
        "public"
      } else {
        "secret"
      }
      columns([
        @ops.text(row, "id"),
        @ops.text(row, "description"),
        files.to_string(),
        visibility,
        @ops.text(row, "updated_at"),
      ])
    })
  }
  let endpoint = if action == "create" {
    "gists"
  } else {
    "gists/" + gist_id(args.required("id"))
  }
  if action == "delete" {
    ignore(self.client.request(@http.Request::delete(endpoint)))
    return
  }
  if action == "clone" {
    let id = gist_id(args.required("id"))
    let command = ["clone", "--", "https://gist.\{self.client.host}/\{id}.git"]
    if args.value("directory") is Some(dir) {
      command.push(dir)
    }
    ignore((self.app.io.git)(command))
    return
  }
  if action == "view" {
    let row = self.client.request(@http.Request::get(endpoint))
    guard row is { "files": Object(files), .. } else {
      raise Failure("missing gist files")
    }
    let wanted = args.value("filename")
    if wanted is Some(name) && !files.contains(name) {
      raise Failure("file not in gist")
    }
    for name, file in files {
      if wanted is Some(s) && name != s {
        continue
      }
      if args.flag("files") {
        self.app.io.print(clean(name) + "\n")
        continue
      }
      if file is { "truncated": true, .. } {
        raise Failure("GitHub truncated this gist file")
      }
      if files.length() > 1 && wanted is None && !args.flag("raw") {
        self.app.io.print("== " + clean(name) + " ==\n")
      }
      self.app.io.print(
        @ops.text(file, "content").replace_all(old="\u001b", new=""),
      )
    }
    return
  }
  let fields : Map[String, Json] = Map([])
  let files : Map[String, Json] = Map([])
  copy_strings(args, fields, [("desc", "description")])
  if action == "rename" {
    files[args.required("old")] = {
      "filename": Json::string(args.required("new")),
    }
  } else {
    let paths = [
      ..args.values("files"),
      ..args.values("add"),
      ..args.values("file"),
    ]
    for path in paths {
      let fallback = if path == "-" {
        "gistfile1.txt"
      } else {
        path.split("/").last().unwrap_or("").to_owned()
      }
      let name = if paths.length() == 1 {
        args.value("filename").unwrap_or(fallback)
      } else {
        fallback
      }
      guard !files.contains(name) else {
        raise Failure("duplicate gist filename")
      }
      files[name] = {
        "content": Json::string(@utf8.decode((self.app.io.read)(path))),
      }
    }
    if args.value("remove") is Some(name) {
      files[name] = Json::null()
    }
  }
  if !files.is_empty() {
    fields["files"] = Json::object(files)
  }
  guard !fields.is_empty() else { raise Failure("no changes requested") }
  let req = if action == "create" {
    fields["public"] = Json::boolean(args.flag("public"))
    @http.Request::post(endpoint)
  } else {
    @http.Request::patch(endpoint)
  }
  let result = self.client.request(req.body_json(Json::object(fields)))
  self.app.io.print(@ops.url(result) + "\n")
}
