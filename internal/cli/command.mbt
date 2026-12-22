///|
const VERSION = "gh version 0.1.3 (MoonBit)"

///|
pub(all) enum Command {
  Auth
  Config
  Alias
  Api
  Repo
  Browse
  Status
  Issue
  Pull
  Run
  Workflow
  Release
  Search
  Label
  Discussion
  Project
  Cache
  Ruleset
  Variable
  Secret
  Gist
  SshKey
  GpgKey
  Org
}

///|
priv enum Target {
  Execute(Command)
  Version
  Licenses
  Completion
}

///|
priv enum Category {
  Core
  Actions
  Additional
  Hidden
}

///|
let commands : Map[String, (Target, (String) -> @arg.Command, Category, String)] = {
  "auth": (
    Execute(Auth),
    auth_command,
    Core,
    "Authenticate gh and git with GitHub",
  ),
  "browse": (
    Execute(Browse),
    browse_command,
    Core,
    "Open repositories, issues, pull requests, and more in the browser",
  ),
  "discussion": (
    Execute(Discussion),
    discussion_command,
    Core,
    "Work with GitHub Discussions (preview)",
  ),
  "gist": (Execute(Gist), gist_command, Core, "Manage gists"),
  "issue": (Execute(Issue), ticket_command, Core, "Manage issues"),
  "org": (Execute(Org), org_command, Core, "Manage organizations"),
  "pr": (Execute(Pull), ticket_command, Core, "Manage pull requests"),
  "project": (
    Execute(Project),
    project_command,
    Core,
    "Work with GitHub Projects.",
  ),
  "release": (Execute(Release), release_command, Core, "Manage releases"),
  "repo": (Execute(Repo), repo_command, Core, "Manage repositories"),
  "cache": (
    Execute(Cache),
    cache_command,
    Actions,
    "Manage GitHub Actions caches",
  ),
  "run": (
    Execute(Run),
    run_command,
    Actions,
    "View details about workflow runs",
  ),
  "workflow": (
    Execute(Workflow),
    workflow_command,
    Actions,
    "View details about GitHub Actions workflows",
  ),
  "alias": (
    Execute(Alias),
    alias_command,
    Additional,
    "Create command shortcuts",
  ),
  "api": (
    Execute(Api),
    api_command,
    Additional,
    "Make an authenticated GitHub API request",
  ),
  "completion": (
    Completion,
    name => {
      @arg.Command(name, about="Generate shell completion", options=[
        @arg.OptionArg("shell", short='s', required=true),
      ])
    },
    Additional,
    "Generate shell completion scripts",
  ),
  "config": (
    Execute(Config),
    config_command,
    Additional,
    "Manage configuration for gh",
  ),
  "gpg-key": (Execute(GpgKey), key_command, Additional, "Manage GPG keys"),
  "label": (Execute(Label), label_command, Additional, "Manage labels"),
  "licenses": (
    Licenses,
    name => @arg.Command(name, about="Show third-party license information"),
    Additional,
    "View third-party license information",
  ),
  "ruleset": (
    Execute(Ruleset),
    ruleset_command,
    Additional,
    "View info about repo rulesets",
  ),
  "search": (
    Execute(Search),
    search_command,
    Additional,
    "Search for repositories, issues, and pull requests",
  ),
  "secret": (
    Execute(Secret),
    variable_command,
    Additional,
    "Manage GitHub secrets",
  ),
  "ssh-key": (Execute(SshKey), key_command, Additional, "Manage SSH keys"),
  "status": (
    Execute(Status),
    status_command,
    Additional,
    "Print information about relevant issues, pull requests, and notifications across repositories",
  ),
  "variable": (
    Execute(Variable),
    variable_command,
    Additional,
    "Manage GitHub Actions variables",
  ),
  "rs": (Execute(Ruleset), ruleset_command, Hidden, ""),
  "version": (
    Version,
    name => @arg.Command(name, about="Print the version"),
    Hidden,
    "",
  ),
}

///|
fn root(repository~ : Bool = false) -> @arg.Command {
  @arg.Command(
    "gh",
    about="Work with GitHub from the command line",
    version=VERSION,
    arg_required_else_help=true,
    options=if repository {
      [
        @arg.OptionArg(
          repo_option.name,
          short?=repo_option.short,
          global=true,
          about=repo_option.about,
        ),
      ]
    } else {
      []
    },
    subcommands=[ for name, entry in commands => (entry.1)(name) ],
  )
}
