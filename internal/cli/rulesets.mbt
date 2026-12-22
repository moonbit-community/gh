///|
fn ruleset_command(cmd : String) -> @arg.Command {
  let org = @arg.OptionArg("org", short='o')
  @arg.Command(
    cmd,
    about="Inspect repository rules",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(about="List rulesets", options=[org, limit_option], flags=[
        @arg.FlagArg("parents", short='p'),
        web_flag,
      ]),
      @arg.Command(
        "view",
        about="Inspect a ruleset",
        options=[org],
        positionals=id_arg,
        flags=[@arg.FlagArg("parents", short='p'), web_flag],
      ),
      @arg.Command(
        "check",
        about="Show branch rules",
        flags=[web_flag, @arg.FlagArg("default")],
        positionals=[@arg.PositionArg("branch", conflicts_with=["default"])],
      ),
    ],
  )
}
