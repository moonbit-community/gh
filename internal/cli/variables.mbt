///|
fn variable_command(noun : String) -> @arg.Command {
  let secret = noun == "secret"
  let scope = [
    @arg.OptionArg("env", short='e', conflicts_with=["org"]),
    @arg.OptionArg("org", short='o'),
  ]
  if secret {
    scope.push(@arg.OptionArg("app", short='a', about="actions or dependabot"))
  }
  let name = [@arg.PositionArg("name", num_args=@arg.ValueRange::single())]
  let commands = [
    @arg.Command(
      "list",
      about="List names and metadata",
      options=[..scope, ..output_options],
    ),
    @arg.Command(
      "delete",
      about="Delete by name",
      options=scope,
      positionals=name,
    ),
  ]
  if !secret {
    commands.push(
      @arg.Command(
        "get",
        about="Get a variable",
        options=[..scope, ..output_options],
        positionals=name,
      ),
    )
  }
  commands.push(
    @arg.Command(
      "set",
      about="Set a value from stdin or --body",
      options=[
        ..scope,
        @arg.OptionArg("body", short='b'),
        @arg.OptionArg("visibility", short='v', requires=["org"]),
      ],
      positionals=name,
      flags=if secret {
        [@arg.FlagArg("no-store", about="Print only the encrypted value")]
      } else {
        []
      },
    ),
  )

  @arg.Command(
    noun,
    about="Manage Actions " + noun + "s",
    arg_required_else_help=true,
    subcommands=commands,
  )
}
