///|
fn discussion_command(cmd : String) -> @arg.Command {
  let category = @arg.OptionArg("category", short='c')
  let edit = [..body_options, category, @arg.OptionArg("title", short='t')]
  let number = [@arg.PositionArg("number", num_args=@arg.ValueRange::single())]
  @arg.Command(
    cmd,
    about="Work with discussions",
    arg_required_else_help=true,
    subcommands=[
      @arg.Command(
        "list",
        about="List discussions",
        options=[
          ..output_options,
          limit_option,
          category,
          @arg.OptionArg("after"),
          @arg.OptionArg("state", short='s'),
          @arg.OptionArg("author", short='A'),
        ],
        flags=[@arg.FlagArg("answered")],
      ),
      @arg.Command(
        "view",
        about="View a discussion",
        positionals=number,
        options=[..output_options, limit_option],
        flags=[@arg.FlagArg("comments", short='c')],
      ),
      @arg.Command("create", about="Create a discussion", options=edit),
      @arg.Command(
        "edit",
        about="Update a discussion",
        positionals=number,
        options=edit,
      ),
      @arg.Command(
        "comment",
        about="Reply to a discussion",
        positionals=number,
        options=body_options,
      ),
    ],
  )
}

///|
fn label_command(cmd : String) -> @arg.Command {
  let label = [@arg.PositionArg("label", num_args=@arg.ValueRange::single())]
  let options = [
    @arg.OptionArg("color", short='c'),
    @arg.OptionArg("description", short='d'),
  ]
  @arg.Command(cmd, about="Manage labels", arg_required_else_help=true, subcommands=[
    @arg.Command(
      "clone",
      about="Copy labels from a source repository",
      positionals=[
        @arg.PositionArg("source", num_args=@arg.ValueRange::single()),
      ],
      flags=[@arg.FlagArg("force", short='f')],
    ),
    @arg.Command(
      "list",
      about="List labels",
      options=[
        ..output_options,
        limit_option,
        @arg.OptionArg("search", short='S'),
      ],
    ),
    @arg.Command(
      "create",
      about="Create a label",
      positionals=label,
      options~,
      flags=[@arg.FlagArg("force", short='f')],
    ),
    @arg.Command(
      "edit",
      about="Update a label",
      positionals=label,
      options=[..options, @arg.OptionArg("name", short='n')],
    ),
    @arg.Command("delete", about="Delete a label", positionals=label, flags=[
      @arg.FlagArg("yes", required=true),
    ]),
  ])
}

///|
fn status_command(cmd : String) -> @arg.Command {
  @arg.Command(cmd, about="Show assigned work, review requests and mentions", options=[
    @arg.OptionArg("org", short='o'),
    @arg.OptionArg("exclude", short='e', action=Append),
  ])
}

///|
fn org_command(cmd : String) -> @arg.Command {
  @arg.Command(cmd, about="List memberships", arg_required_else_help=true, subcommands=[
    @arg.Command("list", options=[limit_option], about="List organizations"),
  ])
}
