///|
async fn Application::settings(
  self : Application,
  args : @cli.Arguments,
) -> Unit {
  let action = args.action
  if args.command is Config {
    if action == "clear-cache" {
      (self.cache.clear)()
      return self.io.print("✓ Cleared the cache\n")
    }
    let host = args.value("host").map(@github.hostname)
    if action == "set" {
      return self.config.set(host, args.required("key"), args.required("value"))
    }
    let settings = self.config.settings(host)
    if action == "list" {
      for key, value in settings {
        self.io.print("\{key}=\{value}\n")
      }
      return
    }
    let key = args.required("key")
    self.io.print(
      settings
      .get(key)
      .unwrap_or_error(Failure("unknown configuration key: " + key)) +
      "\n",
    )
    return
  }
  if action == "list" {
    let aliases = self.config.aliases()
    let names = aliases.keys().collect()
    names.sort_by(String::lexical_compare)
    for name in names {
      let command = aliases[name]
      self.io.print("\{name}: \{command}\n")
    }
    return
  }
  if action == "import" {
    return self.config.import_aliases(
      @utf8.decode((self.io.read)(args.value("file").unwrap_or("-"))),
      clobber=args.flag("clobber"),
    )
  }
  if action == "delete" && args.flag("all") {
    return self.config.clear_aliases()
  }
  let name = args.required("name")
  if action == "delete" {
    return self.config.change_alias(name, None, clobber=false)
  }
  let raw = args.required("expansion")
  let command = if raw == "-" {
    @utf8.decode((self.io.read)("-")).trim().to_owned()
  } else {
    raw
  }
  self.config.change_alias(
    name,
    Some(
      if args.flag("shell") && !command.has_prefix("!") {
        "!" + command
      } else {
        command
      },
    ),
    clobber=args.flag("clobber"),
  )
}
