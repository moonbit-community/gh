///|
fn ticket_url(
  args : @arg.Matches,
  command : Command,
) -> (String, String)? raise {
  guard args.values.get("number").bind(ns => ns.last()) is Some(text) &&
    text.strip_prefix("https://") is Some(path) else {
    return None
  }
  let path = path.before("#").unwrap_or(path)
  guard path.trim_end(chars="/").split("/").collect()
    is [host, owner, repo, kind, n] &&
    (
      (command is Pull && kind == "pull") ||
      (command is Issue && kind == "issues") ||
      (command is Discussion && kind == "discussions")
    ) else {
    raise Failure("invalid GitHub issue, discussion or PR URL")
  }
  ignore(positive(n.to_owned(), "number"))
  Some(("\{host}/\{owner}/\{repo}", n.to_owned()))
}

///|
pub struct Arguments {
  command : Command
  action : String
  nested : String
  repository : String?
  priv matches : @arg.Matches
  priv full_help : Bool
  priv path : String
}

///|
pub fn Arguments::validate_fields(self : Arguments) -> Unit raise {
  guard json_fields(self.path) is Some(allowed) else { return }
  guard self.value("json") is Some(_) else {
    for name in ["jq", "template"] {
      if self.value(name) is Some(_) {
        raise UsageError(
          "cannot use `--" + name + "` without specifying `--json`\n",
        )
      }
    }
    return
  }
  if self.flag("web") {
    raise UsageError("cannot use `--web` with `--json`\n")
  }
  for field in self.csv("json") {
    if !allowed.contains(field) {
      let name = Json::string(field).stringify()
      raise UsageError(
        "Unknown JSON field: \{name}\nAvailable fields:\n  " +
        allowed.join("\n  ") +
        "\n",
      )
    }
  }
}

///|
pub fn Arguments::value(self : Arguments, name : String) -> String? {
  self.matches.values.get(name).bind(values => values.last())
}

///|
pub fn Arguments::values(self : Arguments, name : String) -> Array[String] {
  self.matches.values.get(name).unwrap_or([])
}

///|
pub fn Arguments::flag_value(self : Arguments, name : String) -> Bool? {
  self.matches.flags.get(name)
}

///|
pub fn Arguments::flag(self : Arguments, name : String) -> Bool {
  self.flag_value(name) == Some(true)
}

///|
pub fn Arguments::required(self : Arguments, name : String) -> String raise {
  self.value(name).unwrap_or_error(Failure("missing " + name))
}

///|
pub fn positive(input : String, name : String) -> Int32 raise {
  let n = @string.parse_int(input) catch { _ => 0 }
  guard n > 0 else { raise Failure(name + " must be a positive integer") }
  n
}

///|
pub suberror UsageError {
  UsageError(String)
}

///|
pub fn Arguments::limit(self : Arguments) -> Int32 raise {
  let value = self.value("limit").unwrap_or("30")
  positive(value, "limit") catch {
    _ => {
      let (prefix, path) = match self.command {
        Pull => ("invalid value for --limit: ", "pr list")
        Issue => ("invalid limit: ", "issue list")
        _ => ("invalid limit: ", "")
      }
      raise UsageError(flag_error(prefix + value, path, self.full_help))
    }
  }
}

///|
pub fn Arguments::csv(self : Arguments, name : String) -> Array[String] {
  self
  .values(name)
  .iter()
  .flat_map(s => s.split(","))
  .map(s => s.trim().to_owned())
  .collect()
}

///|
/// Validate combinations that affect the command's usage text before
/// resolving a checkout, looking up credentials or opening files.
fn Arguments::outcome(self : Arguments) -> Outcome {
  match (self.command, self.action) {
    (Codespace, "ports") if self.nested == "forward" &&
      self.values("ports").is_empty() =>
      return Invalid("requires at least 1 arg(s), only received 0\n")
    (Codespace, "ssh") if self.value("server-port") is Some(port) =>
      if (Some(@string.parse_int(port)) catch { _ => None }) is None {
        let quoted = Json::string(port).stringify()
        return Invalid(
          usage_text(
            "invalid argument \{quoted} for \"--server-port\" flag: strconv.ParseInt: parsing \{quoted}: invalid syntax",
            "codespace ssh [<flags>...] [-- <ssh-flags>...] [<command>]",
            remote_options(copy=false),
            flags=false,
          ),
        )
      }
    (Auth, "login") if self.flag("with-token") =>
      for key in ["web", "scopes"] {
        if self.flag(key) || self.value(key) is Some(_) {
          return usage_error(
            "specify only one of `--\{key}` or `--with-token`",
            "auth login",
            login_options,
          )
        }
      }
    (Release, "download") => {
      let error = if self.value("tag") is None &&
        self.value("pattern") is None &&
        self.value("archive") is None {
        Some(
          "`--pattern` or `--archive` is required when downloading the latest release",
        )
      } else if self.flag("clobber") && self.flag("skip-existing") {
        Some("specify only one of `--clobber` or `--skip-existing`")
      } else if self.value("dir") is Some(_) && self.value("output") is Some(_) {
        Some("specify only one of `--dir` or `--output`")
      } else if self.value("archive") is Some(_) &&
        self.value("pattern") is Some(_) {
        Some("specify only one of '--pattern' or '--archive'")
      } else {
        None
      }
      if error is Some(msg) {
        return usage_error(msg, "release download [<tag>]", download_options)
      }
    }
    (Attestation, "trusted-root") => {
      let url = self.value("tuf-url")
      let root = self.value("tuf-root")
      if (url is None) != (root is None) {
        let key = if url is None { "tuf-url" } else { "tuf-root" }
        return Invalid(
          "if any flags in the group [tuf-url tuf-root] are set they must all be set; missing [\{key}]\n",
        )
      }
    }
    (Skill, "search") if self.values("args").is_empty() =>
      return usage_error(
        "cannot search: query argument required", "skill search <query>", skill_search_options,
      )
    (Skill, "publish") if self.flag("fix") && self.flag("dry-run") =>
      return usage_error(
        "specify only one of `--fix` or `--dry-run`", "skill publish [<directory>]",
        publish_options,
      )
    _ => ()
  }
  Execute(self)
}

///|
pub fn Arguments::validate_auth(
  self : Arguments,
  interactive~ : Bool,
) -> Unit raise {
  if interactive ||
    self.action != "refresh" ||
    self.value("hostname") is Some(_) {
    return
  }
  raise UsageError(
    usage_text(
      "--hostname required when not running interactively", "auth refresh", refresh_options,
    ),
  )
}
