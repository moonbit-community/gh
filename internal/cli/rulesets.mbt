///|
fn ruleset_command(cmd : String) -> @arg.Command {
  let org = @arg.OptionArg("org", short='o')
  @arg.Command(
    cmd,
    about="Inspect repository rules",
    arg_required_else_help=true,
    subcommands=[
      @arg.Command("list", about="List rulesets", options=[org, limit_option]),
      @arg.Command(
        "view",
        about="Inspect a ruleset",
        options=[org],
        positionals=id_arg,
      ),
      @arg.Command(
        "check",
        about="Show branch rules",
        flags=[@arg.FlagArg("default")],
        positionals=[@arg.PositionArg("branch", conflicts_with=["default"])],
      ),
    ],
  )
}
