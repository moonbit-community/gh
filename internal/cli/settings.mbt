///|
fn config_command(cmd : String) -> @arg.Command {
  let key = @arg.PositionArg(
    "key",
    about="Configuration key",
    num_args=@arg.ValueRange::single(),
  )
  let host = [@arg.OptionArg("host", short='h')]
  @arg.Command(
    cmd,
    about="Read and update gh settings",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(about="Show settings", options=host),
      @arg.Command("clear-cache", about="Clear the MoonBit client's HTTP cache"),
      @arg.Command(
        "get",
        about="Read one setting",
        positionals=[key],
        options=host,
      ),
      @arg.Command(
        "set",
        about="Change one setting",
        positionals=[
          key,
          @arg.PositionArg("value", num_args=@arg.ValueRange::single()),
        ],
        options=host,
      ),
    ],
  )
}

///|
fn alias_command(cmd : String) -> @arg.Command {
  let name = @arg.PositionArg("name", num_args=@arg.ValueRange::single())
  @arg.Command(
    cmd,
    about="Manage command shortcuts",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(about="List aliases"),
      @arg.Command(
        "import",
        about="Import aliases from YAML or stdin",
        positionals=[
          @arg.PositionArg("file", num_args=@arg.ValueRange::single()),
        ],
        flags=[@arg.FlagArg("clobber")],
      ),
      @arg.Command(
        "delete",
        about="Delete an alias",
        positionals=[@arg.PositionArg("name", conflicts_with=["all"])],
        flags=[@arg.FlagArg("all")],
      ),
      @arg.Command(
        "set",
        about="Set a gh command alias or an explicit shell command",
        positionals=[
          name,
          @arg.PositionArg("expansion", num_args=@arg.ValueRange::single()),
        ],
        flags=[@arg.FlagArg("clobber"), @arg.FlagArg("shell", short='s')],
      ),
    ],
  )
}
