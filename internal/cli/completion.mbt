///|
/// Cobra's shell functions ask the executable for one completion per line
/// followed by a numeric directive. This path never dispatches a command.
pub fn complete(
  words : ArrayView[String],
  aliases : Map[String, String],
  descriptions~ : Bool,
) -> (String, String) {
  let partial = words.last().unwrap_or("")
  let prior = if words.is_empty() { words } else { words[:words.length() - 1] }
  let (path, rest) = parse_path(prior)
  let page = manual(path)
  let options = match page {
    Some(page) => page.inherited + page.flags
    None => root_flags
  }
  let output = StringBuilder()
  fn add(name : String, description : String) {
    if !name.has_prefix(partial) {
      return
    }
    output.write_string(name)
    if descriptions && description != "" {
      output.write_string("\t" + description)
    }
    output.write_string("\n")
  }
  let mut directive = 4
  let value_option = rest
    .last()
    .bind(prev => {
      options
      .iter()
      .find_first(o => {
        !o.switch() &&
        (prev == "--" + o.name || (o.short is Some(c) && prev == "-\{c}"))
      })
    })
  if value_option is Some(opt) {
    if opt.name == "json" && page.bind(p => p.fields()) is Some(fields) {
      let prefix = partial
        .rev_split_once(",")
        .map(pair => pair.0.to_owned() + ",")
        .unwrap_or("")
      for field in fields {
        if !prefix.split(",").contains(field[:]) {
          add(prefix + field, "")
        }
      }
      directive = 2
    } else if opt.choices != "" {
      for choice in opt.choices.split("|") {
        add(choice.to_owned(), "")
      }
    } else {
      directive = 0
    }
  } else if partial.has_prefix("-") {
    for opt in options {
      let desc = if opt.value is Some(value) && opt.about.contains(value) {
        opt.about.replace(old=value, new="`" + value + "`")
      } else {
        opt.about
      }
      add("--" + opt.name, desc)
      if opt.short is Some(c) {
        add("-\{c}", desc)
      }
    }
  } else {
    let children = children_of(path)
    if path == "" {
      children.append(aliases.keys().collect())
      children.sort_by(String::lexical_compare)
    }
    if children.is_empty() {
      directive = 0
    }
    for name in children {
      let key = if path == "" { name } else { path + " " + name }
      if manual(key) is Some(child) {
        add(name, child.summary)
      } else if aliases.get(key) is Some(expansion) {
        add(key, "Alias for \"" + expansion + "\"")
      }
    }
  }
  let label = match directive {
    4 => "NoFileComp"
    2 => "NoSpace"
    _ => "Default"
  }
  (
    output.to_string() + ":\{directive}\n",
    "Completion ended with directive: ShellCompDirective" + label + "\n",
  )
}
