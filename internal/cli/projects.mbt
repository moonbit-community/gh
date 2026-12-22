///|
fn project_command(cmd : String) -> @arg.Command {
  let options = [
    @arg.OptionArg("owner"),
    @arg.OptionArg("format"),
    @arg.OptionArg("jq", short='q', requires=["format"]),
    @arg.OptionArg("template", short='t', requires=["format"], conflicts_with=[
      "jq",
    ]),
  ]
  let title = @arg.OptionArg("title")
  let number = [@arg.PositionArg("number", num_args=@arg.ValueRange::single())]
  @arg.Command(
    cmd,
    about="Work with GitHub Projects",
    arg_required_else_help=true,
    subcommands=[
      ..project_changes(options, number),
      ..list_commands(
        about="List projects",
        options=[..options, limit_option],
        flags=[web_flag, @arg.FlagArg("closed")],
      ),
      @arg.Command(
        "view",
        about="Read a project",
        positionals=number,
        options~,
        flags=[web_flag],
      ),
      @arg.Command(
        "item-list",
        about="List project items",
        positionals=number,
        options=[
          @arg.OptionArg("field", action=Append),
          @arg.OptionArg("field-id", action=Append),
          @arg.OptionArg("query"),
          ..options,
          limit_option,
        ],
      ),
      @arg.Command(
        "field-list",
        about="List project fields",
        positionals=number,
        options=[..options, limit_option],
      ),
      @arg.Command(
        "create",
        about="Create a project",
        options=[..options, title],
      ),
      @arg.Command(
        "close",
        about="Close a project",
        positionals=number,
        options~,
        flags=[@arg.FlagArg("undo")],
      ),
      @arg.Command(
        "edit",
        about="Update a project",
        positionals=number,
        options=[
          ..options,
          title,
          @arg.OptionArg("description", short='d'),
          @arg.OptionArg("readme"),
          @arg.OptionArg("visibility"),
        ],
      ),
      @arg.Command(
        "item-add",
        about="Add an issue or PR",
        positionals=number,
        options=[..options, @arg.OptionArg("url", required=true)],
      ),
      @arg.Command(
        "item-create",
        about="Add a draft issue",
        positionals=number,
        options=[..options, title, @arg.OptionArg("body")],
      ),
    ],
  )
}

///|
fn project_changes(
  options : Array[@arg.OptionArg],
  number : Array[@arg.PositionArg],
) -> Array[@arg.Command] {
  let id = @arg.OptionArg("id", required=true)
  let undo = [@arg.FlagArg("undo")]
  [
    @arg.Command(
      "copy",
      about="Copy a project",
      positionals=number,
      options=[
        ..options,
        @arg.OptionArg("source-owner"),
        @arg.OptionArg("target-owner"),
        @arg.OptionArg("title", required=true),
      ],
      flags=[@arg.FlagArg("drafts")],
    ),
    @arg.Command(
      "delete",
      about="Delete a project",
      positionals=number,
      options~,
    ),
    @arg.Command(
      "field-create",
      about="Add a project field",
      positionals=number,
      options=[
        ..options,
        @arg.OptionArg("name", required=true),
        @arg.OptionArg("data-type", required=true),
        @arg.OptionArg("single-select-options", action=Append),
      ],
    ),
    @arg.Command(
      "field-delete",
      about="Delete a field",
      options=[..options, id],
    ),
    @arg.Command(
      "item-archive",
      about="Archive an item",
      positionals=number,
      options=[..options, id],
      flags=undo,
    ),
    @arg.Command(
      "item-delete",
      about="Remove an item",
      positionals=number,
      options=[..options, id],
    ),
    @arg.Command(
      "mark-template",
      about="Mark a project as a template",
      positionals=number,
      options~,
      flags=undo,
    ),
    @arg.Command(
      "link",
      about="Link a repository with -R",
      positionals=number,
      options=[@arg.OptionArg("team", short='T'), ..options],
    ),
    @arg.Command(
      "unlink",
      about="Unlink a repository with -R",
      positionals=number,
      options=[@arg.OptionArg("team", short='T'), ..options],
    ),
    @arg.Command(
      "item-edit",
      about="Edit a draft or project item field",
      positionals=[@arg.PositionArg("project-number")],
      options=[
        @arg.OptionArg("field"),
        @arg.OptionArg("url"),
        @arg.OptionArg("value", requires=["field"]),
        ..options,
        @arg.OptionArg("id"),
        @arg.OptionArg("title"),
        @arg.OptionArg("body"),
        @arg.OptionArg("project-id"),
        @arg.OptionArg("field-id"),
        @arg.OptionArg("number", allow_hyphen_values=true),
        @arg.OptionArg("date"),
        @arg.OptionArg("iteration-id"),
        @arg.OptionArg("single-select-option-id"),
        @arg.OptionArg("text"),
      ],
      flags=[@arg.FlagArg("clear")],
      groups=[
        @arg.ArgGroup("field-value", args=[
          "clear", "value", "number", "date", "iteration-id", "single-select-option-id",
          "text",
        ]),
      ],
    ),
  ]
}
