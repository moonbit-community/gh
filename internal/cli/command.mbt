///|
const VERSION = "gh version 0.1.2 (MoonBit)"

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
let commands : Map[String, (Target, (String) -> @arg.Command)] = {
  "auth": (Execute(Auth), auth_command),
  "config": (Execute(Config), config_command),
  "alias": (Execute(Alias), alias_command),
  "api": (Execute(Api), api_command),
  "repo": (Execute(Repo), repo_command),
  "browse": (Execute(Browse), browse_command),
  "status": (Execute(Status), status_command),
  "issue": (Execute(Issue), ticket_command),
  "pr": (Execute(Pull), ticket_command),
  "run": (Execute(Run), run_command),
  "workflow": (Execute(Workflow), workflow_command),
  "release": (Execute(Release), release_command),
  "search": (Execute(Search), search_command),
  "label": (Execute(Label), label_command),
  "discussion": (Execute(Discussion), discussion_command),
  "project": (Execute(Project), project_command),
  "cache": (Execute(Cache), cache_command),
  "ruleset": (Execute(Ruleset), ruleset_command),
  "variable": (Execute(Variable), variable_command),
  "secret": (Execute(Secret), variable_command),
  "gist": (Execute(Gist), gist_command),
  "ssh-key": (Execute(SshKey), key_command),
  "gpg-key": (Execute(GpgKey), key_command),
  "org": (Execute(Org), org_command),
  "version": (Version, name => @arg.Command(name, about="Print the version")),
  "licenses": (
    Licenses,
    name => @arg.Command(name, about="Show third-party license information"),
  ),
  "completion": (
    Completion,
    name => {
      @arg.Command(name, about="Generate shell completion", options=[
        @arg.OptionArg("shell", short='s', required=true),
      ])
    },
  ),
}

///|
fn root() -> @arg.Command {
  @arg.Command(
    "gh",
    about="Work with GitHub from the command line",
    version=VERSION,
    arg_required_else_help=true,
    flags=[
      @arg.FlagArg(
        "anonymous",
        global=true,
        about="Access public endpoints without credentials",
      ),
    ],
    options=[
      @arg.OptionArg(
        "repo",
        short='R',
        global=true,
        about="Select [HOST/]OWNER/REPO",
      ),
    ],
    subcommands=[ for name, entry in commands => (entry.1)(name) ],
  )
}
