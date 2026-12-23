///|
/// Consume tokens in order. A value can start with '-' and '--' only ends
/// parsing when it is not itself the value of a preceding option.
fn Manual::parse_tokens(
  self : Manual,
  path : String,
  tokens : Array[String],
  matches : Matches,
  full_help : Bool,
) -> Array[String] raise {
  let argv = []
  if path == "copilot" && tokens is ["--remove", _, ..] {
    raise UsageError(
      flag_error("cannot use --remove with args", path, full_help),
    )
  }
  if path == "extension exec" ||
    (
      path == "copilot" &&
      tokens is [first, ..] &&
      !(first is ("--help" | "-h" | "--remove"))
    ) {
    return if tokens is ["--", .. tail] { tail.to_owned() } else { tokens }
  }
  let long = Map([])
  let short = Map([])
  for opt in self.flags + self.inherited {
    long[opt.name] = opt
    if opt.short is Some(c) {
      short[c] = opt
    }
  }
  if path == "codespace ssh" {
    long["stdio"] = option("stdio", "")
  }
  if !short.contains('h') {
    short['h'] = help_option
  }
  let mut i = 0
  fn invalid(message : String) -> Unit raise {
    raise UsageError(flag_error(message, path, full_help, parsing=true))
  }
  fn apply(
    opt : OptionSpec,
    assigned : String?,
    spelling : String,
  ) -> Unit raise {
    let name = opt.name
    let label = if opt.short is Some(c) {
      "-\{c}, --\{name}"
    } else {
      "--" + name
    }
    let value = if assigned is Some(value) {
      value
    } else if opt.switch() {
      "true"
    } else if opt.value is Some("string[=\"last\"]") {
      "last"
    } else if i < tokens.length() {
      let value = tokens[i]
      i += 1
      value
    } else {
      if name == "json" && self.fields() is Some(fields) {
        raise UsageError(
          "Specify one or more comma-separated fields for `--json`:\n  " +
          fields.join("\n  ") +
          "\n",
        )
      }
      return invalid("flag needs an argument: " + spelling)
    }
    fn bad(reason : String) -> Unit raise {
      invalid(
        "invalid argument " +
        Json::string(value).stringify() +
        " for \"" +
        label +
        "\" flag: " +
        reason,
      )
    }
    if opt.switch() {
      match value {
        "1" | "t" | "T" | "true" | "TRUE" | "True" => matches.flags[name] = true
        "0" | "f" | "F" | "false" | "FALSE" | "False" =>
          matches.flags[name] = false
        _ =>
          bad(
            "strconv.ParseBool: parsing " +
            Json::string(value).stringify() +
            ": invalid syntax",
          )
      }
      return
    }
    if opt.choices != "" && !opt.choices.split("|").any(v => v == value[:]) {
      return bad("valid values are {" + opt.choices + "}")
    }
    if opt.value is Some("int" | "uint" | "float") {
      let kind = match opt.value {
        Some("uint") => "Uint"
        Some("float") => "Float"
        _ => "Int"
      }
      let ok = try {
        match kind {
          "Float" => ignore(@string.parse_double(value))
          "Uint" => ignore(@string.parse_uint64(value))
          _ => ignore(@string.parse_int64(value))
        }
        true
      } catch {
        _ => false
      }
      if !ok {
        return bad(
          "strconv.Parse" +
          kind +
          ": parsing " +
          Json::string(value).stringify() +
          ": invalid syntax",
        )
      }
    }
    let previous = matches.values.get(name).unwrap_or([])
    previous.push(value)
    matches.values[name] = previous
  }
  while i < tokens.length() {
    let token = tokens[i]
    i += 1
    if token == "--" {
      argv.append(tokens[i:].to_owned())
      break
    }
    if token.strip_prefix("--") is Some(s) {
      let (key, assigned) = match s.split_once("=") {
        Some((k, v)) => (k.to_owned(), Some(v.to_owned()))
        None => (s.to_owned(), None)
      }
      guard long.get(key) is Some(opt) else {
        invalid("unknown flag: --" + key)
        continue
      }
      apply(opt, assigned, "--" + key)
    } else if token.length() > 1 && token.has_prefix("-") {
      for j = 1; j < token.length(); j = j + 1 {
        let c = token[j].to_int().unsafe_to_char()
        let rest = token[j + 1:]
        let spelling = "'\{c}' in " + token
        guard short.get(c) is Some(opt) else {
          invalid("unknown shorthand flag: " + spelling)
          break
        }
        if rest.strip_prefix("=") is Some(value) {
          apply(opt, Some(value.to_owned()), spelling)
          break
        }
        if opt.switch() {
          apply(opt, None, spelling)
        } else {
          apply(
            opt,
            if rest.is_empty() {
              None
            } else {
              Some(rest.to_owned())
            },
            spelling,
          )
          break
        }
      }
    } else {
      argv.push(token)
    }
  }
  argv
}
