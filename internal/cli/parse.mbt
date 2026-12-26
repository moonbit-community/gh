///|
pub(all) enum Outcome {
  Display(String)
  Invalid(String)
  Notice(String)
  Execute(Arguments)
}

///|
pub fn alias_name(argv : ArrayView[String]) -> String? {
  guard argv is [first, ..] &&
    !first.has_prefix("-") &&
    !commands.contains(first) &&
    !shortcuts.contains(first) &&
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
priv struct Matches {
  values : Map[String, Array[String]]
  flags : Map[String, Bool]
}

///|
fn parse_path(args : ArrayView[String]) -> (String, Array[String]) {
  let rest = []
  let mut path = ""
  let mut i = 0
  while i < args.length() {
    let word = args[i]
    if word == "-R" || word == "--repo" {
      rest.push(word)
      i += 1
      if i < args.length() {
        rest.push(args[i])
        i += 1
      }
      continue
    }
    if word.has_prefix("-R") || word.has_prefix("--repo=") {
      rest.push(word)
      i += 1
      continue
    }
    let key = if path == "" { word } else { path + " " + word }
    let next = shortcuts.get(key).unwrap_or(key)
    if !paths.contains(next) &&
      next != "auth git-credential" &&
      next != "version" {
      break
    }
    path = next
    i += 1
  }
  rest.append(args[i:].to_owned())
  (path, rest)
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
  if argv is ([] | ["help"] | ["-h"] | ["--help"]) {
    return Display(root_help(aliases))
  }
  if argv is (["--version"] | ["version"]) {
    return Display(VERSION + "\n")
  }
  let help = argv[0] == "help"
  let input = if help { argv[1:] } else { argv }
  let expanded = if alias_name(input) is Some(name) &&
    aliases.get(name) is Some(expansion) {
    expand_alias(expansion, input[1:])[:]
  } else {
    input
  }
  let (path, rest) = parse_path(expanded)
  let matches : Matches = { values: Map([]), flags: Map([]), }
  if path == "" {
    let available = children_of("")
    available.append(aliases.keys().collect())
    available.sort_by(String::lexical_compare)
    let usage = "Usage:  gh <command> <subcommand> [flags]\n\nAvailable commands:\n  " +
      available.join("\n  ") +
      "\n"
    if help {
      return Notice(
        "Unknown help topic [`" + expanded.join("` `") + "`]\n" + usage,
      )
    }
    let root = Manual::new(
      "<command> <subcommand> [flags]",
      "",
      "",
      flags=root_flags,
    )
    let args = root.parse_tokens("", rest, matches, full_help) catch {
      UsageError(msg) => return Invalid(msg + "\n" + usage + "\n")
      err => raise err
    }
    if matches.flags.get("version") == Some(true) {
      return Display(VERSION + "\n")
    }
    if args is [name, ..] {
      return Invalid(
        "unknown command " +
        Json::string(name).stringify() +
        " for \"gh\"\n\n" +
        usage +
        "\n",
      )
    }
    return Display(root_help(aliases))
  }
  let page = if path == "version" {
    Manual::new("version [flags]", "", "", inherited=[help_option])
  } else if path == "auth git-credential" {
    Manual::new(path, "", "", flags=[option("hostname", "", value="string")])
  } else {
    manual(path).unwrap()
  }
  if help {
    return Display(page.render())
  }
  let positional = page.parse_tokens(path, rest, matches, full_help)
  if matches.flags.get("help") == Some(true) {
    return Display(page.render())
  }
  if page.groups != "" && path != "codespace ports" {
    if positional is [name, ..] {
      let error = flag_error(
        "unknown command " +
        Json::string(name).stringify() +
        " for \"gh \{path}\"",
        path,
        full_help,
      )
      return Invalid(error.strip_suffix("\n").unwrap_or(error[:]).to_owned())
    }
    if path != "agent-task" {
      return Display(page.render())
    }
  }
  if path != "version" {
    bind(path, positional, matches, full_help)
  }
  let parts = path.split(" ").map(s => s.to_owned()).collect()
  let group = parts[0]
  let action = parts.get(1).unwrap_or("")
  let nested = parts.get(2).unwrap_or("")
  let command = match commands[group].0 {
    Version => return Display(VERSION + "\n")
    Licenses => return Display(LICENSES + "\n")
    Completion =>
      return Display(
        completion(
          matches.values.get("shell").bind(v => v.last()).unwrap_or("bash"),
        ),
      )
    Execute(command) => command
  }
  let mut url_repo = None
  if matches.values.get("number") is Some(numbers) {
    for i, value in numbers {
      if ticket_url(value, command) is Some((slug, number)) {
        if path == "issue edit" &&
          matches.values.get("repo").bind(v => v.last()) is Some(explicit) &&
          !slug.equal_ignore_ascii_case(explicit) &&
          !slug.equal_ignore_ascii_case("github.com/" + explicit) {
          raise Failure("issue URL does not match --repo")
        }
        if url_repo is Some(prior) && !slug.equal_ignore_ascii_case(prior) {
          raise Failure("multiple issues must be in the same repository")
        }
        url_repo = Some(slug)
        numbers[i] = number
      }
    }
  }
  let repository = if command is (Codespace | Attestation) {
    None
  } else if url_repo is Some(_) {
    url_repo
  } else if matches.values.get("repository") is Some(names) {
    names.last()
  } else {
    matches.values.get("repo").bind(v => v.last())
  }
  Arguments::{ command, action, nested, matches, repository, full_help, path, }.outcome()
}

///|
fn flag_error(
  message : String,
  path : String,
  full_help : Bool,
  parsing~ : Bool = false,
) -> String {
  guard manual(path) is Some(page) else { return message + "\n" }
  if full_help {
    return message + "\n\n" + page.render()
  }
  let note = if !parsing {
    ""
  } else {
    match path {
      "repo clone" | "gist clone" => "\nSeparate git clone flags with '--'."
      "repo fork" => "\nSeparate git clone flags with `--`."
      _ => ""
    }
  }
  let usage = message + note + "\n\nUsage:  gh " + page.usage + "\n"
  let children = children_of(path)
  if !children.is_empty() {
    return usage + "\nAvailable commands:\n  " + children.join("\n  ") + "\n\n"
  }
  if page.flags.is_empty() {
    return usage
  }
  usage + "\nFlags:\n" + option_help(page.flags) + "\n  \n"
}

///|
fn children_of(path : String) -> Array[String] {
  let prefix = if path.is_empty() { "" } else { path + " " }
  [
    for name in paths if name.strip_prefix(prefix) is Some(child) &&
    !child.contains(" ") => child.to_owned()
  ]
}
