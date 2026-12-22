///|
fn safe_name(name : String) -> String raise {
  guard !(name is ("" | "." | "..")) &&
    !name.contains_any(chars="/\\:") &&
    !name.iter().any(c => c.is_ascii_control()) else {
    raise Failure("unsafe download filename")
  }
  name
}

///|
fn patterns(args : @cli.Arguments) -> Array[String] raise {
  let list = args.values("pattern")
  guard list.iter().all(@glob.is_valid_pattern) else {
    raise Failure("invalid glob pattern")
  }
  list
}

///|
async fn Context::save_asset(
  self : Context,
  name : String,
  endpoint : String,
  binary~ : Bool,
) -> Unit {
  let args = self.args
  let path = match args.value("output") {
    Some(path) => path
    None => {
      let dir = args.value("dir").unwrap_or(".")
      let filename = safe_name(name)
      (self.app.io.directory)(dir)
      dir + "/" + filename
    }
  }
  if args.flag("skip-existing") && path != "-" && (self.app.io.exists)(path) {
    return
  }
  let bytes = self.client.download(endpoint, binary~)
  if path == "-" {
    if !args.flag("allow-escape-sequences") && bytes.iter().any(b => b == 27) {
      raise Failure("download contains terminal escape sequences")
    }
    return (self.app.io.stdout)(bytes)
  }
  (self.app.io.write)(path, bytes, args.flag("clobber"))
}

///|
async fn Context::assets(self : Context, action : String) -> Unit {
  let args = self.args
  let repo = self.repository()
  let tag = args.value("tag")
  let filters = patterns(args)
  let base = "repos/\{repo.slug()}"
  if args.value("archive") is Some(format) {
    let kind = match format {
      "zip" => "zipball"
      "tar.gz" => "tarball"
      _ => raise Failure("expected zip or tar.gz")
    }
    let name = match tag {
      Some(s) => s
      None => @ops.text(@ops.release(self.client, repo, None), "tag_name")
    }
    let filename = repo.name +
      "-" +
      name.replace_all(old="/", new="-") +
      "." +
      format
    return self.save_asset(
      filename,
      "\{base}/\{kind}/\{@http.percent_encode(name)}",
      binary=false,
    )
  }
  if tag is None && filters.is_empty() {
    raise Failure("provide a tag, --pattern or --archive")
  }
  let release = @ops.release(self.client, repo, tag)
  guard release is { "assets": Array(assets), .. } else {
    raise Failure("missing asset metadata")
  }
  let endpoints : Map[String, String] = Map([])
  for asset in assets {
    let id = @ops.text(asset, "id")
    guard id =~ re"^[0-9]+$" else { raise Failure("invalid asset ID") }
    endpoints[@ops.text(asset, "name")] = "\{base}/releases/assets/\{id}"
  }
  if action == "download" {
    let names = endpoints
      .keys()
      .filter(name => {
        filters.is_empty() || @glob.match_any_pattern(filters, name)
      })
      .collect()
    guard !names.is_empty() else { raise Failure("no matching assets") }
    if args.value("output") is Some(_) && names.length() != 1 {
      raise Failure("--output requires one asset")
    }
    for name in names {
      self.save_asset(name, endpoints[name], binary=true)
    }
  } else if action == "delete-asset" {
    let url = endpoints
      .get(args.required("asset"))
      .unwrap_or_error(Failure("asset not found"))
    ignore(self.client.request(@http.Request::delete(url)))
  } else {
    for file in args.values("files") {
      let path = file.before("#").unwrap_or(file[:]).to_owned()
      let name = safe_name(path.split("/").last().unwrap_or("").to_owned())
      let bytes = (self.app.io.read)(path)
      if endpoints.get(name) is Some(url) {
        guard args.flag("clobber") else {
          raise Failure("asset already exists: " + name)
        }
        ignore(self.client.request(@http.Request::delete(url)))
      }
      self.client.upload_asset(
        repo,
        @ops.text(release, "id"),
        name,
        bytes,
        label?=file.after("#").map(v => v.to_owned()),
      )
    }
  }
}
