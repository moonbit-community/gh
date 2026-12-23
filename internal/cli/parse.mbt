///|
pub(all) enum Outcome {
  Display(String)
  Invalid(String)
  Execute(Arguments)
}

///|
pub fn alias_name(argv : ArrayView[String]) -> String? {
  guard argv is [first, ..] &&
    !first.has_prefix("-") &&
    !commands.contains(command_names(argv)[0]) &&
    first != "help" else {
    return None
  }
  Some(first)
}

///|
fn expand_alias(
  expansion : String,
  rest : ArrayView[String],
) -> Array[String] raise {
  guard !expansion.has_prefix("!") &&
    @shellwords.split(expansion) is Ok([_, ..] as parts) else {
    raise Failure("unsupported alias expansion")
  }
  let mut substituted = false
  for i, part in parts {
    if part =~ (re"^\$" + (re"[0-9]+" as index) + re"$") {
      let n = positive(index.to_owned(), "alias argument")
      parts[i] = rest
        .get(n - 1)
        .unwrap_or_error(Failure("missing alias argument \{n}"))
      substituted = true
    }
  }
  if !substituted {
    parts.append(rest.to_owned())
  }
  parts
}

///|
pub fn parse(
  argv : ArrayView[String],
  aliases~ : Map[String, String],
  full_help~ : Bool = false,
) -> Outcome raise {
  if argv is (["help", name] | [name, "--help"]) && topic(name) is Some(text) {
    return Display(text)
  }
  let expanded = if alias_name(argv) is Some(name) &&
    aliases.get(name) is Some(expansion) {
    expand_alias(expansion, argv[1:])[:]
  } else {
    argv
  }
  let args = command_names(expanded)
  if args is ([] | ["help"] | ["-h"] | ["--help"]) {
    return Display(root_help(aliases))
  }
  let group = match args {
    ["help", name, ..] => name
    [name, ..] => name
    _ => ""
  }
  let path = if args is ["help", .. rest] { rest } else { args }
  let repository = match path {
    [
      "repo",
      "rename"
      | "autolink"
      | "deploy-key"
      | "read-file"
      | "read-dir",
      ..,
    ]
    | ["codespace", _, ..]
    | ["attestation", "download" | "verify", ..]
    | ["agent-task", "create" | "view", ..]
    | ["project", "link" | "unlink", ..]
    | ["search", "prs" | "issues" | "code" | "commits", ..] => true
    _ =>
      group.has_prefix("-") ||
      group
      is ("browse"
      | "issue"
      | "pr"
      | "cache"
      | "discussion"
      | "label"
      | "ruleset"
      | "rs"
      | "release"
      | "run"
      | "workflow"
      | "secret"
      | "variable")
  }
  let parser = root(repository~)
  if !group.is_empty() &&
    !group.has_prefix("-") &&
    group != "help" &&
    !commands.contains(group) {
    let available = [
      for key, entry in commands if !(entry.2 is Hidden) => key
    ]
    available.append(aliases.keys().collect())
    available.sort_by(String::lexical_compare)
    return Invalid(
      "unknown command \"\{group}\" for \"gh\"\n\nUsage:  gh <command> <subcommand> [flags]\n\nAvailable commands:\n  " +
      available.join("\n  ") +
      "\n\n",
    )
  }
  let command_path = path
    .iter()
    .take_while(s => !s.has_prefix("-"))
    .collect()
    .join(" ")
  let (tokens, switches) = boolean_assignments(args)
  match parser.parse_outcome(argv=tokens) {
    Help(text) => Display(command_manual(command_path).unwrap_or(text + "\n"))
    Version(text) => Display(text + "\n")
    Failed(err) => {
      if args is ["api"] {
        return Invalid("accepts 1 arg(s), received 0\n")
      }
      let reason = err.to_string()
      if reason =~ (
          re"^error: unexpected argument '" +
          (re"-[^']+" as flag) +
          re"'"
        ) {
        let message = if flag.has_prefix("--") {
          "unknown flag: \{flag}"
        } else {
          "unknown shorthand flag: '\{flag[1:2]}' in \{flag}"
        }
        let usage = reason.after("\n\nUsage: ").unwrap_or("")
        return Invalid(
          flag_error(
            message,
            command_path,
            full_help,
            fallback="Usage: " + usage.to_owned() + "\n",
          ),
        )
      }
      Invalid(reason + "\n")
    }
    Parsed(matches) => {
      guard matches.subcommand is Some((group, sub)) else {
        return Display(root_help(aliases))
      }
      let (verb, child) = sub.subcommand.unwrap_or(("", sub))
      let action = if verb == "ls" { "list" } else { verb }
      let (resource, matches) = child.subcommand.unwrap_or(("", child))
      for key, value in switches {
        matches.flags[key] = value
      }
      let nested = if resource == "ls" { "list" } else { resource }
      if matches.values.get("limit") is Some([value]) &&
        group is ("pr" | "issue") &&
        action == "list" &&
        (Some(@string.parse_int(value)) catch { _ => None }) is None {
        let quoted = Json::string(value).stringify()
        return Invalid(
          flag_error(
            "invalid argument " +
            quoted +
            " for \"-L, --limit\" flag: strconv.ParseInt: parsing " +
            quoted +
            ": invalid syntax",
            group + " list",
            full_help,
          ),
        )
      }
      let command = match commands[group].0 {
        Version => return Display(VERSION + "\n")
        Licenses => return Display(LICENSES + "\n")
        Completion => return Display(completion(matches.values["shell"][0]))
        Execute(command) => command
      }
      let repository = if command is (Codespace | Attestation) {
        None
      } else if ticket_url(matches, command) is Some((slug, number)) {
        matches.values["number"] = [number]
        Some(slug)
      } else if matches.values.get("repository") is Some(names) {
        names.last()
      } else {
        matches.values.get("repo").bind(v => v.last())
      }
      Arguments::{ command, action, nested, matches, repository, full_help, }.outcome()
    }
  }
}

///|
/// Only editable settings take explicit boolean values. Confirmation flags
/// such as --yes must never be satisfied by a false value.
fn boolean_assignments(
  args : ArrayView[String],
) -> (Array[String], Map[String, Bool]) {
  let tokens = args.to_owned()
  let values = Map([])
  for i, arg in args {
    if arg == "--" {
      break
    }
    guard arg =~ (
      re"^--" +
      (re"[a-z][a-z\-]*" as key) +
      re"=" +
      (re"true|false" as value) +
      re"$"
    ) else {
      continue
    }
    let name = key.to_owned()
    let setting = match args {
      ["repo", "edit", ..] =>
        name.has_prefix("enable-") ||
        name
        is ("template"
        | "allow-forking"
        | "allow-update-branch"
        | "delete-branch-on-merge")
      ["repo", "fork", ..] => name is ("remote" | "clone")
      ["release", "create" | "edit", ..] =>
        name is ("draft" | "prerelease" | "latest")
      ["ruleset" | "rs", ..] => name == "parents"
      ["search", ..] =>
        name is ("draft" | "locked" | "archived" | "merged" | "merge" | "fork")
      _ => false
    }
    if setting {
      tokens[i] = "--" + name
      values[name] = value == "true"
    }
  }
  (tokens, values)
}

///|
fn flag_error(
  message : String,
  path : String,
  full_help : Bool,
  fallback~ : String = "",
) -> String {
  if full_help && command_manual(path) is Some(manual) {
    return message + "\n\n" + manual
  }
  match path {
    "api" => usage_text(message, "api <endpoint>", api_options)
    "pr list" | "pr ls" => usage_text(message, "pr list", ticket_options(true))
    "issue list" | "issue ls" =>
      usage_text(message, "issue list", ticket_options(false))
    _ => message + "\n\n" + fallback
  }
}

///|
fn usage_error(
  message : String,
  path : String,
  spec : Array[OptionSpec],
) -> Outcome {
  Invalid(usage_text(message, path, spec))
}

///|
fn usage_text(
  message : String,
  path : String,
  spec : Array[OptionSpec],
  flags~ : Bool = true,
) -> String {
  message +
  "\n\nUsage:  gh " +
  path +
  (if flags { " [flags]" } else { "" }) +
  "\n\nFlags:\n" +
  option_help(spec) +
  "\n  \n"
}

///|
fn command_names(argv : ArrayView[String]) -> ArrayView[String] {
  let start = if argv is ["help", ..] { 1 } else { 0 }
  guard argv.get(start) is Some(name) else { return argv }
  let canonical = match name {
    "cs" => "codespace"
    "agent-tasks" | "agent" | "agents" => "agent-task"
    "skills" => "skill"
    "at" => "attestation"
    "ext" | "extensions" => "extension"
    _ => name
  }
  let sub = argv.get(start + 1)
  let verb = match (canonical, sub) {
    ("extension", Some("uninstall")) => Some("remove")
    ("skill", Some("show")) => Some("preview")
    ("skill", Some("add")) => Some("install")
    _ => sub
  }
  if canonical == name &&
    verb == sub &&
    !(canonical == "extension" && verb == Some("exec")) {
    return argv
  }
  let args = argv.to_owned()
  args[start] = canonical
  if verb is Some(value) {
    args[start + 1] = value
  }
  if canonical == "extension" &&
    verb == Some("exec") &&
    start == 0 &&
    args.length() > 2 &&
    args[2] != "--" {
    args.insert(2, "--")
  }
  args[:]
}
