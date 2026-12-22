///|
fn extension_command(name : String) -> @arg.Command {
  let target = [@arg.PositionArg("name", num_args=@arg.ValueRange::single())]
  let force = @arg.FlagArg("force")
  @arg.Command(
    name,
    about="Manage gh extensions",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(about="List installed extensions"),
      @arg.Command(
        "install",
        about="Install a repository or local extension",
        positionals=target,
        flags=[force],
        options=[@arg.OptionArg("pin")],
      ),
      @arg.Command(
        "exec",
        about="Execute an installed extension",
        positionals=[..target, ..extra_args],
      ),
      @arg.Command(
        "create",
        about="Create an extension",
        positionals=[@arg.PositionArg("name")],
        options=[@arg.OptionArg("precompiled")],
      ),
      @arg.Command("remove", about="Uninstall an extension", positionals=target),
      @arg.Command(
        "upgrade",
        about="Upgrade installed extensions",
        positionals=[@arg.PositionArg("name")],
        flags=[
          force,
          @arg.FlagArg("all", conflicts_with=["name"]),
          @arg.FlagArg("dry-run"),
        ],
      ),
      @arg.Command("browse", about="Browse extension repositories", flags=[
        @arg.FlagArg("debug"),
        @arg.FlagArg("single-column", short='s'),
      ]),
      @arg.Command(
        "search",
        about="Find extensions",
        positionals=extra_args,
        options=[
          ..output_options,
          limit_option,
          @arg.OptionArg("license", action=Append),
          @arg.OptionArg("owner", action=Append),
          @arg.OptionArg("sort"),
          @arg.OptionArg("order"),
        ],
        flags=[web_flag],
      ),
    ],
  )
}

///|
fn skill_command(name : String) -> @arg.Command {
  let (publish_flags, publish) = arguments(publish_options)
  let (_, search) = arguments(skill_search_options, json=true)
  let dir = @arg.OptionArg("dir")
  let scope = [dir, @arg.OptionArg("scope"), @arg.OptionArg("agent")]
  let hidden = @arg.FlagArg("allow-hidden-dirs")
  let source = [
    @arg.PositionArg("source", num_args=@arg.ValueRange::single()),
    @arg.PositionArg("skill"),
  ]
  @arg.Command(
    name,
    about="Manage agent skills",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(
        about="List installed skills",
        options=[..scope, ..output_options],
      ),
      @arg.Command(
        "install",
        about="Install a skill from a repository",
        positionals=source,
        options=[..scope, @arg.OptionArg("pin")],
        flags=[
          hidden,
          @arg.FlagArg("from-local"),
          @arg.FlagArg("force", short='f'),
          @arg.FlagArg("all", conflicts_with=["skill"]),
          @arg.FlagArg("upstream"),
        ],
      ),
      @arg.Command("preview", about="Preview skill files", positionals=source, flags=[
        hidden,
      ]),
      @arg.Command(
        "publish",
        about="Validate skills and create a release",
        positionals=[@arg.PositionArg("directory")],
        options=publish,
        flags=publish_flags,
      ),
      @arg.Command(
        "update",
        about="Update installed skills",
        positionals=extra_args,
        options=[dir],
        flags=[
          @arg.FlagArg("all"),
          @arg.FlagArg("dry-run"),
          @arg.FlagArg("force"),
          @arg.FlagArg("unpin"),
        ],
      ),
      @arg.Command(
        "search",
        about="Search for SKILL.md files",
        positionals=extra_args,
        options=search,
      ),
    ],
  )
}

///|
let publish_options : Array[OptionSpec] = [
  option("dry-run", "Validate without publishing"),
  option(
    "fix", "Auto-fix issues where possible without publishing (e.g. strip install metadata)",
  ),
  option("tag", "Version tag for the release (e.g. v1.0.0)", value="string"),
]

///|
let skill_search_options : Array[OptionSpec] = [
  option(
    "jq",
    "Filter JSON output using a jq expression",
    short='q',
    value="expression",
  ),
  option("json", "Output JSON with the specified fields", value="fields"),
  option(
    "limit",
    "Maximum number of results per page (default 15)",
    short='L',
    value="int",
  ),
  option(
    "owner",
    "Filter results to a specific GitHub user or organization",
    value="string",
  ),
  option("page", "Page number of results to fetch (default 1)", value="int"),
  option(
    "template",
    "Format JSON output using a Go template; see \"gh help formatting\"",
    short='t',
    value="string",
  ),
]
