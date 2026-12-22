///|
let body_options : Array[@arg.OptionArg] = [
  @arg.OptionArg(
    "body",
    short='b',
    conflicts_with=["body-file"],
    about="Body text",
  ),
  @arg.OptionArg(
    "body-file",
    short='F',
    about="Read body from a file or - for stdin",
  ),
]

///|
let web_flag : @arg.FlagArg = @arg.FlagArg(
  "web",
  short='w',
  about="Open in a browser",
)

///|
let id_arg : Array[@arg.PositionArg] = [
  @arg.PositionArg("id", num_args=@arg.ValueRange::single()),
]

///|
let output_options : Array[@arg.OptionArg] = [
  @arg.OptionArg(
    "json",
    about="Output a comma-separated selection of JSON fields",
  ),
  @arg.OptionArg(
    "jq",
    short='q',
    requires=["json"],
    about="Filter the selected fields with jq",
  ),
  @arg.OptionArg(
    "template",
    short='t',
    requires=["json"],
    conflicts_with=["jq"],
    about="Format selected JSON fields",
  ),
]

///|
let limit_option : @arg.OptionArg = @arg.OptionArg(
  "limit",
  short='L',
  about="Maximum number of results (default 30)",
)

///|
/// Both spellings share the same option declarations, including help and conflicts.
fn list_commands(
  about~ : String,
  flags~ : Array[@arg.FlagArg] = [],
  options~ : Array[@arg.OptionArg] = [],
  positionals~ : Array[@arg.PositionArg] = [],
) -> Array[@arg.Command] {
  [
    for verb in ["list", "ls"] => {
      @arg.Command(
        verb,
        about~,
        options~,
        flags~,
        positionals~,
        hidden=verb == "ls",
      )
    }
  ]
}
