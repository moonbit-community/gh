///|
const LICENSES =
  #|cli/gh — Apache-2.0
  #|
  #|This build uses the following MoonBit modules under Apache-2.0
  #|  moonbitlang/core, moonbitlang/async, moonbitlang/x
  #|  gaato/mttp, gaato/mttp_core, gaato/brotli, gaato/codec, gaato/codec_bytes
  #|  gaato/deflate, gaato/zstd, gaato/snappy, moonbit-community/moonjq, sjq497/shellwords
  #|  moonbitstack/mooncrypt, moonbitstack/moonbase, moonbitstack/moondate
  #|  moonbitstack/moonseed, moonrockz/sigstore
  #|
  #|moonbit-community/yaml — MIT
  #|Copyright 2025-2025 International Digital Economy Academy.
  #|justjavac/glob — MIT
  #|Copyright (c) 2024 justjavac
  #|See LICENSE, LICENSE.yaml.txt and LICENSE.glob.txt in the source package.

///|
fn topic(name : String) -> String? {
  match name {
    "actions" =>
      Some(
        "GitHub Actions\n\n  gh run list           List recent workflow runs\n  gh run watch ID       Watch a workflow run\n  gh workflow list      List workflows\n  gh workflow run FILE  Trigger a workflow\n  gh cache list         List Actions caches",
      )
    "environment" =>
      Some(
        "GH_REPO selects [HOST/]OWNER/REPO. GH_HOST selects the default host.\nUse GH_TOKEN or GITHUB_TOKEN for GitHub.com, GH_ENTERPRISE_TOKEN or GITHUB_ENTERPRISE_TOKEN for enterprise servers.\nGH_CONFIG_DIR overrides the gh configuration directory.",
      )
    "exit-codes" =>
      Some(
        "0  Success\n1  Command or API error\n2  Cancelled\n4  Authentication required\n8  Pull request checks pending",
      )
    "formatting" =>
      Some(
        "Select fields with --json number,title and filter with --jq '.[].title'.\nUse gh api --jq '.login' to filter raw API responses.",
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
