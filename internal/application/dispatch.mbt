///|
priv suberror Exit {
  Exit(Int32)
}

///|
fn needs_repository(args : @cli.Arguments) -> Bool {
  match args.command {
    Auth | Config | Alias | Search | Status | Org | Gist | SshKey | GpgKey =>
      false
    Project => args.action is ("link" | "unlink")
    Repo =>
      !(args.action
      is ("create" | "list" | "license" | "gitignore" | "set-default"))
    Variable | Secret | Ruleset => args.value("org") is None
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
    self.settings(args)
    return 0
  }
  if command is Api && args.value("repo") is Some(_) {
    raise Failure("unknown flag: --repo")
  }
  let default_host = @github.hostname(
    (self.io.env)("GH_HOST").unwrap_or("github.com"),
  )
  if command is Repo && action == "set-default" {
    self.set_default(args, default_host)
    return 0
  }
  let repo = if needs_repository(args) {
    self.resolve_repo(args.repository, default_host)
  } else {
    None
  }
  if command is Browse || (command is Repo && action == "clone") {
    guard repo is Some(repo) else { raise Failure("specify a repository") }
    if command is Browse {
      self.browse(repo, args)
    } else {
      self.clone(repo, args)
    }
    return 0
  }
  let inferred_host = if command is Api {
    default_host
  } else {
    repo.map(r => r.host).unwrap_or(default_host)
  }
  let host = @github.hostname(args.value("hostname").unwrap_or(inferred_host))
  let anonymous = args.flag("anonymous")
  if command is Auth {
    if anonymous {
      raise Failure("--anonymous cannot be used with auth")
    }
    return self.auth(action, host, args)
  }
  if !anonymous &&
    host != "github.com" &&
    host != default_host &&
    args.value("hostname") is None &&
    self.environment_token(host) is Some(_) {
    raise Failure(
      "set GH_HOST to \{host} before sending an environment token to this host",
    )
  }
  let credential = if anonymous { None } else { self.token(host) }
  if credential is None && !anonymous {
    (self.io.stderr)(
      "gh: run 'gh auth login' or set GH_TOKEN to authenticate\n",
    )
    return 4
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
    Auth | Config | Alias | Browse => raise Failure("unexpected local command")
  }
}
