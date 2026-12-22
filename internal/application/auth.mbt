///|
fn Application::environment_token(
  self : Application,
  host : String,
) -> (String, String)? {
  let keys = if @github.public_host(host) {
    ["GH_TOKEN", "GITHUB_TOKEN"]
  } else {
    ["GH_ENTERPRISE_TOKEN", "GITHUB_ENTERPRISE_TOKEN"]
  }
  for key in keys {
    if (self.io.env)(key) is Some(token) && !token.is_empty() {
      return Some((token, key))
    }
  }
  None
}

///|
async fn Application::token(
  self : Application,
  host : String,
  user? : String,
) -> (String, String)? {
  if user is None && self.environment_token(host) is Some(pair) {
    return Some(pair)
  }
  self.config.credential(host, user)
}

///|
async fn Application::auth(
  self : Application,
  action : String,
  host : String,
  args : @cli.Arguments,
) -> Int32 {
  if action == "setup-git" {
    self.setup_git(host, args)
    return 0
  }
  if action == "git-credential" {
    self.git_credential(host, args)
    return 0
  }
  if action is ("login" | "refresh" | "logout" | "switch") {
    if self.environment_token(host) is Some((_, key)) {
      raise Failure("unset " + key + " before changing stored accounts")
    }
    if action is ("logout" | "switch") && self.config.accounts().is_empty() {
      raise Diagnostic("not logged in to any hosts")
    }
    if action == "logout" {
      self.config.logout(host, args.value("user"))
      return 0
    }
    if action == "switch" {
      self.config.switch_user(host, args.required("user"))
      return 0
    }
    let protocol = args.value("git-protocol")
    if protocol is Some(p) && !(p is ("https" | "ssh")) {
      raise Failure("expected https or ssh")
    }
    let previous = if action == "refresh" {
      Some(
        self.config
        .accounts()
        .get(host)
        .bind(users => users.get(0))
        .unwrap_or_error(Failure("no stored account to refresh")),
      )
    } else {
      None
    }
    let token = if args.flag("with-token") {
      @utf8.decode((self.io.read)("-")).trim().to_owned()
    } else {
      self.device_login(host, args, previous)
    }
    guard !token.is_empty() && token.iter().all(c => c.is_ascii_graphic()) else {
      raise Failure("invalid token format")
    }
    let client = @github.Client(host, self.backend, token~)
    guard client.request(@http.Request::get("user"))
      is { "login": String(login), .. } else {
      raise Failure("invalid user response")
    }
    if previous is Some(name) && !login.equal_ignore_ascii_case(name) {
      raise Failure("signed in with a different account")
    }
    self.config.activate(
      host,
      login,
      token,
      plaintext=args.flag("insecure-storage"),
      protocol?,
    )
    (self.io.stderr)("Logged in as \{login}\n")
    return 0
  }
  if action == "token" {
    guard self.token(host, user?=args.value("user")) is Some((token, _)) else {
      raise Diagnostic("no oauth token found for " + host)
    }
    self.io.print(token + "\n")
    return 0
  }
  self.auth_status(host, args)
}

///|
async fn Application::auth_status(
  self : Application,
  host : String,
  args : @cli.Arguments,
) -> Int32 {
  let json = args.value("json")
  if json is Some(key) && key != "hosts" {
    raise Failure("expected --json hosts")
  }
  let config = self.config.accounts()
  let hosts = if args.value("hostname") is Some(_) {
    [host]
  } else {
    let names = config.keys().collect()
    if !names.contains(host) {
      names.push(host)
    }
    names
  }
  let results = Map([])
  let mut invalid = false
  for raw in hosts {
    let name = @github.hostname(raw)
    let users = config.get(name).unwrap_or([])
    let entries : Array[Json] = []
    let protocol = self.config.settings(Some(name))["git_protocol"]
    let use_env = name == host && self.environment_token(name) is Some(_)
    let count = if args.flag("active") || use_env {
      1
    } else {
      users.length().max(1)
    }
    for i in 0..<count {
      let login = users.get(i)
      let credential = if use_env {
        self.environment_token(name)
      } else {
        self.config.credential(name, login)
      }
      if credential is None && login is None {
        continue
      }
      let (token, source) = credential.unwrap_or(("", "missing"))
      let mut scopes = ""
      let profile = if token.is_empty() {
        Json::null()
      } else {
        let client = @github.Client(name, self.backend, token~)
        try {
          let reply = client.send(@http.Request::get("user"))
          client.check(reply)
          scopes = reply.headers.get("X-OAuth-Scopes").unwrap_or("")
          reply.json()
        } catch {
          _ => Json::null()
        }
      }
      let user = @ops.text(profile, "login")
      let ok = !user.is_empty() &&
        (
          use_env ||
          login is None ||
          user.equal_ignore_ascii_case(login.unwrap_or(""))
        )
      let active = i == 0
      let account = if user.is_empty() { login.unwrap_or("") } else { user }
      let shown = if args.flag("show-token") {
        token
      } else {
        mask_token(token)
      }
      if !ok {
        invalid = true
      }
      let entry : Map[String, Json] = {
        "active": Json::boolean(active),
        "host": Json::string(name),
        "login": Json::string(account),
        "token": Json::string(shown),
        "tokenSource": Json::string(source),
        "gitProtocol": Json::string(protocol),
        "state": Json::string(if ok { "success" } else { "error" }),
      }
      if !scopes.is_empty() {
        entry["scopes"] = Json::string(scopes)
      }
      entries.push(Json::object(entry))
      if json is None {
        if ok {
          self.io.print(
            "\{name}\n  ✓ Logged in to \{name} account \{account} (\{source})\n  - Active account: \{active}\n  - Git operations protocol: \{protocol}\n  - Token: \{shown}\n",
          )
          if !scopes.is_empty() {
            let list = scopes
              .split(",")
              .map(s => "'" + s.trim().to_owned() + "'")
              .collect()
            self.io.print("  - Token scopes: " + list.join(", ") + "\n")
          }
        } else {
          (self.io.stderr)(
            "Failed to log in to \{name} account \{account} (\{source})\n",
          )
        }
      }
    }
    if !entries.is_empty() {
      results[name] = Json::array(entries)
    }
  }
  if results.is_empty() {
    (self.io.stderr)(
      "You are not logged into any GitHub hosts. To log in, run: gh auth login\n",
    )
  }
  if json is Some(_) {
    self.json({ "hosts": Json::object(results) }, output_filter(args))
    return 0
  }
  if results.is_empty() {
    return 1
  }
  if invalid {
    1
  } else {
    0
  }
}

///|
async fn Application::device_login(
  self : Application,
  host : String,
  args : @cli.Arguments,
  previous : String?,
) -> String {
  guard (self.io.env)("GH_OAUTH_CLIENT_ID") is Some(app) && !app.is_empty() else {
    raise Failure(
      "set GH_OAUTH_CLIENT_ID for device login or use gh auth login --with-token",
    )
  }
  let scopes = ["repo", "read:org", "gist"]
  if previous is Some(account) && !args.flag("reset-scopes") {
    guard self.config.credential(host, Some(account)) is Some((token, _)) else {
      raise Failure("missing stored credential")
    }
    let client = @github.Client(host, self.backend, token~)
    let old = client.send(@http.Request::get("user"))
    client.check(old)
    let remove = args.csv("remove-scopes")
    for raw in old.headers.get("X-OAuth-Scopes").unwrap_or("").split(",") {
      let scope = raw.trim().to_owned()
      if !scope.is_empty() && !remove.contains(scope) && !scopes.contains(scope) {
        scopes.push(scope)
      }
    }
  }
  for scope in args.csv("scopes") {
    if !scopes.contains(scope) {
      scopes.push(scope)
    }
  }
  @github.Client(host, self.backend).device_login(app, scopes, async fn(
    code,
    url,
  ) {
    (self.io.stderr)("Open \{url} and enter the one-time code \{code}\n")
    if args.flag("clipboard") {
      (self.io.clipboard)(code)
    }
    (self.io.open_url)(url) catch {
      _ => ()
    }
  })
}

///|
fn mask_token(token : String) -> String {
  let prefix = ["ghp_", "gho_", "ghu_", "ghs_", "ghr_", "github_pat_"]
    .filter(p => token.has_prefix(p))
    .get(0)
    .unwrap_or("")
  prefix + "*".repeat(token.length() - prefix.length())
}
