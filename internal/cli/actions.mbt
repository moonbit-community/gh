///|
fn cache_command(cmd : String) -> @arg.Command {
  let reference = @arg.OptionArg("ref", short='r')
  @arg.Command(
    cmd,
    about="Manage Actions caches",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(
        about="List caches",
        options=[
          ..output_options,
          limit_option,
          reference,
          @arg.OptionArg("sort", short='S'),
          @arg.OptionArg("order", short='O'),
          @arg.OptionArg("key", short='k'),
        ],
      ),
      @arg.Command(
        "delete",
        about="Delete a cache by ID or key",
        options=[reference],
        positionals=[@arg.PositionArg("id")],
        flags=[
          @arg.FlagArg("all", short='a', conflicts_with=["id", "ref"]),
          @arg.FlagArg("succeed-on-no-caches", requires=["all"]),
        ],
      ),
    ],
  )
}

///|
fn run_command(cmd : String) -> @arg.Command {
  @arg.Command(
    cmd,
    about="Inspect and manage workflow runs",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(
        about="List recent runs",
        options=[
          ..output_options,
          @arg.OptionArg("limit", short='L', about="Maximum runs (default 20)"),
          @arg.OptionArg("workflow", short='w'),
          @arg.OptionArg("branch", short='b'),
          @arg.OptionArg("commit", short='c'),
          @arg.OptionArg("created"),
          @arg.OptionArg("event", short='e'),
          @arg.OptionArg("status", short='s'),
          @arg.OptionArg("user", short='u'),
        ],
        flags=[@arg.FlagArg("all", short='a')],
      ),
      @arg.Command(
        "view",
        about="View a workflow run",
        positionals=[@arg.PositionArg("id")],
        options=[
          @arg.OptionArg("job", short='j'),
          ..output_options,
          @arg.OptionArg("attempt", short='a'),
        ],
        flags=[
          web_flag,
          @arg.FlagArg("exit-status"),
          @arg.FlagArg("verbose", short='v'),
          @arg.FlagArg("log", conflicts_with=["log-failed", "json"]),
          @arg.FlagArg("log-failed", conflicts_with=["json"]),
        ],
      ),
      @arg.Command(
        "download",
        about="Download workflow artifacts",
        positionals=[@arg.PositionArg("id")],
        options=[
          @arg.OptionArg("dir", short='D'),
          @arg.OptionArg("name", short='n', action=Append),
          @arg.OptionArg("pattern", short='p', action=Append),
        ],
      ),
      @arg.Command(
        "watch",
        about="Watch a run until completion",
        positionals=id_arg,
        flags=[@arg.FlagArg("compact"), @arg.FlagArg("exit-status")],
        options=[@arg.OptionArg("interval", short='i')],
      ),
      @arg.Command(
        "rerun",
        about="Re-run a workflow",
        positionals=[@arg.PositionArg("id")],
        flags=[@arg.FlagArg("failed"), @arg.FlagArg("debug")],
        options=[
          @arg.OptionArg("job", short='j', conflicts_with=["failed", "id"]),
        ],
      ),
      @arg.Command(
        "cancel",
        about="Cancel a workflow run",
        positionals=id_arg,
        flags=[@arg.FlagArg("force")],
      ),
      @arg.Command("delete", about="Delete a workflow run", positionals=id_arg),
    ],
  )
}

///|
fn workflow_command(cmd : String) -> @arg.Command {
  let ref_arg = @arg.OptionArg("ref", short='r')
  @arg.Command(
    cmd,
    about="Manage GitHub Actions workflows",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(
        about="List workflows",
        options=[..output_options, limit_option],
        flags=[@arg.FlagArg("all", short='a')],
      ),
      @arg.Command(
        "view",
        about="View a workflow",
        positionals=id_arg,
        options=[ref_arg],
        flags=[
          web_flag,
          @arg.FlagArg("yaml", short='y', conflicts_with=["web"]),
        ],
      ),
      @arg.Command("enable", about="Enable a workflow", positionals=id_arg),
      @arg.Command("disable", about="Disable a workflow", positionals=id_arg),
      @arg.Command(
        "run",
        about="Dispatch a workflow",
        positionals=id_arg,
        options=[
          ref_arg,
          @arg.OptionArg("field", short='F', action=Append),
          @arg.OptionArg("raw-field", short='f', action=Append),
        ],
        flags=[@arg.FlagArg("json", conflicts_with=["field", "raw-field"])],
      ),
    ],
  )
}
