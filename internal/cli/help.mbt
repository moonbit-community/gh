///|
const LICENSES =
  #|cli/gh — Apache-2.0
  #|
  #|This build uses the following MoonBit modules under Apache-2.0
  #|  moonbitlang/core, moonbitlang/async, moonbitlang/x, moonbitlang/regexp
  #|  gaato/mttp, gaato/mttp_core, gaato/brotli, gaato/codec, gaato/codec_bytes
  #|  gaato/deflate, gaato/zstd, gaato/snappy, moonbit-community/moonjq, sjq497/shellwords
  #|  moonbitstack/mooncrypt, moonbitstack/moonbase, moonbitstack/moondate
  #|  moonbitstack/moonseed, moonbitstack/moonmime, moonbitstack/moonucd, moonrockz/sigstore
  #|
  #|moonbit-community/yaml — MIT
  #|Copyright 2025-2025 International Digital Economy Academy.
  #|justjavac/glob — MIT
  #|Copyright (c) 2024 justjavac
  #|GitHub CLI documentation — MIT
  #|Copyright (c) 2019 GitHub Inc.
  #|See LICENSE, LICENSE.yaml.txt, LICENSE.glob.txt, LICENSE.gh.txt and NOTICE.regexp.txt.

///|
fn topic(name : String) -> String? {
  match name {
    "mintty" => Some(MINTTY + "\n")
    "accessibility" =>
      Some(
        "Use --json for structured output and --jq to select fields. Set GH_EDITOR to use an accessible editor for issue and pull request text.\n",
      )
    "telemetry" =>
      Some(
        "This MoonBit client does not send usage telemetry. For the GitHub CLI telemetry policy, see https://cli.github.com/telemetry\n",
      )
    "reference" => {
      let pages = ["\n# gh reference"]
      for name, entry in commands {
        if entry.2 is Hidden {
          continue
        }
        let description = command_manual(name).unwrap_or(
          (entry.1)(name).render_help(),
        )
        pages.push("## gh " + name + "\n\n" + description.trim_end().to_owned())
      }
      Some(pages.join("\n\n") + "\n")
    }
    "exit-codes" => Some(EXIT_CODES + "\n")
    "environment" => Some(ENVIRONMENT + "\n")
    "formatting" =>
      Some(FORMATTING + "\n" + section("EXAMPLES", FORMAT_EXAMPLES + "\n"))
    "actions" =>
      Some(
        ACTIONS +
        "\n\n\n\nUSAGE\n  gh actions [flags]\n\n" +
        inherited(false) +
        learn_more(),
      )
    _ => None
  }
}

///|
fn completion(shell : String) -> String raise {
  let commands = [..commands.keys().collect(), "help"].join(" ")
  match shell {
    "bash" => "complete -W '\{commands}' gh\n"
    "zsh" => "#compdef gh\n_arguments '1:command:(\{commands})'\n"
    "fish" => "complete -c gh -n '__fish_use_subcommand' -a '\{commands}'\n"
    "powershell" =>
      "Register-ArgumentCompleter -Native -CommandName gh -ScriptBlock { param($wordToComplete) '\{commands}'.Split(' ') | Where-Object { $_ -like \"$wordToComplete*\" } }\n"
    _ => raise Failure("expected bash, zsh, fish or powershell")
  }
}

///|
fn root_help(aliases : Map[String, String]) -> String {
  let core = []
  let actions = []
  let additional = []
  for name, entry in commands {
    let line = (name + ":").pad_end(15, ' ') + entry.3
    match entry.2 {
      Core => core.push(line)
      Actions => actions.push(line)
      Additional => additional.push(line)
      Hidden => ()
    }
  }
  let shortcuts = [
    for key, expansion in aliases => {
      (key + ":").pad_end(15, ' ') + "Alias for \"" + expansion + "\""
    }
  ]
  let topics = [
    "accessibility: Learn about GitHub CLI's accessibility experiences", "actions:       Learn about working with GitHub Actions",
    "environment:   Environment variables that can be used with gh", "exit-codes:    Exit codes used by gh",
    "formatting:    Formatting options for JSON data exported from gh", "mintty:        Information about using gh with MinTTY",
    "reference:     A comprehensive reference of all gh commands", "telemetry:     Information about telemetry in gh",
  ]
  "Work seamlessly with GitHub from the command line." +
  section("USAGE", "gh <command> <subcommand> [flags]") +
  section("CORE COMMANDS", core.join("\n")) +
  section("GITHUB ACTIONS COMMANDS", actions.join("\n")) +
  (if shortcuts.is_empty() {
    ""
  } else {
    section("ALIAS COMMANDS", shortcuts.join("\n"))
  }) +
  section("ADDITIONAL COMMANDS", additional.join("\n")) +
  section("HELP TOPICS", topics.join("\n")) +
  "\n\nFLAGS\n" +
  option_help([
    option("help", "Show help for command"),
    option("version", "Show gh version"),
  ]) +
  section(
    "EXAMPLES", "$ gh issue create\n$ gh repo clone cli/cli\n$ gh pr checkout 321",
  ) +
  learn_more()
}
