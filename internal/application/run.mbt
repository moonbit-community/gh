///|
pub(all) struct Application {
  io : @host.Host
  backend : &@http.Backend
  config : @config.Store
  cache : @github.Cache
}

///|
pub async fn Application::run(
  self : Application,
  argv : ArrayView[String],
) -> Int32 {
  try {
    let name = @cli.alias_name(argv)
    let aliases = if name is Some(_) ||
      argv is ([] | ["-h"] | ["--help"] | ["help", ..]) {
      self.config.aliases()
    } else {
      Map([])
    }
    if name is Some(name) &&
      aliases.get(name) is Some(command) &&
      command.strip_prefix("!") is Some(script) {
      return (self.io.shell)(script.to_owned(), argv[1:].to_owned())
    }
    match @cli.parse(argv, aliases~) {
      Display(text) => {
        self.io.print(text)
        0
      }
      Invalid(text) => {
        (self.io.stderr)(text)
        1
      }
      Execute(args) => self.dispatch(args)
    }
  } catch {
    Exit(code) => code
    Failure(msg) => {
      (self.io.stderr)("gh: " + msg.replace_all(old="\u001b", new="") + "\n")
      1
    }
    _ => {
      (self.io.stderr)("gh: could not complete command\n")
      1
    }
  }
}
