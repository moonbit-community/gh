///|
fn codespace_command(name : String) -> @arg.Command {
  let select = [
    @arg.OptionArg("codespace", short='c', about="Codespace name"),
    @arg.OptionArg("repo-owner"),
  ]
  let scope = [
    @arg.OptionArg("org", short='o'),
    @arg.OptionArg("user", short='u', requires=["org"]),
  ]
  let edit = [
    @arg.OptionArg("display-name", short='d'),
    @arg.OptionArg("machine", short='m'),
  ]
  let ports = [@arg.PositionArg("ports", num_args=@arg.ValueRange(lower=1))]
  @arg.Command(
    name,
    about="Connect to and manage codespaces",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(
        about="List codespaces",
        options=[..scope, limit_option, ..output_options],
        flags=[web_flag],
      ),
      @arg.Command(
        "view",
        about="View a codespace",
        options=[..select, ..output_options],
      ),
      @arg.Command("code", about="Open in VS Code", options=select, flags=[
        web_flag,
        @arg.FlagArg("insiders"),
      ]),
      @arg.Command(
        "create",
        about="Create a codespace",
        options=[
          ..edit,
          @arg.OptionArg("branch", short='b'),
          @arg.OptionArg("devcontainer-path"),
          @arg.OptionArg("idle-timeout"),
          @arg.OptionArg("location", short='l'),
          @arg.OptionArg("retention-period"),
        ],
        flags=[
          web_flag,
          @arg.FlagArg("default-permissions"),
          @arg.FlagArg("status", short='s'),
        ],
      ),
      @arg.Command(
        "edit",
        about="Change the display name or machine",
        options=[..select, ..edit],
      ),
      @arg.Command(
        "stop",
        about="Stop a codespace",
        options=[..select, ..scope],
      ),
      @arg.Command(
        "delete",
        about="Delete codespaces",
        options=[
          ..select,
          ..scope,
          @arg.OptionArg("days", conflicts_with=["codespace", "all"]),
        ],
        flags=[
          @arg.FlagArg("force", short='f'),
          @arg.FlagArg("all", conflicts_with=["codespace"]),
        ],
      ),
      @arg.Command(
        "cp",
        about="Copy files using SCP (relay unavailable on Wasm)",
        options=[..select, @arg.OptionArg("profile", short='p')],
        flags=[
          @arg.FlagArg("expand", short='e'),
          @arg.FlagArg("recursive", short='r'),
        ],
        positionals=[
          @arg.PositionArg("args", num_args=@arg.ValueRange(lower=2)),
        ],
      ),
      @arg.Command(
        "ssh",
        about="Connect via SSH (relay unavailable on Wasm)",
        options=[
          ..select,
          @arg.OptionArg("profile"),
          @arg.OptionArg("debug-file"),
          @arg.OptionArg("server-port"),
        ],
        flags=[@arg.FlagArg("debug", short='d'), @arg.FlagArg("config")],
        positionals=extra_args,
      ),
      @arg.Command(
        "jupyter",
        about="Open a Jupyter notebook (relay unavailable on Wasm)",
        options=select,
      ),
      @arg.Command(
        "logs",
        about="Read creation logs (relay unavailable on Wasm)",
        options=select,
        flags=[@arg.FlagArg("follow", short='f')],
      ),
      @arg.Command(
        "rebuild",
        about="Rebuild the dev container (relay unavailable on Wasm)",
        options=select,
        flags=[@arg.FlagArg("full")],
      ),
      @arg.Command(
        "ports",
        about="List forwarded ports",
        options=[..select, ..output_options],
        subcommands=[
          @arg.Command(
            "forward",
            about="Forward remote:local port pairs (relay unavailable on Wasm)",
            options=select,
            positionals=ports,
            flags=[@arg.FlagArg("all-interfaces")],
          ),
          @arg.Command(
            "visibility",
            about="Set port:public, port:private or port:org",
            options=select,
            positionals=ports,
          ),
        ],
      ),
    ],
  )
}
