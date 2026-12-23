///|
fn missing_scopes(header : String) -> Array[String] {
  if header.is_empty() {
    return []
  }
  let scopes = header.split(",").map(s => s.trim().to_owned()).collect()
  let missing = []
  if !scopes.contains("repo") {
    missing.push("'repo'")
  }
  if !scopes.any(s => s is ("read:org" | "write:org" | "admin:org")) {
    missing.push("'read:org'")
  }
  missing
}

///|
fn check_token_scopes(header : String) -> Unit raise {
  let missing = missing_scopes(header)
  if !missing.is_empty() {
    let noun = if missing.length() == 1 { "scope" } else { "scopes" }
    raise Diagnostic(
      "error validating token: missing required " +
      noun +
      " " +
      missing.join(", "),
    )
  }
}

///|
fn Application::check_writable(
  self : Application,
  host : String,
  action : String,
) -> Unit raise {
  if self.environment_token(host) is Some((_, key)) {
    let purpose = match action {
      "refresh" => "To refresh credentials stored in GitHub CLI"
      "login" => "To have GitHub CLI store credentials instead"
      _ => "To have GitHub CLI manage credentials instead"
    }
    raise Diagnostic(
      "The value of the \{key} environment variable is being used for authentication.\n\{purpose}, first clear the value from the environment.",
    )
  }
}

///|
async fn Application::select_account(
  self : Application,
  action : String,
  host : String,
  args : @cli.Arguments,
) -> Unit {
  let accounts = self.config.accounts()
  if accounts.is_empty() && self.environment_token(host) is None {
    raise Diagnostic("not logged in to any hosts")
  }
  let switching = action == "switch"
  let user = args.value("user")
  let candidates = []
  for name, users in accounts {
    if args.value("hostname") is Some(_) && name != host {
      continue
    }
    for i, login in users {
      if user is None || user == Some(login) {
        candidates.push((name, login, i == 0))
      }
    }
  }
  let verb = if switching { "switch to" } else { "log out of" }
  let (host, login, active) = match candidates {
    [] => {
      if args.value("hostname") is Some(_) {
        if !accounts.contains(host) {
          raise Diagnostic("not logged in to " + host)
        }
        if user is Some(name) {
          raise Diagnostic("not logged in to \{host} account \{name}")
        }
      }
      raise Diagnostic("no accounts matched that criteria")
    }
    [only] => only
    [a, b] if switching && a.0 == b.0 => if a.2 { b } else { a }
    _ => {
      guard self.can_prompt() else {
        raise Diagnostic(
          "unable to determine which account to \{verb}, please specify `--hostname` and `--user`",
        )
      }
      let choices = [
        for (server, name, current) in candidates => {
          "\{name} (\{server})" +
          (if switching && current { " - active" } else { "" })
        }
      ]
      candidates[self.choose("What account do you want to \{verb}?", choices)]
    }
  }
  self.check_writable(host, action)
  if switching {
    self.config.switch_user(host, login)
    (self.io.stderr)("✓ Switched active account for \{host} to \{login}\n")
  } else {
    self.config.logout(host, Some(login))
    (self.io.stderr)("✓ Logged out of \{host} account \{login}\n")
    if active && self.config.accounts().get(host) is Some([next, ..]) {
      (self.io.stderr)("✓ Switched active account for \{host} to \{next}\n")
    }
  }
}
