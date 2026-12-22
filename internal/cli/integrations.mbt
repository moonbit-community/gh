///|
let extra_args : Array[@arg.PositionArg] = [
  @arg.PositionArg("args", num_args=@arg.ValueRange(lower=0)),
]

///|
fn agent_command(name : String) -> @arg.Command {
  let follow = @arg.FlagArg("follow")
  @arg.Command(
    name,
    about="Work with agent tasks",
    arg_required_else_help=true,
    subcommands=[
      @arg.Command(
        "list",
        about="List recent agent tasks",
        options=[limit_option, ..output_options],
        flags=[web_flag],
      ),
      @arg.Command(
        "create",
        about="Submit a task to Copilot",
        options=[
          @arg.OptionArg("base", short='b'),
          @arg.OptionArg("custom-agent", short='a'),
          @arg.OptionArg("from-file", short='F', conflicts_with=["prompt"]),
        ],
        flags=[follow],
        positionals=[@arg.PositionArg("prompt")],
      ),
      @arg.Command(
        "view",
        about="Show an agent session or pull request",
        options=output_options,
        flags=[web_flag, follow, @arg.FlagArg("log")],
        positionals=[@arg.PositionArg("session")],
      ),
    ],
  )
}

///|
fn attestation_command(name : String) -> @arg.Command {
  let hostname = @arg.OptionArg("hostname")
  let options = [
    hostname,
    limit_option,
    @arg.OptionArg("owner", short='o'),
    @arg.OptionArg("digest-alg", short='d'),
    @arg.OptionArg("predicate-type"),
  ]
  let file = [@arg.PositionArg("file", num_args=@arg.ValueRange::single())]
  @arg.Command(
    name,
    about="Work with artifact attestations",
    arg_required_else_help=true,
    subcommands=[
      @arg.Command(
        "download",
        about="Download attestations as JSON lines",
        positionals=file,
        options~,
      ),
      @arg.Command(
        "trusted-root",
        about="Output the bundled Sigstore trusted roots",
        options=[
          hostname,
          @arg.OptionArg("tuf-root"),
          @arg.OptionArg("tuf-url"),
        ],
        flags=[@arg.FlagArg("verify-only")],
      ),
      @arg.Command(
        "verify",
        about="Check an artifact against a signed attestation",
        positionals=file,
        options=[
          ..options,
          @arg.OptionArg("bundle", short='b'),
          @arg.OptionArg("cert-identity"),
          @arg.OptionArg("cert-identity-regex", short='i'),
          @arg.OptionArg("cert-oidc-issuer"),
          @arg.OptionArg("custom-trusted-root"),
          @arg.OptionArg("format"),
          @arg.OptionArg("jq", short='q', requires=["format"]),
          @arg.OptionArg("template", short='t', requires=["format"], conflicts_with=[
            "jq",
          ]),
          @arg.OptionArg("signer-digest"),
          @arg.OptionArg("signer-repo"),
          @arg.OptionArg("signer-workflow"),
          @arg.OptionArg("source-digest"),
          @arg.OptionArg("source-ref"),
        ],
        flags=[
          @arg.FlagArg("bundle-from-oci", conflicts_with=["bundle"]),
          @arg.FlagArg("deny-self-hosted-runners"),
          @arg.FlagArg("no-public-good"),
        ],
      ),
    ],
  )
}

///|
fn preview_command(name : String) -> @arg.Command {
  @arg.Command(
    name,
    about="Execute previews for gh features",
    arg_required_else_help=true,
    subcommands=[
      @arg.Command("prompter", about="Preview a prompt", positionals=[
        @arg.PositionArg("prompt"),
      ]),
    ],
  )
}

///|
fn copilot_command(name : String) -> @arg.Command {
  @arg.Command(
    name,
    about="Run an installed GitHub Copilot CLI",
    flags=[@arg.FlagArg("remove", conflicts_with=["args"])],
    positionals=extra_args,
  )
}
