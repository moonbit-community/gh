///|
priv struct OptionSpec {
  name : String
  short : Char?
  value : String?
  about : String
  choices : String
}

///|
fn option(
  name : String,
  about : String,
  short? : Char,
  value? : String,
  choices~ : String = "",
) -> OptionSpec {
  { name, about, short, value, choices, }
}

///|
/// Cobra may show another flag as a boolean flag's usage annotation.
fn OptionSpec::switch(self : OptionSpec) -> Bool {
  self.value is None || self.value is Some("--hostname" | "--all")
}

///|
priv struct Manual {
  usage : String
  summary : String
  intro : String
  aliases : String
  groups : String
  flags : Array[OptionSpec]
  inherited : Array[OptionSpec]
  details : String
}

///|
fn Manual::new(
  usage : String,
  summary : String,
  intro : String,
  aliases~ : String = "",
  groups~ : String = "",
  flags~ : Array[OptionSpec] = [],
  inherited~ : Array[OptionSpec] = [],
  details~ : String = "",
) -> Manual {
  { usage, summary, intro, aliases, groups, flags, inherited, details, }
}

///|
fn Manual::render(self : Manual) -> String {
  let parts = []
  if self.intro != "" {
    parts.push(self.intro)
  }
  parts.push("USAGE\n  gh " + self.usage)
  if self.aliases != "" {
    parts.push("ALIASES\n  " + self.aliases)
  }
  if self.groups != "" {
    parts.push(self.groups)
  }
  if !self.flags.is_empty() {
    parts.push("FLAGS\n" + option_help(self.flags))
  }
  parts.push("INHERITED FLAGS\n" + option_help(self.inherited))
  parts.join("\n\n") + "\n\n" + self.details + "LEARN MORE\n" + MORE + "\n\n"
}

///|
fn Manual::fields(self : Manual) -> Array[String]? {
  guard self.details.strip_prefix("JSON FIELDS\n") is Some(rest) else {
    return None
  }
  let fields = rest
    .before("\n\n")
    .unwrap_or(rest)
    .split(",")
    .map(f => f.trim().to_owned())
    .collect()
  fields.sort_by(String::lexical_compare)
  Some(fields)
}

///|
fn reference_help() -> String {
  let sections = ["\n# gh reference"]
  for path in paths {
    if path == "codespace" {
      sections.push("## gh co\n\nAlias for \"pr checkout\"")
    }
    let page = manual(path).unwrap()
    // Resolving the built-in co alias initializes pr’s persistent flags in Cobra.
    let flags = if path == "pr" {
      [help_option, repo_option]
    } else {
      page.flags.filter(f => f.value != Some("[HOST/]OWNER/REPO"))
    }
    let usage = if flags.is_empty() {
      page.usage
      .trim_end()
      .strip_suffix(" [flags]")
      .unwrap_or(page.usage[:])
      .to_owned()
    } else {
      page.usage
    }
    let prefix = match path.split(" ").count() {
      1 => "## "
      2 => "### "
      _ => "#### "
    }
    sections.push(prefix + "gh " + usage + "\n\n" + page.summary)
    if !flags.is_empty() {
      sections.push(option_help(flags))
    }
    if page.aliases != "" {
      sections.push("Aliases\n\n" + page.aliases)
    }
  }
  sections.join("\n\n") + "\n\n"
}

///|
fn option_help(spec : Array[OptionSpec]) -> String {
  let prefixed = spec.any(o => o.short is Some(_))
  let names = [
    for opt in spec => {
      let prefix = if opt.short is Some(c) {
        "-\{c}, "
      } else if prefixed {
        "    "
      } else {
        ""
      }
      let value = if opt.value is Some(t) { " " + t } else { "" }
      prefix + "--" + opt.name + value
    }
  ]
  let width = names.fold(init=0, (w, s) => w.max(s.length())) + 3
  [
    for i, name in names => "  " + name.pad_end(width, ' ') + spec[i].about
  ].join("\n")
}

///|
fn learn_more() -> String {
  "\n\nLEARN MORE\n" + MORE + "\n\n"
}

///|
fn section(name : String, text : String) -> String {
  "\n\n" + name + "\n  " + text.replace_all(old="\n", new="\n  ")
}
