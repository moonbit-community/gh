///|
fn release_fields(row : Json) -> Json {
  let fields = common_fields(row)
  for
    (name, key) in [
      ("apiUrl", "url"),
      ("databaseId", "id"),
      ("id", "node_id"),
      ("isDraft", "draft"),
      ("isPrerelease", "prerelease"),
      ("isImmutable", "immutable"),
    ] {
    fields[name] = @ops.field(row, key)
  }
  if row is { "assets": Array(assets), .. } {
    fields["assets"] = Json::array(
      assets.map(fn(asset) {
        let fields = common_fields(asset)
        fields["url"] = @ops.field(asset, "browser_download_url")
        fields["apiUrl"] = @ops.field(asset, "url")
        Json::object(fields)
      }),
    )
  }
  Json::object(fields)
}

///|
fn release_row(row : Json) -> String {
  let state = match row {
    { "isDraft": true, .. } => "Draft"
    { "isPrerelease": true, .. } => "Pre-release"
    { "isLatest": true, .. } => "Latest"
    _ => ""
  }
  let tag = @ops.text(row, "tagName")
  let name = @ops.text(row, "name")
  columns([
    if name.is_empty() {
      tag
    } else {
      name
    },
    state,
    tag,
    @ops.text(row, "publishedAt"),
  ])
}

///|
async fn Context::releases(self : Context, action : String) -> Unit {
  if action is ("upload" | "download" | "delete-asset") {
    return self.assets(action)
  }
  let args = self.args
  let repo = self.repository()
  if action is ("verify" | "verify-asset") {
    guard args.value("format") is (None | Some("json")) else {
      raise Failure("expected --format json")
    }
    let filter = output_filter(args)
    let (name, asset) = match args.values("paths") {
      [tag, file] => (Some(tag), Some((self.app.io.read)(file)))
      [file] => (None, Some((self.app.io.read)(file)))
      _ => (args.value("tag"), None)
    }
    let tag = match name {
      Some(tag) => tag
      None =>
        @ops.latest_tag(self.client, repo).unwrap_or_error(
          Failure("no release found"),
        )
    }
    let result = @ops.verify_release(self.client, repo, tag, asset)
    if args.value("format") is Some(_) {
      return self.app.json(result, filter)
    }
    self.app.io.print(
      "✓ Verified \{if asset is Some(_) {"asset in release"} else {"release"}} \{tag}\n",
    )
    if asset is None &&
      result
      is {
        "verificationResult": {
          "statement": { "subject": Array(items), .. },
          ..
        },
        ..
      } {
      for item in items {
        if item
          is {
            "name": String(name),
            "digest": { "sha256": String(hash), .. },
            ..
          } {
          self.app.io.print(columns([name, "sha256:" + hash]) + "\n")
        }
      }
    }
    return
  }
  if action == "list" {
    let rows = @ops.releases(
      self.client,
      repo,
      args.limit(),
      exclude_drafts=args.flag("exclude-drafts"),
      exclude_prereleases=args.flag("exclude-pre-releases"),
    )
    let latest = if !rows.is_empty() &&
      (args.value("json") is None || args.csv("json").contains("isLatest")) {
      @ops.latest_tag(self.client, repo)
    } else {
      None
    }
    self.show(
      Json::array(
        rows.map(fn(row) {
          let data = release_fields(row)
          if data is Object(fields) {
            fields["isLatest"] = Json::boolean(
              latest == Some(@ops.text(row, "tag_name")),
            )
          }
          data
        }),
      ),
      release_row,
    )
    return
  }
  if action == "view" {
    if args.flag("web") {
      let path = args
        .value("tag")
        .map(tag => "tag/" + @http.percent_encode(tag))
        .unwrap_or("latest")
      return (self.app.io.open_url)(
        "https://\{repo.host}/\{repo.slug()}/releases/\{path}",
      )
    }
    let row = @ops.release(self.client, repo, args.value("tag"))
    self.show(release_fields(row), fn(row) {
      let lines = [
        for key in ["name", "tagName", "url", "publishedAt"] => {
          key + ":\t" + @ops.text(row, key)
        }
      ]
      if row is { "assets": Array(items), .. } {
        for item in items {
          lines.push("asset:\t" + @ops.text(item, "name"))
        }
      }
      lines.push("--")
      lines.push(@ops.text(row, "body"))
      lines.join("\n")
    })
    return
  }
  let tag = args.required("tag")
  if action == "delete" {
    let release = @ops.release(self.client, repo, Some(tag))
    let id = @ops.text(release, "id")
    guard id =~ re"^[0-9]+$" else { raise Failure("missing release ID") }
    ignore(
      self.client.request(
        @http.Request::delete("repos/\{repo.slug()}/releases/\{id}"),
      ),
    )
    return
  }
  if args.flag("verify-tag") {
    ignore(
      self.client.request(
        @http.Request::get(
          "repos/\{repo.slug()}/git/ref/tags/\{@http.percent_encode(tag)}",
        ),
      ),
    )
  }
  let fields : Map[String, Json] = Map([])
  for
    (key, target) in [
      ("title", "name"),
      ("target", "target_commitish"),
      ("notes", "body"),
    ] {
    if args.value(key) is Some(s) {
      fields[target] = Json::string(s)
    }
  }
  if args.value("notes-file") is Some(file) {
    fields["body"] = Json::string(@utf8.decode((self.app.io.read)(file)))
  }
  for
    (key, target) in [
      ("draft", "draft"),
      ("prerelease", "prerelease"),
      ("generate-notes", "generate_release_notes"),
    ] {
    if args.flag_value(key) is Some(v) {
      fields[target] = Json::boolean(v)
    }
  }
  self.app.io.print(
    @ops.update_release(
      self.client,
      repo,
      tag,
      fields,
      create=action == "create",
    ) +
    "\n",
  )
}
