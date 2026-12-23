///|
priv suberror Exit {
  Exit(Int32)
}

///|
fn needs_repository(args : @cli.Arguments) -> Bool {
  match args.command {
    Auth | Config | Alias | Search | Status | Org | Gist | SshKey | GpgKey =>
      false
    AgentTask =>
      args.action == "create" ||
      (args.action == "view" && args.value("session") is Some(_))
    Codespace | Attestation | Copilot | Preview | Skill | Extension => false
    Project => args.action is ("link" | "unlink") && args.value("team") is None
    Repo =>
      !(args.action
      is ("create" | "list" | "license" | "gitignore" | "set-default"))
    Variable | Secret | Ruleset =>
      args.value("org") is None && !args.flag("user")
    Api =>
      ["endpoint", "field"].any(key => {
        args.values(key).any(s => s.contains("{owner}") || s.contains("{repo}"))
      })
    Browse
    | Issue
    | Pull
    | Run
    | Workflow
    | Release
    | Label
    | Discussion
    | Cache => true
  }
}

///|
async fn Application::dispatch(
  self : Application,
  args : @cli.Arguments,
) -> Int32 {
  let { command, action, .. } = args
  if command is (Config | Alias) {
    args.validate_action(interactive=self.can_prompt())
    self.settings(args)
    return 0
  }
  if command is Copilot {
    return self.copilot(args)
  }
  if command is Preview {
    self.preview(args)
    return 0
  }
  let default_host = @github.hostname(
    (self.io.env)("GH_HOST").unwrap_or("github.com"),
  )
  let checkout_view = command is Repo &&
    action == "view" &&
    args.repository is None
  let mut git_error = None
  let repo = if needs_repository(args) {
    self.resolve_repo(args.repository, default_host, use_env=!checkout_view) catch {
      Failure(msg) if checkout_view => {
        git_error = Some(msg)
        None
      }
      err => raise err
    }
  } else {
    None
  }
  let inferred_host = if command is Api {
    default_host
  } else {
    repo.map(r => r.host).unwrap_or(default_host)
  }
  let host = @github.hostname(args.value("hostname").unwrap_or(inferred_host))
  if command is Auth {
    args.validate_action(interactive=self.can_prompt())
    return self.auth(action, host, args)
  }
  if host != "github.com" &&
    host != default_host &&
    args.value("hostname") is None &&
    self.environment_token(host) is Some(_) {
    raise Failure(
      "set GH_HOST to \{host} before sending an environment token to this host",
    )
  }
  let credential = self.token(host)
  if command is AgentTask {
    guard host == "github.com" else {
      raise Diagnostic("agent tasks are not supported on this host")
    }
    guard credential is Some((token, "hosts.yml" | "keyring")) &&
      token.has_prefix("gho_") else {
      raise Diagnostic(
        "this command requires an OAuth token. Re-authenticate with: gh auth login",
      )
    }
  }
  let allow_signed_out = match command {
    Release => action == "download"
    Attestation =>
      action == "trusted-root" ||
      (action == "verify" && args.value("bundle") is Some(_))
    Extension => action == "install"
    Skill => true
    _ => false
  }
  if credential is None && !allow_signed_out {
    if command is Codespace && args.nested.is_empty() {
      (self.io.stderr)(
        "To get started with GitHub CLI, please run:  gh auth login -s codespace\n",
      )
      return 4
    }
    (self.io.stderr)(
      "To get started with GitHub CLI, please run:  gh auth login\nAlternatively, populate the GH_TOKEN environment variable with a GitHub API authentication token.\n",
    )
    return 4
  }
  args.validate_action(interactive=self.can_prompt())
  if command is Repo && action == "set-default" {
    self.set_default(args, default_host)
    return 0
  }
  if git_error is Some(msg) {
    (self.io.stderr)(msg.replace_all(old="\u001b", new="") + "\n")
    return 1
  }
  let client = @github.Client(
    host,
    self.backend,
    token?=credential.map(pair => pair.0),
  )
  let ctx = Context::{ app: self, client, args, repo, }
  ctx.execute()
  0
}

///|
async fn Context::execute(self : Context) -> Unit {
  let { command, action, nested, .. } = self.args
  match command {
    AgentTask => self.agent_tasks(action)
    Codespace => self.codespaces(action)
    Attestation => self.attestations(action)
    Extension => self.extensions(action)
    Skill => self.skills(action)
    Browse => self.browse()
    Api => self.api()
    Repo if !nested.is_empty() => self.repo_resource(action, nested)
    Repo => self.repos(action)
    Status => self.status()
    Issue | Pull if action == "status" => self.status()
    Issue => self.tickets(Issue, action)
    Pull => self.tickets(Pull, action)
    Run => self.runs(action)
    Workflow => self.workflows(action)
    Release => self.releases(action)
    Search => self.search(action)
    Org => {
      let rows = @ops.collect(
        self.client,
        @http.Request::get("user/orgs"),
        self.args.limit(),
      )
      self.show(Json::array(rows), row => @ops.text(row, "login"))
    }
    Label => self.labels(action)
    Discussion => self.discussions(action)
    Project => self.projects(action)
    Cache => self.caches(action)
    Ruleset => self.rulesets(action)
    Secret | Variable => self.variables(action)
    Gist => self.gists(action)
    SshKey | GpgKey => self.keys(action)
    Auth | Config | Alias | Copilot | Preview =>
      raise Failure("unexpected local command")
  }
}
