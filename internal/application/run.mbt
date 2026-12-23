///|
pub(all) struct Application {
  connect : async (@github.Endpoint, async (@relay.Tunnel) -> Unit) -> Unit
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
    if name is Some(key) &&
      !aliases.contains(key) &&
      self.run_extension(key, argv[1:].to_owned()) is Some(code) {
      return code
    }
    // GitHub CLI includes examples and JSON fields in errors for agent callers.
    let full_help = [
      "AI_AGENT", "CODEX_CI", "CODEX_THREAD_ID", "CODEX_SANDBOX", "CLAUDECODE", "CLAUDE_CODE",
      "CURSOR_AGENT", "GEMINI_CLI", "COPILOT_CLI", "OPENCODE",
    ].any(key => (self.io.env)(key).unwrap_or("") != "")
    match @cli.parse(argv, aliases~, full_help~) {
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
    @cli.UsageError(msg) => {
      (self.io.stderr)(msg.replace_all(old="\u001b", new=""))
      1
    }
    Diagnostic(msg) => {
      (self.io.stderr)(msg.replace_all(old="\u001b", new="") + "\n")
      1
    }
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

///|
priv suberror Diagnostic {
  Diagnostic(String)
}
