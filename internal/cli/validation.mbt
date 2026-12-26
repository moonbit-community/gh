///|
/// Run command preconditions after authentication and before starting an
/// action. An explicit false is present for settings but cannot confirm a write.
pub fn Arguments::validate_action(
  self : Arguments,
  interactive~ : Bool,
) -> Unit raise {
  self.validate_fields()
  fn active(key : String) -> Bool {
    self.flag(key) || self.value(key) is Some(_)
  }
  fn usage(message : String) -> Unit raise {
    raise UsageError(flag_error(message, self.path, self.full_help))
  }
  fn need(name : String) -> Unit raise {
    if !active(name) {
      raise UsageError("required flag \"" + name + "\" not set\n")
    }
  }
  fn require_if(flag : String, requirement : String) -> Unit raise {
    if active(flag) && !active(requirement) {
      raise UsageError("--" + flag + " requires --" + requirement + "\n")
    }
  }
  fn exclusive(keys : Array[String]) -> Unit raise {
    let found = keys.filter(active)
    if found.length() > 1 {
      raise UsageError("specify only one of --" + found.join(" or --") + "\n")
    }
  }
  fn conflicts(key : String, others : Array[String]) -> Unit raise {
    if active(key) {
      for other in others {
        exclusive([key, other])
      }
    }
  }
  if !interactive {
    let missing = match self.path {
      "run cancel" | "run watch" | "run delete" if !active("id") => "run ID"
      "run view" if !active("id") && !active("job") => "run or job ID"
      "run rerun" if !active("id") && !active("job") => "`<run-id>` or `--job`"
      "pr checkout" if !active("number") =>
        "pull request number, URL, or branch"
      "repo rename" if !active("name") => "new name argument"
      "auth refresh" if !active("hostname") => "--hostname"
      _ => ""
    }
    if missing != "" {
      usage(missing + " required when not running interactively")
    }
  }
  exclusive(["body", "body-file"])
  match self.path {
    "repo archive"
    | "repo unarchive"
    | "repo delete"
    | "repo autolink delete"
    | "release delete"
    | "release delete-asset"
    | "label delete"
    | "issue delete"
    | "gist delete"
    | "ssh-key delete"
    | "gpg-key delete" =>
      if !self.flag("yes") {
        usage("--yes required when not running interactively")
      }
    "repo rename" =>
      if !self.flag("yes") {
        usage("--yes required when passing a single argument")
      }
    "repo create" => {
      if self.matches.values.is_empty() && self.matches.flags.is_empty() {
        usage("at least one argument required in non-interactive mode")
      }
      match ["public", "private", "internal"].filter(active).length() {
        0 =>
          usage(
            "`--public`, `--private`, or `--internal` required when not running interactively",
          )
        1 => ()
        _ =>
          usage(
            "expected exactly one of `--public`, `--private`, or `--internal`",
          )
      }
      if !active("source") {
        for key in ["remote", "push"] {
          if active(key) {
            usage("the `--" + key + "` option can only be used with `--source`")
          }
        }
        if !active("name") {
          usage("name argument required to create new remote repository")
        }
      } else if ["clone", "template", "gitignore", "license"].any(active) {
        usage(
          "the `--source` option is not supported with `--clone`, `--template`, `--license`, or `--gitignore`",
        )
      }
      if active("template") {
        if active("gitignore") || active("license") {
          usage(
            ".gitignore and license templates are not added when template is provided",
          )
        }
        if active("add-readme") {
          usage("the `--add-readme` option is not supported with `--template`")
        }
        if active("team") {
          usage("the `--template` option is not supported with `--team`")
        }
      } else if active("include-all-branches") {
        usage(
          "the `--include-all-branches` option is only supported when using `--template`",
        )
      }
    }
    "repo list" =>
      for (left, right) in [("archived", "no-archived"), ("source", "fork")] {
        if active(left) && active(right) {
          usage("specify only one of `--" + left + "` or `--" + right + "`")
        }
      }
    "repo set-default" => {
      let modes = ["repository", "view", "unset"]
      exclusive(modes)
      if !modes.any(active) {
        raise UsageError("specify a repository or use --view or --unset\n")
      }
    }
    "repo read-file" => {
      exclusive(["output", "json"])
      require_if("clobber", "output")
    }
    "auth setup-git" =>
      if active("force") && !active("hostname") {
        usage("`--force` must be used in conjunction with `--hostname`")
      }
    "auth git-credential" => need("hostname")
    "agent-task create" => exclusive(["from-file", "prompt"])
    "alias delete" | "extension upgrade" => exclusive(["all", "name"])
    "browse" =>
      exclusive([
        "actions", "projects", "releases", "settings", "wiki", "commit", "branch",
      ])
    "cache delete" => {
      conflicts("all", ["id", "ref"])
      require_if("succeed-on-no-caches", "all")
    }
    "codespace delete" => exclusive(["all", "codespace", "days"])
    "codespace list" => require_if("user", "org")
    "discussion comment" => conflicts("delete", ["edit", "body", "body-file"])
    "gist list" => require_if("include-content", "filter")
    "gist create" => exclusive(["public", "secret"])
    "issue edit" | "pr edit" => {
      if self.values("number").length() > 1 {
        for key in ["add-sub-issue", "attach", "editor"] {
          if active(key) {
            usage("--" + key + " cannot be used when editing multiple issues")
          }
        }
      }
      exclusive(["milestone", "remove-milestone"])
      exclusive(["parent", "remove-parent"])
      exclusive(["type", "remove-type"])
    }
    "issue comment" | "pr comment" => {
      require_if("create-if-none", "edit-last")
      conflicts("delete-last", [
        "body", "body-file", "attach", "editor", "web", "edit-last",
      ])
    }
    "issue develop" =>
      conflicts("list", ["checkout", "worktree", "base", "name", "branch-repo"])
    "pr checkout" => exclusive(["detach", "branch"])
    "pr checks" =>
      if active("fail-fast") && !active("watch") {
        usage("cannot use `--fail-fast` flag without `--watch` flag")
      }
    "pr diff" => exclusive(["patch", "name-only"])
    "pr merge" => {
      if ["merge", "squash", "rebase"].filter(active).length() > 1 {
        usage("only one of --merge, --rebase, or --squash can be enabled")
      }
      exclusive(["auto", "delete-branch"])
      conflicts("disable-auto", [
        "auto", "delete-branch", "merge", "squash", "rebase", "match-head-commit",
        "subject", "body", "body-file",
      ])
    }
    "pr review" => {
      let events = ["approve", "request-changes", "comment"]
      exclusive(events)
      if !events.any(active) {
        usage(
          "--approve, --request-changes, or --comment required when not running interactively",
        )
      }
    }
    "project copy" => need("title")
    "project field-create" => {
      need("name")
      need("data-type")
    }
    "project item-add" => need("url")
    "project item-archive" | "project item-delete" | "project field-delete" =>
      need("id")
    "project item-edit" => require_if("value", "field")
    "release create" | "release edit" => {
      exclusive(["notes", "notes-file"])
      conflicts("notes-from-tag", [
        "notes", "notes-file", "generate-notes", "notes-start-tag",
      ])
    }
    "ruleset check" => exclusive(["branch", "default"])
    "run view" => exclusive(["log", "log-failed", "json"])
    "skill install" => exclusive(["all", "skill"])
    "workflow view" => exclusive(["yaml", "web"])
    "workflow run" => conflicts("json", ["field", "raw-field"])
    _ => ()
  }
  if self.command is (Variable | Secret) {
    exclusive(["user", "env", "org"])
    conflicts("env-file", ["name", "body"])
    require_if("visibility", "org")
    require_if("no-repos-selected", "org")
    exclusive(["no-repos-selected", "repos"])
  }
  if self.command is Project ||
    self.path
    is ("release verify" | "release verify-asset" | "attestation verify") {
    require_if("template", "format")
    require_if("jq", "format")
    exclusive(["template", "jq"])
  }
}
