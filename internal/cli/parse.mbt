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
    !commands.contains(first) &&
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
pub fn parse(argv : ArrayView[String], expansion? : String) -> Outcome raise {
  if argv is (["help", name] | [name, "--help"]) && topic(name) is Some(text) {
    return Display(text + "\n")
  }
  let args = if expansion is Some(expansion) {
    expand_alias(expansion, argv[1:])[:]
  } else {
    argv
  }
  match root().parse_outcome(argv=args) {
    Help(text) | Version(text) => Display(text + "\n")
    Failed(err) => Invalid(err.to_string())
    Parsed(matches) => {
      guard matches.subcommand is Some((group, sub)) else {
        return Display(root().render_help() + "\n")
      }
      let (action, child) = sub.subcommand.unwrap_or(("", sub))
      let (nested, matches) = child.subcommand.unwrap_or(("", child))
      let command = match commands[group].0 {
        Version => return Display(VERSION + "\n")
        Licenses => return Display(LICENSES + "\n")
        Completion => return Display(completion(matches.values["shell"][0]))
        Execute(command) => command
      }
      let repository = if ticket_url(matches, command) is Some((slug, number)) {
        matches.values["number"] = [number]
        Some(slug)
      } else if matches.values.get("repository") is Some(names) {
        names.last()
      } else {
        matches.values.get("repo").bind(v => v.last())
      }
      Execute({ command, action, nested, matches, repository, })
    }
  }
}
