///|
fn Application::data_dir(self : Application) -> String raise {
  let env = self.io.env
  if env("XDG_DATA_HOME") is Some(dir) && !dir.is_empty() {
    return dir + "/gh"
  }
  env("HOME").unwrap_or_error(Failure("set HOME or XDG_DATA_HOME")) +
  "/.local/share/gh"
}

///|
async fn Application::copilot(
  self : Application,
  args : @cli.Arguments,
) -> Int32 {
  let folder = self.data_dir() + "/copilot"
  if args.flag("remove") {
    guard (self.io.exists)(folder) else {
      raise Diagnostic(
        "failed to remove Copilot CLI: Copilot CLI not installed through `gh`",
      )
    }
    (self.io.remove)(folder)
    return 0
  }
  let bin = folder +
    (if @async.platform is Windows { "/copilot.exe" } else { "/copilot" })
  (self.io.execute)(
    if (self.io.exists)(bin) {
      bin
    } else {
      "copilot"
    },
    args.values("args"),
  ) catch {
    Failure("could not start copilot") => {
      (self.io.stderr)("! Copilot CLI not installed")
      1
    }
    err => raise err
  }
}

///|
fn extension_name(raw : String) -> String raise {
  let name = raw.strip_prefix("gh-").unwrap_or(raw[:])
  guard name =~ re"^[a-zA-Z0-9][a-zA-Z0-9._\-]*$" else {
    raise Failure("invalid extension name")
  }
  "gh-" + name.to_owned()
}

///|
async fn Application::run_extension(
  self : Application,
  raw : String,
  args : Array[String],
) -> Int32? {
  guard raw =~ re"^[a-zA-Z0-9][a-zA-Z0-9._\-]*$" else { return None }
  let name = extension_name(raw)
  let dir = self.data_dir() catch { _ => return None }
  let path = dir + "/extensions/" + name + "/" + name
  if !(self.io.exists)(path) {
    if (self.io.exists)(path + ".mbtx") {
      return Some((self.io.execute)("moonx", [path + ".mbtx", ..args]))
    }
    return None
  }
  Some((self.io.execute)(path, args))
}

///|
async fn Context::extensions(self : Context, action : String) -> Unit {
  let args = self.args
  let io = self.app.io
  let root = self.app.data_dir() + "/extensions"
  if action is ("search" | "browse") {
    let terms = ["topic:gh-extension", ..args.values("args")]
    for key in ["owner", "license"] {
      for word in args.csv(key) {
        terms.push((if key == "owner" { "user" } else { key }) + ":" + word)
      }
    }
    let mut req = @http.Request::get("search/repositories").query(
      "q",
      terms.join(" "),
    )
    if args.value("sort") is Some(sort) {
      req = req
        .query("sort", sort)
        .query("order", args.value("order").unwrap_or("desc"))
    }
    if args.flag("web") {
      return (io.open_url)(
        "https://" +
        self.client.host +
        "/search?type=repositories&q=" +
        @http.percent_encode(terms.join(" ")),
      )
    }
    let rows = @ops.collect(self.client, req, args.limit(), envelope="items")
    let installed = (io.entries)(root).map(e => e.0)
    return self.show(
      Json::array(rows.map(row => search_fields(row, "repos"))),
      row => {
        columns([
          if installed.contains(@ops.text(row, "name")) {
            "installed"
          } else {
            ""
          },
          @ops.text(row, "fullName"),
          @ops.text(row, "description"),
        ])
      },
    )
  }
  if action == "exec" {
    let name = args.required("name")
    let code = self.app
      .run_extension(name, args.values("args"))
      .unwrap_or_error(
        Diagnostic("extension " + Json::string(name).stringify() + " not found"),
      )
    raise Exit(code)
  }
  if action == "create" {
    let name = extension_name(args.required("name"))
    guard args.value("precompiled") is None else {
      raise Failure("only script extensions can be scaffolded")
    }
    guard !(io.exists)(name) else {
      raise Failure("extension directory exists")
    }
    (io.directory)(name)
    let file = name + "/" + name + ".mbtx"
    (io.write)(
      file,
      @utf8.encode("///|\nfn main { println(\"Hello from " + name + "\") }\n"),
      false,
    )
    ignore((io.git)(["init", "--", name]))
    return
  }
  if action == "install" {
    let target = args.required("name")
    let local_path = target.has_prefix(".") || target.has_prefix("/")
    let repo = if local_path {
      None
    } else {
      Some(source_repository(target, self.client.host))
    }
    let folder = if repo is Some(r) {
      r.name
    } else if target == "." {
      (io.git)(["rev-parse", "--show-toplevel"])
      .split("/")
      .last()
      .unwrap_or("")
      .to_owned()
    } else {
      target.trim_end(chars="/").split("/").last().unwrap_or("").to_owned()
    }
    let name = extension_name(folder)
    guard name == folder else {
      raise Failure("extension repository name must start with gh-")
    }
    (io.directory)(root)
    let dest = root + "/" + name
    if (io.exists)(dest) {
      guard args.flag("force") &&
        repo is Some(r) &&
        (io.entries)(root).contains((name, @host.Folder)) else {
        raise Failure("extension already installed")
      }
      let remote = (io.git)(["-C", dest, "remote", "get-url", "origin"])
      guard remote == "https://" + r.host + "/" + r.slug() + ".git" &&
        args.value("pin") is None else {
        raise Failure("cannot upgrade an unrelated or pinned extension")
      }
      ignore((io.git)(["-C", dest, "pull", "--ff-only"]))
      return
    }
    if repo is Some(r) {
      let url = "https://" + r.host + "/" + r.slug() + ".git"
      ignore((io.git)(["clone", "--", url, dest]))
      errdefer @async.protect_from_cancel(() => (io.remove)(dest))
      if args.value("pin") is Some(pin) {
        guard !pin.has_prefix("-") else { raise Failure("invalid pin") }
        ignore((io.git)(["-C", dest, "checkout", "--detach", pin]))
      }
      guard (io.exists)(dest + "/" + name) ||
        (io.exists)(dest + "/" + name + ".mbtx") else {
        raise Failure("no executable in extension repository")
      }
    } else {
      guard (io.exists)(target + "/" + name) ||
        (io.exists)(target + "/" + name + ".mbtx") else {
        raise Failure("missing extension executable")
      }
      (io.link)(target, dest)
    }
    return
  }
  let selected = args.value("name").map(extension_name)
  guard selected is Some(_) || args.flag("all") || action == "list" else {
    raise Failure("specify an extension name or --all")
  }
  let entries = (io.entries)(root)
  for (name, kind) in entries {
    if !name.has_prefix("gh-") ||
      kind is File ||
      (selected is Some(n) && n != name) {
      continue
    }
    let dir = root + "/" + name
    if kind is Folder &&
      !(io.exists)(dir + "/" + name) &&
      !(io.exists)(dir + "/" + name + ".mbtx") {
      continue
    }
    if action == "remove" {
      (io.remove)(dir)
      return
    }
    if action == "list" {
      let remote = (io.git)(["-C", dir, "remote", "get-url", "origin"]) catch {
        _ => ""
      }
      let repo = @github.Repository::parse(
        remote,
        default_host=self.client.host,
      ).slug() catch {
        _ => ""
      }
      let version = if kind is Link {
        "local"
      } else {
        (io.git)(["-C", dir, "rev-parse", "--short", "HEAD"]) catch {
          _ => ""
        }
      }
      io.print(columns(["gh " + name[3:].to_owned(), repo, version]) + "\n")
    } else if kind is Folder {
      if args.flag("dry-run") {
        ignore((io.git)(["-C", dir, "fetch", "--dry-run"]))
      } else {
        if args.flag("force") &&
          (io.git)(["-C", dir, "branch", "--show-current"]).is_empty() {
          let default_branch = (io.git)([
            "-C", dir, "symbolic-ref", "--short", "refs/remotes/origin/HEAD",
          ])
          guard default_branch.strip_prefix("origin/") is Some(branch) &&
            !branch.has_prefix("-") else {
            raise Failure("cannot resolve the default branch")
          }
          ignore((io.git)(["-C", dir, "switch", branch.to_owned()]))
        }
        ignore((io.git)(["-C", dir, "pull", "--ff-only"]))
      }
    }
    if selected is Some(_) {
      return
    }
  }
  if selected is Some(_) {
    raise Failure("extension not installed")
  }
}
