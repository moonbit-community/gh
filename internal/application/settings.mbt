///|
async fn Application::settings(
  self : Application,
  args : @cli.Arguments,
) -> Unit {
  let action = args.action
  if args.command is Config {
    if action == "clear-cache" {
      return (self.cache.clear)()
    }
    let host = args.value("host").map(@github.hostname)
    if args.value("key") is Some(key) && key != "git_protocol" {
      raise Failure("unknown configuration key: " + key)
    }
    if action == "set" {
      return self.config.set_git_protocol(host, args.required("value"))
    }
    let protocol = self.config.git_protocol(host)
    let prefix = if action == "list" { "git_protocol=" } else { "" }
    return self.io.print(prefix + protocol + "\n")
  }
  if action == "list" {
    for name, command in self.config.aliases() {
      self.io.print("\{name}: \{command}\n")
    }
    return
  }
  if action == "import" {
    return self.config.import_aliases(
      @utf8.decode((self.io.read)(args.required("file"))),
      clobber=args.flag("clobber"),
    )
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
  self.config.change_alias(name, Some(command), clobber=args.flag("clobber"))
}
