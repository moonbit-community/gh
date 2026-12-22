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
    let expansion = if @cli.alias_name(argv) is Some(name) {
      self.config.aliases().get(name)
    } else {
      None
    }
    match @cli.parse(argv, expansion?) {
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
