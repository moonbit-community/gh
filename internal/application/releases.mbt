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
        {
          "id": @ops.field(asset, "node_id"),
          "apiUrl": @ops.field(asset, "url"),
          "url": @ops.field(asset, "browser_download_url"),
          "contentType": @ops.field(asset, "content_type"),
          "createdAt": @ops.field(asset, "created_at"),
          "updatedAt": @ops.field(asset, "updated_at"),
          "downloadCount": @ops.field(asset, "download_count"),
          "digest": Json::string(@ops.text(asset, "digest")),
          "label": Json::string(@ops.text(asset, "label")),
          "name": @ops.field(asset, "name"),
          "size": @ops.field(asset, "size"),
          "state": @ops.field(asset, "state"),
        }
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
      [tag, file] => (Some(tag), Some(file))
      [file] => (None, Some(file))
      _ => (args.value("tag"), None)
    }
    let digest = if asset is Some(path) {
      Some(@sigstore.ArtifactDigest::of_bytes((self.app.io.read)(path)))
    } else {
      None
    }
    let tag = match name {
      Some(tag) => tag
      None =>
        @ops.latest_tag(self.client, repo).unwrap_or_error(
          Failure("no release found"),
        )
    }
    let release = @ops.verify_release(
      self.client,
      repo,
      tag,
      digest,
      self.app.cache,
    )
    if args.value("format") is Some(_) {
      let cert = signing_certificate(release.bundle)
      let signer = release.result.claims.subject_names
        .get(0)
        .unwrap_or_error(Failure("missing release signer"))
      let result = verification_output(
        "",
        "^" + quote_pattern(signer) + "$",
        cert,
        release.result,
        {},
        None,
      )
      return self.app.json(
        {
          "attestation": {
            "bundle": release.bundle,
            "bundle_url": "",
            "initiator": "",
          },
          "verificationResult": result,
        },
        filter,
      )
    }
    let out = StringBuilder()
    let file = asset
      .unwrap_or("")
      .replace_all(old="\\", new="/")
      .split("/")
      .last()
      .unwrap_or("")
      .to_owned()
    if digest is Some(hash) {
      out.write_string("Calculated digest for \{file}: \{hash}\n")
    }
    out.write_string(
      "Resolved tag \{tag} to \{release.reference}\nLoaded attestation from GitHub API\n",
    )
    if asset is Some(_) {
      out.write_string(
        "\n✓ Verification succeeded! \{file} is present in release \{tag}\n",
      )
    } else {
      out.write_string("✓ Release \{tag} verified!\n\nAssets\n")
      for item in release.subjects {
        if item
          is {
            "name": String(name),
            "digest": { "sha256": String(hash), .. },
            ..
          } {
          out.write_string(columns([name, "sha256:" + hash]) + "\n")
        }
      }
      out.write_char('\n')
    }
    return self.app.io.print(out.to_string().replace_all(old="\u001b", new=""))
  }
  if action == "list" {
    let order = args.value("order").unwrap_or("desc")
    guard order is ("asc" | "desc") else {
      raise Failure("invalid release order")
    }
    let rows = @ops.releases(
      self.client,
      repo,
      if order == "asc" {
        @int.MAX_VALUE
      } else {
        args.limit()
      },
      exclude_drafts=args.flag("exclude-drafts"),
      exclude_prereleases=args.flag("exclude-pre-releases"),
    )
    if order == "asc" {
      rows.rev_in_place()
    }
    let rows = rows[:rows.length().min(args.limit())].to_owned()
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
    if args.flag("cleanup-tag") {
      ignore(
        self.client.request(
          @http.Request::delete(
            "repos/\{repo.slug()}/git/refs/tags/" + @http.percent_encode(tag),
          ),
        ),
      )
    }
    return
  }
  let new_tag = args.value("new-tag").unwrap_or(tag)
  if args.flag("verify-tag") {
    ignore(
      self.client.request(
        @http.Request::get(
          "repos/\{repo.slug()}/git/ref/tags/\{@http.percent_encode(new_tag)}",
        ),
      ),
    )
  }
  let fields : Map[String, Json] = Map([])
  copy_strings(args, fields, [
    ("discussion-category", "discussion_category_name"),
    ("new-tag", "tag_name"),
  ])
  if args.flag_value("latest") is Some(value) {
    fields["make_latest"] = Json::string(value.to_string())
  }
  if args.flag("fail-on-no-commits") &&
    @ops.latest_tag(self.client, repo) is Some(last) {
    let target = match args.value("target") {
      Some(name) => name
      None => @ops.text(@ops.repository(self.client, repo), "default_branch")
    }
    let compare = "repos/\{repo.slug()}/compare/" +
      @http.percent_encode(last) +
      "..." +
      @http.percent_encode(target)
    if self.client.request(@http.Request::get(compare))
      is { "ahead_by": Number(0, ..), .. } {
      raise Failure("no commits since the last release")
    }
  }
  if args.flag("notes-from-tag") {
    guard !tag.has_prefix("-") else { raise Failure("invalid tag") }
    let refname = "refs/tags/" + tag
    let message = (self.app.io.git)([
      "for-each-ref", "--format=%(contents)", refname,
    ])
    guard !message.is_empty() else { raise Failure("could not find local tag") }
    fields["body"] = Json::string(message)
  }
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
  if args.value("notes-start-tag") is Some(last) {
    let params = {
      "tag_name": Json::string(tag),
      "previous_tag_name": Json::string(last),
    }
    copy_strings(args, params, [("target", "target_commitish")])
    let generated = self.client.request(
      @http.Request::post("repos/\{repo.slug()}/releases/generate-notes").body_json(
        Json::object(params),
      ),
    )
    guard generated is { "body": String(notes), .. } else {
      raise Failure("missing generated notes")
    }
    let prefix = if fields.get("body") is Some(String(body)) {
      body + "\n\n"
    } else {
      ""
    }
    fields["body"] = Json::string(prefix + notes)
    fields.remove("generate_release_notes")
  }
  let uploads = self.uploads()
  let publish = !uploads.is_empty() && !args.flag("draft")
  let publication : Map[String, Json] = { "draft": false }
  if publish {
    fields["draft"] = true
    for key in ["make_latest", "discussion_category_name"] {
      if fields.get(key) is Some(value) {
        publication[key] = value
        fields.remove(key)
      }
    }
  }
  let receipt = @ops.update_release(
    self.client,
    repo,
    tag,
    fields,
    create=action == "create",
  )
  let url = @ops.url(receipt)
  if !uploads.is_empty() {
    let id = @ops.text(receipt, "id")
    guard id =~ re"^[1-9][0-9]*$" && receipt is { "draft": true, .. } else {
      raise Failure("could not verify release draft, check " + url)
    }
    for { name, data, label, } in uploads {
      self.client.upload_asset(repo, id, name, data, label?) catch {
        _ => raise Failure("could not upload \{name} to draft \{url}")
      }
    }
    if publish {
      let result = self.client.request(
        @http.Request::patch("repos/\{repo.slug()}/releases/\{id}").body_json(
          Json::object(publication),
        ),
      ) catch {
        _ => raise Failure("could not confirm publication, check \{url}")
      }
      guard result is { "draft": false, .. } && @ops.text(result, "id") == id else {
        raise Failure("could not confirm publication, check " + url)
      }
      return self.app.io.print(@ops.url(result) + "\n")
    }
  }
  self.app.io.print(url + "\n")
}
