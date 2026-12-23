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
  #|  moonbit-community/tty, erzhuzi259/moontuf, moonbitstack/moonzip
  #|  moonbitstack/mooncred, moonbitstack/moonrpc, moonbitstack/moonhttp, moonbitstack/moonnum
  #|Shell completion templates — Apache-2.0
  #|Copyright The Cobra Authors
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
    "telemetry" =>
      Some(
        "This MoonBit client does not send usage telemetry. For the GitHub CLI telemetry policy, see https://cli.github.com/telemetry\n",
      )
    "reference" => Some(reference_help())
    _ => documentation(name)
  }
}

///|
const MORE =
  #|  Use `gh <command> <subcommand> --help` for more information about a command.
  #|  Read the manual at https://cli.github.com/manual
  #|  Learn about exit codes using `gh help exit-codes`
  #|  Learn about accessibility experiences using `gh help accessibility`

///|
let root_flags : Array[OptionSpec] = [
  help_option,
  option("version", "Show gh version"),
]

///|
fn root_help(aliases : Map[String, String]) -> String {
  let core = []
  let actions = []
  let additional = []
  for name, entry in commands {
    guard manual(name) is Some(page) else { continue }
    let line = (name + ":").pad_end(15, ' ') + page.summary
    match entry.1 {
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
  option_help(root_flags) +
  section(
    "EXAMPLES", "$ gh issue create\n$ gh repo clone cli/cli\n$ gh pr checkout 321",
  ) +
  learn_more()
}
