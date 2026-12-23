///|
priv struct Skill {
  name : String
  path : String
  files : Map[String, Bytes]
  header : Map[String, @yaml.Yaml]
  body : String
}

///|
fn skill_text(fields : Map[String, @yaml.Yaml], key : String) -> String {
  if fields.get(key) is Some(String(value)) {
    value
  } else {
    ""
  }
}

///|
fn Skill::parse(path : String, files : Map[String, Bytes]) -> Skill raise {
  let source = @utf8.decode(files["SKILL.md"]).replace_all(old="\r\n", new="\n")
  guard source.strip_prefix("---\n") is Some(text) &&
    text.split_once("\n---") is Some((yaml, body)) &&
    (body.is_empty() || body.has_prefix("\n")) &&
    @yaml.Yaml::load_from_string(yaml.to_owned()) is [Map(header)] else {
    raise Failure("invalid SKILL.md frontmatter in " + path)
  }
  let name = skill_text(header, "name")
  guard name =~ re"^[a-z0-9][a-z0-9\-]{0,63}$" &&
    !name.has_suffix("-") &&
    !name.contains("--") &&
    !skill_text(header, "description").trim().is_empty() else {
    raise Failure("invalid skill name or description in " + path)
  }
  { name, path, files, header, body: body.to_owned(), }
}

///|
fn Skill::metadata(self : Skill) -> Map[String, @yaml.Yaml] {
  match self.header.get("metadata") {
    Some(Map(fields)) => fields
    _ => Map([])
  }
}

///|
fn Skill::document(self : Skill) -> Bytes raise {
  let doc = @yaml.Yaml::Map(self.header)
  let yaml = doc.dump()
  guard @yaml.Yaml::load_from_string(yaml) == [doc] else {
    raise Failure("cannot preserve SKILL.md metadata")
  }
  @utf8.encode(
    "---\n" +
    yaml.strip_prefix("---\n").unwrap_or(yaml[:]).trim_end().to_owned() +
    "\n---" +
    self.body,
  )
}

///|
fn skill_path(name : String, hidden : Bool) -> Bool {
  !name.is_empty() &&
  name
  .split("/")
  .all(part => {
    !(part is ("" | "." | "..")) &&
    !part.contains_any(chars="\\:") &&
    !part.equal_ignore_ascii_case(".git") &&
    (hidden || !part.has_prefix(".")) &&
    !part.iter().any(c => c.is_ascii_control())
  })
}

///|
async fn local_skill_files(
  io : @host.Host,
  dir : String,
  hidden : Bool,
) -> Map[String, Bytes] {
  let files = Map([])
  let mut bytes = 0
  async fn read(path : String, inside : Bool) -> Unit {
    let entries = (io.entries)(
      if path.is_empty() {
        dir
      } else {
        dir + "/" + path
      },
    )
    let keep = inside || entries.contains(("SKILL.md", @host.File))
    for (name, kind) in entries {
      let file = if path.is_empty() { name } else { path + "/" + name }
      if !skill_path(file, hidden) {
        continue
      }
      match kind {
        Folder =>
          if keep || !(name is ("node_modules" | "_build" | "vendor")) {
            read(file, keep)
          }
        File if keep => {
          let data = (io.read)(dir + "/" + file)
          bytes += data.length()
          guard bytes <= 128 * 1024 * 1024 && files.length() < 10000 else {
            raise Failure("skill files too large")
          }
          files[file] = data
        }
        Link if keep => raise Failure("skill contains a symbolic link")
        _ => ()
      }
    }
  }
  read("", false)
  files
}

///|
fn discover_skills(
  files : Map[String, Bytes],
  choice : String?,
  allow_empty~ : Bool = false,
) -> Array[Skill] raise {
  let result = []
  let names : Map[String, Bool] = Map([])
  for path, _ in files {
    guard path == "SKILL.md" || path.has_suffix("/SKILL.md") else { continue }
    let folder = path[:path.length() - 8].trim_end(chars="/").to_owned()
    let prefix = if folder.is_empty() { "" } else { folder + "/" }
    let items = Map([])
    for file, value in files {
      if file.strip_prefix(prefix) is Some(key) {
        items[key.to_owned()] = value
      }
    }
    let skill = Skill::parse(folder, items)
    if choice is Some(key) && key != folder && key != skill.name {
      continue
    }
    guard !names.contains(skill.name) else {
      raise Failure("duplicate skill: " + skill.name)
    }
    names[skill.name] = true
    result.push(skill)
  }
  guard allow_empty || !result.is_empty() else {
    raise Failure("no matching skill found")
  }
  result
}

///|
async fn Context::remote_skills(
  self : Context,
  slug : String,
  pin : String?,
  choice : String?,
  follow_upstream~ : Bool = false,
) -> Array[Skill] {
  let repo = source_repository(slug, self.client.host)
  guard repo.host == self.client.host else {
    raise Failure("skill source host mismatch")
  }
  let base = "repos/" + repo.slug()
  let ref_name = if pin is Some(value) {
    value
  } else {
    let reply = self.client.send(@http.Request::get(base + "/releases/latest"))
    if reply.status == 404 {
      "HEAD"
    } else {
      self.client.check(reply)
      guard reply.json() is { "tag_name": String(tag), .. } else {
        raise Failure("invalid latest release")
      }
      tag
    }
  }
  let commit = self.client.request(
    @http.Request::get(base + "/commits/" + @http.percent_encode(ref_name)),
  )
  guard commit is { "sha": String(sha), .. } && sha =~ re"^[a-f0-9]{40}$" else {
    raise Failure("invalid skill commit")
  }
  let archive = read_zip(self.client.download(base + "/zipball/" + sha))
  let files = Map([])
  for entry in archive.entries() {
    guard entry.name().split_once("/") is Some((_, name)) &&
      skill_path(name.to_owned(), self.args.flag("allow-hidden-dirs")) else {
      continue
    }
    files[name.to_owned()] = entry.data().to_owned()
  }
  let items = discover_skills(files, choice)
  for index, item in items {
    let meta = item.metadata()
    let upstream = skill_text(meta, "github-repo")
    if follow_upstream &&
      !upstream.is_empty() &&
      upstream != "https://" + repo.host + "/" + repo.slug() {
      guard self.remote_skills(upstream, pin, Some(item.name)) is [original] &&
        original.name == item.name else {
        raise Failure("expected a single matching upstream skill")
      }
      items[index] = original
      continue
    }
    for
      key in [
        "local-path", "github-tree-sha", "github-pinned", "github-owner", "github-sha",
      ] {
      meta.remove(key)
    }
    meta["github-repo"] = String("https://" + repo.host + "/" + repo.slug())
    meta["github-ref"] = String(sha)
    meta["github-path"] = String(item.path)
    if pin is Some(value) {
      meta["github-pinned"] = String(value)
    }
    item.header["metadata"] = Map(meta)
  }
  items
}

///|
fn source_repository(value : String, host : String) -> @github.Repository raise {
  @github.Repository::parse(value, default_host=host) catch {
    _ =>
      raise Diagnostic(
        "expected the \"[HOST/]OWNER/REPO\" format, got " +
        Json::string(value).stringify(),
      )
  }
}
