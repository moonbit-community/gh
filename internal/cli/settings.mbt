///|
fn config_command(cmd : String) -> @arg.Command {
  let key = @arg.PositionArg(
    "key",
    about="git_protocol",
    num_args=@arg.ValueRange::single(),
  )
  let host = [@arg.OptionArg("host")]
  @arg.Command(
    cmd,
    about="Read and update gh settings",
    arg_required_else_help=true,
    subcommands=[
      @arg.Command("list", about="Show settings", options=host),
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
      @arg.Command("list", about="List aliases"),
      @arg.Command(
        "import",
        about="Import aliases from YAML or stdin",
        positionals=[
          @arg.PositionArg("file", num_args=@arg.ValueRange::single()),
        ],
        flags=[@arg.FlagArg("clobber")],
      ),
      @arg.Command("delete", about="Delete an alias", positionals=[name]),
      @arg.Command(
        "set",
        about="Set a gh command alias",
        positionals=[
          name,
          @arg.PositionArg("expansion", num_args=@arg.ValueRange::single()),
        ],
        flags=[@arg.FlagArg("clobber")],
      ),
    ],
  )
}
