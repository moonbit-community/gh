///|
/// Bind operands to the names consumed by operations. Command argument
/// checks run before authentication, whereas action requirements (including
/// confirmation) run only once the account has been selected.
fn bind(
  path : String,
  args : Array[String],
  matches : Matches,
  full_help : Bool,
) -> Unit raise {
  let count = args.length()
  if path == "release edit" && matches.values.get("tag") is Some(tags) {
    matches.values["new-tag"] = tags
  }
  fn usage(message : String) -> Unit raise {
    raise UsageError(flag_error(message, path, full_help))
  }
  fn exact(n : Int32) -> Unit raise {
    if count != n {
      raise UsageError("accepts \{n} arg(s), received \{count}\n")
    }
  }
  fn at_least(n : Int32) -> Unit raise {
    if count < n {
      raise UsageError(
        "requires at least \{n} arg(s), only received \{count}\n",
      )
    }
  }
  fn range(min : Int32, max : Int32) -> Unit raise {
    if count < min || count > max {
      if min == 0 {
        raise UsageError("accepts at most \{max} arg(s), received \{count}\n")
      }
      raise UsageError(
        "accepts between \{min} and \{max} arg(s), received \{count}\n",
      )
    }
  }
  if count == 0 {
    let error = match path {
      "alias delete" if matches.flags.get("all") != Some(true) =>
        "specify an alias to delete or `--all`"
      "extension upgrade" if matches.flags.get("all") != Some(true) =>
        "specify an extension to upgrade or `--all`"
      "attestation download" | "attestation verify" =>
        "must specify file path or container image URI, as well as one of --owner or --repo"
      "extension install" | "skill install" =>
        "must specify a repository to install from"
      "gist clone" => "cannot clone: gist argument required"
      "gpg-key delete" | "ssh-key delete" => "cannot delete: key id required"
      "issue develop" => "issue number or url is required"
      "issue transfer" => "issue and destination repository are required"
      "label clone" =>
        "cannot clone labels: source-repository argument required"
      "label create" => "cannot create label: name argument required"
      "label delete" => "cannot delete label: name argument required"
      "label edit" => "cannot update label: name argument required"
      "pr close" => "cannot close pull request: number, url, or branch required"
      "pr revert" =>
        "cannot revert pull request: number, url, or branch required"
      "repo autolink create" =>
        "Cannot create autolink: keyPrefix and urlTemplate arguments are both required"
      "repo clone" => "cannot clone: repository argument required"
      "skill search" => "cannot search: query argument required"
      _ => ""
    }
    if error != "" {
      return usage(error)
    }
  }
  let keys = match path {
    "api" => {
      exact(1)
      ["endpoint"]
    }
    "alias set" => {
      exact(2)
      ["name", "expansion"]
    }
    "alias import" => ["file"]
    "alias delete"
    | "extension create"
    | "extension upgrade"
    | "repo create"
    | "secret set"
    | "variable set"
    | "repo rename" => ["name"]
    "agent-task create" | "preview prompter" => ["prompt"]
    "agent-task view" => ["session"]
    "attestation download"
    | "attestation verify"
    | "gpg-key add"
    | "ssh-key add" => ["file"]
    "browse" => ["target"]
    "auth git-credential" => {
      exact(1)
      ["operation"]
    }
    "codespace cp"
    | "codespace ssh"
    | "copilot"
    | "extension search"
    | "skill search"
    | "skill update" => ["args..."]
    "codespace ports forward" | "codespace ports visibility" => {
      at_least(1)
      ["ports..."]
    }
    "config get" => {
      exact(1)
      ["key"]
    }
    "config set" => {
      exact(2)
      ["key", "value"]
    }
    "discussion view"
    | "discussion edit"
    | "discussion comment"
    | "issue close"
    | "issue comment"
    | "issue delete"
    | "issue develop"
    | "issue lock"
    | "issue pin"
    | "issue reopen"
    | "issue unlock"
    | "issue unpin"
    | "issue view"
    | "pr lock"
    | "pr reopen"
    | "pr unlock" => {
      exact(1)
      ["number"]
    }
    "issue edit" => {
      at_least(1)
      ["number..."]
    }
    "issue transfer" => {
      exact(2)
      ["number", "destination"]
    }
    "extension exec" => {
      at_least(1)
      ["name", "args..."]
    }
    "extension install"
    | "extension remove"
    | "repo deploy-key add"
    | "repo gitignore view"
    | "repo license view"
    | "secret delete"
    | "variable delete"
    | "variable get" => {
      exact(1)
      ["name"]
    }
    "gist clone" => ["id", "directory"]
    "gist create" => ["files..."]
    "gist edit" => ["id", "file"]
    "gist rename" => {
      exact(3)
      ["id", "old", "new"]
    }
    "gpg-key delete"
    | "ssh-key delete"
    | "repo autolink delete"
    | "repo autolink view"
    | "repo deploy-key delete" => {
      exact(1)
      ["id"]
    }
    "gist delete"
    | "gist view"
    | "cache delete"
    | "ruleset view"
    | "run cancel"
    | "run delete"
    | "run download"
    | "run rerun"
    | "run view"
    | "run watch"
    | "workflow disable"
    | "workflow enable"
    | "workflow run"
    | "workflow view" => ["id"]
    "label clone" => ["source"]
    "label create" | "label delete" | "label edit" => ["label"]
    "pr checkout"
    | "pr checks"
    | "pr close"
    | "pr comment"
    | "pr diff"
    | "pr edit"
    | "pr merge"
    | "pr ready"
    | "pr revert"
    | "pr review"
    | "pr update-branch"
    | "pr view" => ["number"]
    "project item-edit" => ["project-number"]
    "project close"
    | "project copy"
    | "project delete"
    | "project edit"
    | "project field-create"
    | "project field-list"
    | "project item-add"
    | "project item-archive"
    | "project item-create"
    | "project item-delete"
    | "project item-list"
    | "project link"
    | "project mark-template"
    | "project unlink"
    | "project view" => ["number"]
    "release delete" | "release edit" => {
      exact(1)
      ["tag"]
    }
    "release create" => ["tag", "files..."]
    "release download" | "release verify" | "release view" => ["tag"]
    "release delete-asset" => {
      exact(2)
      ["tag", "asset"]
    }
    "release upload" => {
      at_least(2)
      ["tag", "files..."]
    }
    "release verify-asset" => ["paths..."]
    "repo archive"
    | "repo delete"
    | "repo edit"
    | "repo fork"
    | "repo set-default"
    | "repo sync"
    | "repo unarchive"
    | "repo view" => ["repository"]
    "repo autolink create" => {
      exact(2)
      ["name", "url"]
    }
    "repo clone" => ["repository", "directory"]
    "repo list" => ["owner"]
    "repo read-dir" => ["path"]
    "repo read-file" => {
      exact(1)
      ["path"]
    }
    "ruleset check" => ["branch"]
    "search code"
    | "search commits"
    | "search issues"
    | "search prs"
    | "search repos" => ["query..."]
    "skill install" | "skill preview" => {
      range(1, 2)
      ["source", "skill"]
    }
    "skill publish" => ["directory"]
    _ => []
  }
  for i, key in keys {
    if i >= count {
      return
    }
    if key.strip_suffix("...") is Some(k) {
      matches.values[k.to_owned()] = args[i:].to_owned()
      return
    }
    matches.values[key] = [args[i]]
  }
  range(0, keys.length())
}
