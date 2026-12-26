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
  if action is ("logout" | "switch") {
    self.select_account(action, host, args)
    return 0
  }
  if action is ("login" | "refresh") {
    let interactive = !args.flag("with-token") && self.can_prompt()
    let host = if args.value("hostname") is Some(_) {
      host
    } else if action == "refresh" {
      let hosts = self.config.accounts().keys().collect()
      hosts.sort_by(String::lexical_compare)
      guard !hosts.is_empty() else {
        raise Diagnostic(
          "not logged in to any hosts. Use 'gh auth login' to authenticate with a host",
        )
      }
      let i = if hosts.length() == 1 {
        0
      } else {
        self.choose("What account do you want to refresh auth for?", hosts)
      }
      @github.hostname(hosts[i])
    } else if interactive && !args.flag("web") {
      if self.choose("Where do you use GitHub?", ["GitHub.com", "Other"]) == 0 {
        "github.com"
      } else {
        @github.hostname(self.prompt("Hostname:"))
      }
    } else {
      host
    }
    self.check_writable(host, action)
    let protocol = if action == "login" &&
      interactive &&
      args.value("git-protocol") is None {
      let i = self.choose(
        "What is your preferred protocol for Git operations on this host?",
        ["HTTPS", "SSH"],
      )
      Some(if i == 0 { "https" } else { "ssh" })
    } else {
      args.value("git-protocol")
    }
    if protocol is Some(p) && !(p is ("https" | "ssh")) {
      raise Failure("expected https or ssh")
    }
    let previous = if action == "refresh" {
      Some(
        self.config
        .accounts()
        .get(host)
        .bind(users => users.get(0))
        .unwrap_or_error(
          Diagnostic(
            "not logged in to " +
            host +
            ". use 'gh auth login' to authenticate with this host",
          ),
        ),
      )
    } else {
      None
    }
    let https = interactive &&
      protocol.unwrap_or(self.config.settings(Some(host))["git_protocol"]) ==
      "https"
    let configured = https && self.uses_helper(host)
    let setup = https &&
      !configured &&
      self.confirm(
        "Authenticate Git with your GitHub credentials?",
        default=true,
      )
    let paste = interactive &&
      action == "login" &&
      !args.flag("web") &&
      self.choose("How would you like to authenticate GitHub CLI?", [
        "Login with a web browser", "Paste an authentication token",
      ]) ==
      1
    let oauth_client = if args.flag("with-token") || paste {
      None
    } else if (self.io.env)("GH_OAUTH_CLIENT_ID") is Some(id) && !id.is_empty() {
      Some(id)
    } else if previous is Some(login) {
      self.config.oauth_client(host, login)
    } else {
      None
    }
    let token = if args.flag("with-token") {
      if (self.io.terminal)(0) {
        raise Failure("pipe the token to stdin when using --with-token")
      }
      @utf8.decode((self.io.read)("-")).trim().to_owned()
    } else if paste {
      (self.io.stderr)(
        "Tip: you can generate a Personal Access Token here https://\{host}/settings/tokens\n",
      )
      guard (self.io.read_secret)("Paste your authentication token:")
        is Some(value) else {
        raise Exit(2)
      }
      value.trim().to_owned()
    } else {
      guard oauth_client is Some(app) && app =~ re"^[a-zA-Z0-9_\-]+$" else {
        raise Failure(
          "set GH_OAUTH_CLIENT_ID for device login or use gh auth login --with-token",
        )
      }
      self.device_login(
        host,
        app,
        args,
        previous,
        interactive~,
        git=setup || configured,
      )
    }
    guard !token.is_empty() && token.iter().all(c => c.is_ascii_graphic()) else {
      raise Failure("invalid token format")
    }
    let client = @github.Client(host, self.backend, token~)
    let profile = client.send(@http.Request::get("user"))
    client.check(profile)
    if oauth_client is None &&
      profile.headers.get("X-OAuth-Scopes") is Some(header) &&
      !header.is_empty() {
      check_token_scopes(header)
    }
    guard profile.json() is { "login": String(login), .. } else {
      raise Failure("invalid user response")
    }
    if previous is Some(name) && !login.equal_ignore_ascii_case(name) {
      raise Diagnostic(
        "error refreshing credentials for \{name}, received credentials for \{login}, did you use the correct account in the browser?",
      )
    }
    self.config.activate(
      host,
      login,
      token,
      plaintext=args.flag("insecure-storage"),
      protocol?,
      oauth_client?,
    )
    if setup {
      self.configure_helper(host)
    }
    if !args.flag("with-token") {
      if !paste {
        (self.io.stderr)("✓ Authentication complete.\n")
      }
      if action == "login" {
        (self.io.stderr)("✓ Logged in as \{login}\n")
      }
    }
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
  let report = StringBuilder()
  for raw in hosts {
    let name = @github.hostname(raw)
    let users = config.get(name).unwrap_or([])
    let entries : Array[Json] = []
    let protocol = self.config.settings(Some(name))["git_protocol"]
    let use_env = name == host && self.environment_token(name) is Some(_)
    let accounts : Array[String?] = []
    if use_env {
      accounts.push(None)
    }
    for user in users {
      accounts.push(Some(user))
    }
    for i, login in accounts {
      if i > 0 && args.flag("active") {
        break
      }
      let from_env = login is None
      let credential = if from_env {
        self.environment_token(name)
      } else {
        self.config.credential(name, login)
      }
      let (token, storage) = credential.unwrap_or(("", "missing"))
      let source = if storage == "hosts.yml" &&
        @host.config_dir(self.io.env) is Some(dir) {
        dir + "/hosts.yml"
      } else {
        storage
      }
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
        user.equal_ignore_ascii_case(login.unwrap_or(user))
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
        "tokenSource": Json::string(source),
        "gitProtocol": Json::string(protocol),
        "state": Json::string(if ok { "success" } else { "error" }),
      }
      if args.flag("show-token") && !token.is_empty() {
        entry["token"] = Json::string(token)
      }
      if !ok {
        entry["error"] = "could not validate token"
      }
      if !scopes.is_empty() {
        entry["scopes"] = Json::string(scopes)
      }
      entries.push(Json::object(entry))
      if json is None {
        if i == 0 {
          if !results.is_empty() {
            report.write_char('\n')
          }
          report.write_string(name + "\n")
        } else {
          report.write_char('\n')
        }
        if ok {
          report.write_string(
            "  ✓ Logged in to \{name} account \{account} (\{source})\n  - Active account: \{active}\n  - Git operations protocol: \{protocol}\n  - Token: \{shown}\n",
          )
          if token.has_prefix("ghp_") || token.has_prefix("gho_") {
            let list = if scopes.is_empty() {
              "none"
            } else {
              scopes
              .split(",")
              .map(s => "'" + s.trim().to_owned() + "'")
              .collect()
              .join(", ")
            }
            report.write_string("  - Token scopes: " + list + "\n")
            let missing = missing_scopes(scopes)
            if !missing.is_empty() {
              report.write_string(
                "  ! Missing required token scopes: " +
                missing.join(", ") +
                "\n  - To request missing scopes, run: gh auth refresh -h \{name}\n",
              )
            }
          }
        } else {
          let target = if account.is_empty() {
            "using token"
          } else {
            "account " + account
          }
          report.write_string(
            "  X Failed to log in to \{name} \{target} (\{source})\n  - Active account: \{active}\n  - The token in \{source} is invalid.\n",
          )
          if !from_env {
            let action = if token.has_prefix("gho_") {
              "refresh"
            } else {
              "login"
            }
            report.write_string(
              "  - To re-authenticate, run: gh auth \{action} -h \{name}\n  - To forget about this account, run: gh auth logout -h \{name} -u \{account}\n",
            )
          }
        }
      }
    }
    if !entries.is_empty() {
      results[name] = Json::array(entries)
    }
  }
  if results.is_empty() {
    (self.io.stderr)(
      if !config.is_empty() && args.value("hostname") is Some(_) {
        "You are not logged into any accounts on \{host}\n"
      } else {
        let login = if self.color_enabled() {
          @format.styled_text("default+b", "gh auth login")
        } else {
          "gh auth login"
        }
        "You are not logged into any GitHub hosts. To log in, run: " +
        login +
        "\n"
      },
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
    (self.io.stderr)(report.to_string())
    1
  } else {
    self.io.print(report.to_string())
    0
  }
}

///|
async fn Application::device_login(
  self : Application,
  host : String,
  app : String,
  args : @cli.Arguments,
  previous : String?,
  interactive~ : Bool,
  git~ : Bool,
) -> String {
  let scopes = ["repo", "read:org", "gist"]
  let additional = args.csv("scopes")
  if git {
    additional.push("workflow")
  }
  let remove = args.csv("remove-scopes")
  if previous is Some(account) && !args.flag("reset-scopes") {
    guard self.config.credential(host, Some(account)) is Some((token, _)) else {
      raise Failure("missing stored credential")
    }
    let client = @github.Client(host, self.backend, token~)
    let old = client.send(@http.Request::get("user"))
    client.check(old)
    for raw in old.headers.get("X-OAuth-Scopes").unwrap_or("").split(",") {
      let scope = raw.trim().to_owned()
      additional.push(scope)
    }
  }
  for scope in additional {
    if !scope.is_empty() && !remove.contains(scope) && !scopes.contains(scope) {
      scopes.push(scope)
    }
  }
  @github.Client(host, self.backend).device_login(app, scopes, async fn(
    code,
    url,
  ) {
    (self.io.stderr)("\n! First copy your one-time code: \{code}\n")
    if args.flag("clipboard") {
      (self.io.clipboard)(code)
    }
    if interactive {
      ignore(self.prompt("Press Enter to open \{url} in your browser..."))
    } else {
      return (self.io.stderr)(
        "Open this URL to continue in your web browser: \{url}\n",
      )
    }
    (self.io.open_url)(url) catch {
      _ => (self.io.stderr)("Please open \{url} in your browser to continue.\n")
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
