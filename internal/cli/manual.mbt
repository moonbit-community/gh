///|
/// Long-form command manuals share switch names and value types with argparse.
priv struct OptionSpec {
  name : String
  short : Char?
  value : String?
  about : String
  repeat : Bool
}

///|
fn option(
  name : String,
  about : String,
  short? : Char,
  value? : String,
  repeat~ : Bool = false,
) -> OptionSpec {
  { name, short, value, about, repeat, }
}

///|
fn arguments(
  spec : Array[OptionSpec],
  json~ : Bool = false,
) -> (Array[@arg.FlagArg], Array[@arg.OptionArg]) {
  let flags = []
  let options = []
  for opt in spec {
    let { name, short, about, .. } = opt
    if opt.value is None {
      flags.push(@arg.FlagArg(name, short?, about~))
    } else {
      let requires = if json && name is ("jq" | "template") {
        ["json"]
      } else {
        []
      }
      let conflicts = if json && name == "template" { ["jq"] } else { [] }
      options.push(
        @arg.OptionArg(
          name,
          short?,
          about~,
          requires~,
          conflicts_with=conflicts,
          action=if opt.repeat { Append } else { Set },
        ),
      )
    }
  }
  (flags, options)
}

///|
fn option_help(spec : Array[OptionSpec]) -> String {
  let prefixed = spec.any(o => o.short is Some(_))
  let names = [
    for opt in spec => {
      let prefix = if opt.short is Some(c) {
        "-\{c}, "
      } else if prefixed {
        "    "
      } else {
        ""
      }
      let value = if opt.value is Some(t) { " " + t } else { "" }
      prefix + "--" + opt.name + value
    }
  ]
  let width = names.fold(init=0, (w, s) => w.max(s.length())) + 3
  [
    for i, name in names => "  " + name.pad_end(width, ' ') + spec[i].about
  ].join("\n")
}

///|
fn inherited(repo : Bool) -> String {
  let flags = [option("help", "Show help for command")]
  if repo {
    flags.push(repo_option)
  }
  "INHERITED FLAGS\n" + option_help(flags)
}

///|
let repo_option : OptionSpec = option(
  "repo",
  "Select another repository using the [HOST/]OWNER/REPO format",
  short='R',
  value="[HOST/]OWNER/REPO",
)

///|
fn learn_more() -> String {
  "\n\nLEARN MORE\n" + MORE + "\n\n"
}

///|
fn section(name : String, text : String) -> String {
  "\n\n" + name + "\n  " + text.replace_all(old="\n", new="\n  ")
}

///|
fn command_manual(path : String) -> String? {
  if path == "api" {
    return Some(
      API_INTRO +
      section("USAGE", "gh api <endpoint> [flags]") +
      "\n\nFLAGS\n" +
      option_help(api_options) +
      "\n\n" +
      inherited(false) +
      section("EXAMPLES", API_EXAMPLES) +
      section("ENVIRONMENT VARIABLES", API_ENVIRONMENT_VARIABLES) +
      learn_more(),
    )
  }
  if path is ("pr list" | "pr ls" | "issue list" | "issue ls") {
    let pr = path.has_prefix("pr ")
    let (group, intro, examples, fields) = if pr {
      ("pr", PR_LIST_INTRO, PR_LIST_EXAMPLES, PR_LIST_JSON_FIELDS)
    } else {
      ("issue", ISSUE_LIST_INTRO, ISSUE_LIST_EXAMPLES, ISSUE_LIST_JSON_FIELDS)
    }
    return Some(
      intro +
      section("USAGE", "gh " + group + " list [flags]") +
      section("ALIASES", "gh " + group + " ls") +
      "\n\nFLAGS\n" +
      option_help(ticket_options(pr)) +
      "\n\n" +
      inherited(true) +
      section("JSON FIELDS", fields) +
      section("EXAMPLES", examples) +
      learn_more(),
    )
  }
  if path is ("repo" | "issue") {
    let issue = path == "issue"
    let (intro, examples, arguments, summary) = if issue {
      (ISSUE_INTRO, ISSUE_EXAMPLES, ISSUE_ARGUMENTS, issue_commands)
    } else {
      (REPO_INTRO, REPO_EXAMPLES, REPO_ARGUMENTS, repo_commands)
    }
    let general = []
    let targeted = []
    for name, about in summary {
      let list = if name is ("list" | "create" | "status") {
        general
      } else {
        targeted
      }
      list.push((name + ":").pad_end(15, ' ') + about)
    }
    let flags = if issue {
      "\n\nFLAGS\n" + option_help([repo_option])
    } else {
      ""
    }
    return Some(
      intro +
      section("USAGE", "gh " + path + " <command> [flags]") +
      section("GENERAL COMMANDS", general.join("\n")) +
      section("TARGETED COMMANDS", targeted.join("\n")) +
      flags +
      "\n\n" +
      inherited(false) +
      section("ARGUMENTS", arguments) +
      section("EXAMPLES", examples) +
      learn_more(),
    )
  }
  None
}

///|
let issue_commands : Map[String, String] = {
  "create": "Create a new issue",
  "list": "List issues in a repository",
  "status": "Show status of relevant issues",
  "close": "Close issue",
  "comment": "Add a comment to an issue",
  "delete": "Delete issue",
  "develop": "Manage linked branches for an issue",
  "edit": "Edit issues",
  "lock": "Lock issue conversation",
  "pin": "Pin an issue",
  "reopen": "Reopen issue",
  "transfer": "Transfer issue to another repository",
  "unlock": "Unlock issue conversation",
  "unpin": "Unpin an issue",
  "view": "View an issue",
}

///|
let repo_commands : Map[String, String] = {
  "create": "Create a new repository",
  "list": "List repositories owned by user or organization",
  "archive": "Archive a repository",
  "autolink": "Manage autolink references",
  "clone": "Clone a repository locally",
  "delete": "Delete a repository",
  "deploy-key": "Manage deploy keys in a repository",
  "edit": "Edit repository settings",
  "fork": "Create a fork of a repository",
  "gitignore": "List and view available repository gitignore templates",
  "license": "Explore repository licenses",
  "read-dir": "List a directory in a repository (preview)",
  "read-file": "Read a file from a repository (preview)",
  "rename": "Rename a repository",
  "set-default": "Configure default repository for this directory",
  "sync": "Sync a repository",
  "unarchive": "Unarchive a repository",
  "view": "View a repository",
}
