///|
async fn Context::skill_dir(self : Context) -> (String, String, String) {
  let args = self.args
  if args.value("dir") is Some(dir) {
    guard !dir.is_empty() &&
      args.value("agent") is None &&
      args.value("scope") is None else {
      raise Failure("--dir cannot be combined with --agent or --scope")
    }
    return (dir, "custom", "")
  }
  let agent = args.value("agent").unwrap_or("github-copilot")
  let scope = args.value("scope").unwrap_or("project")
  let folder = match agent {
    "github-copilot" => if scope == "user" { ".copilot" } else { ".agents" }
    "codex" => ".agents"
    "cursor" => if scope == "user" { ".cursor" } else { ".agents" }
    "claude-code" => ".claude"
    "gemini-cli" => if scope == "user" { ".gemini" } else { ".agents" }
    _ => raise Failure("unknown agent: " + agent)
  }
  let root = match scope {
    "project" =>
      (self.app.io.git)(["rev-parse", "--show-toplevel"]) catch {
        err =>
          if args.action is ("list" | "update") {
            (self.app.io.realpath)(".")
          } else {
            raise err
          }
      }
    "user" => (self.app.io.env)("HOME").unwrap_or_error(Failure("set HOME"))
    _ => raise Failure("expected project or user scope")
  }
  (root + "/" + folder + "/skills", scope, agent)
}

///|
async fn Context::skills(self : Context, action : String) -> Unit {
  let args = self.args
  let io = self.app.io
  if action == "search" {
    return self.skill_search()
  }
  if action == "publish" {
    let dir = args.value("directory").unwrap_or(".")
    let items = discover_skills(
      local_skill_files(io, dir, false),
      None,
      allow_empty=true,
    )
    if items.is_empty() {
      let directory = (io.realpath)(dir)
      raise Diagnostic(
        "no skills found in " +
        directory +
        "\n" +
        "  Expected SKILL.md in the directory, or skills in skills/*/SKILL.md,\n" +
        "  skills/{scope}/*/SKILL.md, {prefix}/skills/*/SKILL.md,\n" +
        "  {prefix}/skills/{scope}/*/SKILL.md, */SKILL.md, or\n" +
        "  plugins/*/skills/*/SKILL.md",
      )
    }
    for item in items {
      io.print("✓ " + item.name + "\n")
      if args.flag("fix") && !args.flag("dry-run") {
        let meta = item.metadata()
        let count = meta.length()
        for
          key in [
            "github-repo", "github-path", "github-tree-sha", "github-ref", "github-pinned",
            "local-path",
          ] {
          meta.remove(key)
        }
        if meta.length() == count {
          continue
        }
        if meta.is_empty() {
          item.header.remove("metadata")
        }
        (io.write)(dir + "/" + item.path + "/SKILL.md", item.document(), true)
      }
    }
    if args.flag("dry-run") {
      return (io.stderr)(
        "\nDry run complete. Use without --dry-run to publish.\n",
      )
    }
    if args.flag("fix") {
      return
    }
    guard args.value("tag") is Some(tag) else {
      return (io.stderr)(
        "\nValidation passed. Use --tag to publish non-interactively.\n",
      )
    }
    let url = (io.git)(["-C", dir, "remote", "get-url", "origin"])
    let repo = @github.Repository::parse(url, default_host=self.client.host)
    guard repo.host == self.client.host else {
      raise Failure("repository host mismatch")
    }
    let data = self.client.request(
      @http.Request::post("repos/" + repo.slug() + "/releases").body_json({
        "tag_name": Json::string(tag),
        "generate_release_notes": true,
      }),
    )
    return io.print(@ops.url(data) + "\n")
  }
  if action is ("list" | "update") {
    return self.installed_skills(action == "update")
  }
  let source = args.required("source")
  let (choice, pin) = match args.value("skill") {
    Some(name) if name.split_once("@") is Some((key, ref_name)) => {
      guard args.value("pin") is None && !ref_name.is_empty() else {
        raise Failure("conflicting skill versions")
      }
      (Some(key.to_owned()), Some(ref_name.to_owned()))
    }
    value => (value, args.value("pin"))
  }
  let items = if args.flag("from-local") {
    guard pin is None && !args.flag("upstream") else {
      raise Failure("local skills cannot use --pin or --upstream")
    }
    let source = (io.realpath)(source)
    let items = discover_skills(
      local_skill_files(io, source, args.flag("allow-hidden-dirs")),
      choice,
    )
    for item in items {
      let meta = item.metadata()
      for
        key in [
          "github-repo", "github-tree-sha", "github-ref", "github-path", "github-pinned",
          "github-owner", "github-sha",
        ] {
        meta.remove(key)
      }
      meta["local-path"] = String(
        if item.path.is_empty() {
          source
        } else {
          source + "/" + item.path
        },
      )
      item.header["metadata"] = Map(meta)
    }
    items
  } else {
    self.remote_skills(
      source,
      pin,
      choice,
      follow_upstream=args.flag("upstream"),
    )
  }
  if action == "install" && choice is None && !args.flag("all") {
    for item in items {
      io.print(
        columns([item.name, skill_text(item.header, "description")]) + "\n",
      )
    }
    return
  }
  guard items.length() == 1 || args.flag("all") else {
    raise Failure("select a skill or use --all")
  }
  if action == "preview" {
    for file, bytes in items[0].files {
      let text = @utf8.decode(bytes) catch { _ => "[binary]" }
      io.print(file + "\n" + text.replace_all(old="\u001b", new="") + "\n")
    }
    return
  }
  let (dir, _, _) = self.skill_dir()
  for item in items {
    if !args.flag("force") && (io.exists)(dir + "/" + item.name) {
      raise Failure("skill already installed: " + item.name)
    }
    item.files["SKILL.md"] = item.document()
  }
  (io.stderr)(
    "\n! Skills are not verified by GitHub and may contain prompt injections, hidden instructions, or malicious scripts. Always review skill contents before use.\n\n",
  )
  (io.directory)(dir)
  for item in items {
    (io.install)(dir + "/" + item.name, item.files, args.flag("force"), Skill)
    let display = if (io.env)("HOME") is Some(home) &&
      dir.has_prefix(home + "/") {
      "~" + dir[home.length():].to_owned()
    } else {
      dir
    }
    io.print("Installed \{item.name} (from \{source}) in \{display}\n")
    (io.stderr)("\n  " + item.name + "/\n")
    let files = item.files.keys().collect()
    files.sort_by(String::lexical_compare)
    for i, name in files {
      (io.stderr)(
        (if i == files.length() - 1 { "  └── " } else { "  ├── " }) +
        name +
        "\n",
      )
    }
  }
  (io.stderr)(
    "\n! Skills may contain prompt injections or malicious scripts.\n  Review the installed files before use.\n",
  )
}

///|
async fn Context::installed_skills(self : Context, update : Bool) -> Unit {
  let args = self.args
  let (dir, scope, agent) = self.skill_dir()
  let io = self.app.io
  let selected = args.values("args")
  let rows : Array[Json] = []
  let found : Map[String, Bool] = Map([])
  let pending = []
  for (name, kind) in (io.entries)(dir) {
    if !(kind is Folder) || (!selected.is_empty() && !selected.contains(name)) {
      continue
    }
    let folder = dir + "/" + name
    if !(io.exists)(folder + "/SKILL.md") {
      continue
    }
    let skill = Skill::parse(name, {
      "SKILL.md": (io.read)(folder + "/SKILL.md"),
    })
    let meta = skill.metadata()
    let repo = skill_text(meta, "github-repo")
    let pin = skill_text(meta, "github-pinned")
    let sha = skill_text(meta, "github-ref")
    let source = if repo.is_empty() {
      skill_text(meta, "local-path")
    } else {
      repo
    }
    if update {
      found[name] = true
      if repo.is_empty() || (!pin.is_empty() && !args.flag("unpin")) {
        continue
      }
      guard self.remote_skills(repo, None, Some(name)) is [new_skill] &&
        new_skill.name == name else {
        raise Failure("ambiguous skill update")
      }
      if sha == skill_text(new_skill.metadata(), "github-ref") &&
        !args.flag("force") &&
        !args.flag("unpin") {
        continue
      }
      if !args.flag("force") {
        guard sha =~ re"^[a-f0-9]{40}$" &&
          self.remote_skills(repo, Some(sha), Some(name)) is [previous] else {
          raise Failure("cannot establish the installed version of " + name)
        }
        let old_meta = previous.metadata()
        if pin.is_empty() {
          old_meta.remove("github-pinned")
        } else {
          old_meta["github-pinned"] = String(pin)
        }
        previous.files["SKILL.md"] = previous.document()
        guard local_skill_files(io, folder, true) == previous.files else {
          raise Failure(
            "local changes in " + name + " (use --force to discard)",
          )
        }
      }
      if !args.flag("dry-run") {
        new_skill.files["SKILL.md"] = new_skill.document()
        pending.push((folder, new_skill.files))
      }
      io.print(name + "\n")
    } else {
      let hosts : Array[String] = if agent.is_empty() { [] } else { [agent] }
      rows.push({
        "skillName": Json::string(name),
        "agentHosts": if hosts.is_empty() {
          Json::null()
        } else {
          @json.to_json(hosts)
        },
        "scope": Json::string(scope),
        "path": Json::string(folder),
        "sourceURL": Json::string(source),
        "version": Json::string(
          if sha.length() == 40 {
            sha[:7].to_owned()
          } else {
            sha
          },
        ),
        "pinned": Json::boolean(!pin.is_empty()),
      })
    }
  }
  if update {
    if found.is_empty() && selected.is_empty() {
      return (io.stderr)("No installed skills found.\n")
    }
    guard selected.all(key => found.contains(key)) else {
      raise Failure("skill not installed")
    }
    if !pending.is_empty() && !args.flag("all") {
      guard self.app.can_prompt() else {
        raise Diagnostic(
          "updates available; re-run with --all to apply, or run interactively to confirm",
        )
      }
      if !self.app.confirm("Update \{pending.length()} skill(s)?", default=true) {
        (io.stderr)("Update cancelled.\n")
        raise Exit(2)
      }
    }
    for (folder, files) in pending {
      (io.install)(folder, files, true, Skill)
    }
    return
  }
  self.show(Json::array(rows), row => {
    columns([
      @ops.text(row, "skillName"),
      if agent.is_empty() {
        "-"
      } else {
        agent
      },
      scope,
      @ops.text(row, "sourceURL"),
    ])
  })
}

///|
async fn Context::skill_search(self : Context) -> Unit {
  let args = self.args
  let query = args.values("args").join(" ")
  guard query.trim().length() >= 2 else {
    raise Failure("search query must be at least 2 characters")
  }
  let limit = @cli.positive(args.value("limit").unwrap_or("15"), "limit").min(
    100,
  )
  let page = @cli.positive(args.value("page").unwrap_or("1"), "page")
  let owner = if args.value("owner") is Some(name) {
    guard name =~ re"^[a-zA-Z0-9][a-zA-Z0-9\-]{0,38}$" &&
      !name.has_suffix("-") &&
      !name.contains("--") else {
      raise Failure("invalid owner")
    }
    " user:" + name
  } else {
    ""
  }
  let req = @http.Request::get("search/code")
    .query("q", "filename:SKILL.md " + query + owner)
    .query("per_page", limit.to_string())
    .query("page", page.to_string())
  guard self.client.request(req) is { "items": Array(items), .. } else {
    raise Failure("invalid skill results")
  }
  let rows : Array[Json] = []
  let stars : Map[String, Json] = Map([])
  let seen : Map[String, Bool] = Map([])
  for item in items {
    let path = @ops.text(item, "path")
    let slug = @ops.text(@ops.field(item, "repository"), "full_name")
    guard path.strip_suffix("/SKILL.md") is Some(folder) &&
      folder.split("/").last() is Some(name) else {
      continue
    }
    guard skill_path(path, false) else { continue }
    let ns = match folder.split("/").collect() {
      ["plugins", ns, "skills", _] | [.., "skills", ns, _] => ns.to_owned()
      [_] | [.., "skills", _] => ""
      _ => continue
    }
    let id = (slug + "/" + ns + "/" + name.to_owned()).to_lower()
    if seen.contains(id) {
      continue
    }
    seen[id] = true
    let repo = @github.Repository::parse(slug, default_host=self.client.host)
    let base = "repos/" + repo.slug()
    if !stars.contains(slug) {
      stars[slug] = @ops.field(
        @ops.repository(self.client, repo),
        "stargazers_count",
      )
    }
    let reply = self.client.send(
      @http.Request::get(base + "/contents/" + @http.percent_encode_path(path)).header(
        "Accept", "application/vnd.github.raw+json",
      ),
    )
    self.client.check(reply)
    let skill = Skill::parse(folder.to_owned(), { "SKILL.md": reply.bytes }) catch {
      _ => continue
    }
    rows.push({
      "repo": Json::string(slug),
      "skillName": Json::string(name.to_owned()),
      "path": Json::string(path),
      "description": Json::string(skill_text(skill.header, "description")),
      "stars": stars[slug],
      "namespace": Json::string(ns),
    })
  }
  self.show(Json::array(rows), row => {
    columns(
      [
        for key in ["skillName", "repo", "stars", "description"] => {
          @ops.text(row, key)
        }
      ],
    )
  })
}
