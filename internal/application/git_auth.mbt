///|
async fn Application::setup_git(
  self : Application,
  host : String,
  args : @cli.Arguments,
) -> Unit {
  let hosts = if args.value("hostname") is Some(_) {
    [host]
  } else {
    let keys = self.config.accounts().keys().collect()
    if self.environment_token(host) is Some(_) && !keys.contains(host) {
      keys.push(host)
    }
    keys
  }
  guard !hosts.is_empty() else {
    raise Diagnostic(
      "You are not logged into any GitHub hosts. Run gh auth login to authenticate.",
    )
  }
  for name in hosts {
    let name = @github.hostname(name)
    guard args.flag("force") ||
      self.config.credential(name, None) is Some(_) ||
      (name == host && self.environment_token(name) is Some(_)) else {
      raise Failure("no credentials for " + name)
    }
    self.configure_helper(name)
  }
}

///|
fn git_helper(host : String) -> (String, String) {
  (
    "credential.https://\{host}.helper",
    "!moonx cli/gh auth git-credential --hostname \{host}",
  )
}

///|
async fn Application::uses_helper(self : Application, host : String) -> Bool {
  let (key, helper) = git_helper(host)
  let old = (self.io.git)(["config", "--global", "--get-all", key]) catch {
    _ => ""
  }
  old.trim_end().split("\n").last() == Some(helper[:])
}

///|
async fn Application::configure_helper(
  self : Application,
  host : String,
) -> Unit {
  if self.uses_helper(host) {
    return
  }
  let (key, helper) = git_helper(host)
  // An empty helper resets the previous chain without deleting user settings.
  ignore((self.io.git)(["config", "--global", "--add", key, ""]))
  ignore((self.io.git)(["config", "--global", "--add", key, helper]))
}

///|
async fn Application::git_credential(
  self : Application,
  host : String,
  args : @cli.Arguments,
) -> Unit {
  let action = args.required("operation")
  if action is ("store" | "erase") {
    return
  }
  guard action == "get" else { raise Failure("unknown credential operation") }
  let fields = Map([])
  for line in @utf8.decode((self.io.read)("-")).split("\n") {
    let line = line.trim_end(chars="\r")
    if line.is_empty() {
      break
    }
    guard line.split_once("=") is Some((k, v)) else { return }
    if k is ("host" | "protocol") && fields.contains(k.to_owned()) {
      return
    }
    fields[k.to_owned()] = v.to_owned()
  }
  guard fields.get("protocol") == Some("https") &&
    fields.get("host") == Some(host) else {
    return
  }
  let account = self.config.accounts().get(host).bind(names => names.get(0))
  let user = account.unwrap_or("x-access-token")
  if fields.get("username") is Some(name) && name != user {
    return
  }
  guard self.token(host) is Some((token, _)) &&
    token.iter().all(c => c.is_ascii_graphic()) &&
    user =~ re"^[a-zA-Z0-9_.\-]+$" else {
    return
  }
  self.io.print("username=\{user}\npassword=\{token}\n\n")
}
