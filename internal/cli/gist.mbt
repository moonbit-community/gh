///|
fn gist_command(cmd : String) -> @arg.Command {
  let filename = @arg.OptionArg("filename", short='f')
  let desc = @arg.OptionArg("desc", short='d')
  @arg.Command(
    cmd,
    about="Manage gists",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(
        about="List gists",
        options=[@arg.OptionArg("filter"), @arg.OptionArg("limit", short='L')],
        flags=[
          @arg.FlagArg("include-content", requires=["filter"]),
          @arg.FlagArg("public", conflicts_with=["secret"]),
          @arg.FlagArg("secret"),
        ],
      ),
      @arg.Command(
        "view",
        about="Read a gist",
        options=[filename],
        flags=[
          @arg.FlagArg("allow-escape-sequences"),
          web_flag,
          @arg.FlagArg("files"),
          @arg.FlagArg("raw", short='r'),
        ],
        positionals=id_arg,
      ),
      @arg.Command(
        "create",
        about="Create a gist from files or stdin",
        options=[filename, desc],
        flags=[web_flag, @arg.FlagArg("public", short='p')],
        positionals=[
          @arg.PositionArg("files", num_args=@arg.ValueRange(lower=1)),
        ],
      ),
      @arg.Command(
        "edit",
        about="Change a gist",
        options=[
          filename,
          desc,
          @arg.OptionArg("add"),
          @arg.OptionArg("remove"),
        ],
        positionals=[..id_arg, @arg.PositionArg("file")],
      ),
      @arg.Command(
        "rename",
        about="Rename a file in a gist",
        positionals=[
          ..id_arg,
          @arg.PositionArg("old", num_args=@arg.ValueRange::single()),
          @arg.PositionArg("new", num_args=@arg.ValueRange::single()),
        ],
      ),
      @arg.Command("delete", about="Delete a gist", positionals=id_arg, flags=[
        @arg.FlagArg("yes", required=true),
      ]),
      @arg.Command(
        "clone",
        about="Clone a gist",
        positionals=[..id_arg, @arg.PositionArg("directory")],
      ),
    ],
  )
}
