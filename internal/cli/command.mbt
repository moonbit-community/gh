///|
const VERSION = "gh version 0.1.9 (MoonBit)"

///|
pub(all) enum Command {
  AgentTask
  Attestation
  Codespace
  Copilot
  Extension
  Preview
  Skill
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
let commands : Map[String, (Target, Category)] = {
  "auth": (Execute(Auth), Core),
  "browse": (Execute(Browse), Core),
  "codespace": (Execute(Codespace), Core),
  "discussion": (Execute(Discussion), Core),
  "gist": (Execute(Gist), Core),
  "issue": (Execute(Issue), Core),
  "org": (Execute(Org), Core),
  "pr": (Execute(Pull), Core),
  "project": (Execute(Project), Core),
  "release": (Execute(Release), Core),
  "repo": (Execute(Repo), Core),
  "skill": (Execute(Skill), Core),
  "cache": (Execute(Cache), Actions),
  "run": (Execute(Run), Actions),
  "workflow": (Execute(Workflow), Actions),
  "agent-task": (Execute(AgentTask), Additional),
  "alias": (Execute(Alias), Additional),
  "api": (Execute(Api), Additional),
  "attestation": (Execute(Attestation), Additional),
  "completion": (Completion, Additional),
  "config": (Execute(Config), Additional),
  "copilot": (Execute(Copilot), Additional),
  "extension": (Execute(Extension), Additional),
  "gpg-key": (Execute(GpgKey), Additional),
  "label": (Execute(Label), Additional),
  "licenses": (Licenses, Additional),
  "preview": (Execute(Preview), Additional),
  "ruleset": (Execute(Ruleset), Additional),
  "search": (Execute(Search), Additional),
  "secret": (Execute(Secret), Additional),
  "ssh-key": (Execute(SshKey), Additional),
  "status": (Execute(Status), Additional),
  "variable": (Execute(Variable), Additional),
  "version": (Version, Hidden),
}
