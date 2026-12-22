///|
fn repo_command(cmd : String) -> @arg.Command {
  @arg.Command(
    cmd,
    about="Work with repositories",
    arg_required_else_help=true,
    subcommands=[
      ..repo_changes(),
      ..repo_resources(),
      @arg.Command(
        "set-default",
        about="Set the default repository for this checkout",
        positionals=[@arg.PositionArg("repository")],
        flags=[
          @arg.FlagArg("view", short='v'),
          @arg.FlagArg("unset", short='u'),
        ],
        groups=[
          @arg.ArgGroup(
            "mode",
            args=["repository", "view", "unset"],
            required=true,
          ),
        ],
      ),
      @arg.Command(
        "sync",
        about="Fast-forward a branch from an upstream repository",
        positionals=[@arg.PositionArg("repository")],
        options=[
          @arg.OptionArg("branch", short='b'),
          @arg.OptionArg("source", short='s'),
        ],
      ),
      ..content_commands(),
      @arg.Command("clone", about="Clone a repository with Git", positionals=[
        @arg.PositionArg("repository", num_args=@arg.ValueRange::single()),
        @arg.PositionArg("directory"),
      ]),
      @arg.Command(
        "view",
        about="View a repository",
        positionals=[@arg.PositionArg("repository")],
        options=[..output_options, @arg.OptionArg("branch", short='b')],
        flags=[web_flag],
      ),
      @arg.Command(
        "list",
        about="List repositories owned by a user or organization",
        positionals=[@arg.PositionArg("owner")],
        options=[
          ..output_options,
          limit_option,
          @arg.OptionArg("visibility"),
          @arg.OptionArg("language", short='l'),
        ],
        flags=[
          @arg.FlagArg("fork", conflicts_with=["source"]),
          @arg.FlagArg("source"),
          @arg.FlagArg("no-archived"),
        ],
      ),
    ],
  )
}

///|
fn repo_resources() -> Array[@arg.Command] {
  let name = @arg.PositionArg("name", num_args=@arg.ValueRange::single())
  let commands = []
  for kind in ["gitignore", "license"] {
    commands.push(
      @arg.Command(
        kind,
        about="Browse " + kind + " templates",
        arg_required_else_help=true,
        subcommands=[
          @arg.Command("list", about="List templates"),
          @arg.Command("view", about="Read a template", positionals=[name]),
        ],
      ),
    )
  }
  commands.push(
    @arg.Command(
      "autolink",
      about="Manage autolink references",
      arg_required_else_help=true,
      subcommands=[
        @arg.Command("list", about="List autolinks", options=output_options),
        @arg.Command(
          "view",
          about="Read an autolink",
          positionals=id_arg,
          options=output_options,
        ),
        @arg.Command(
          "create",
          about="Create an autolink",
          positionals=[
            name,
            @arg.PositionArg("url", num_args=@arg.ValueRange::single()),
          ],
          flags=[@arg.FlagArg("numeric", short='n')],
        ),
        @arg.Command("delete", about="Delete an autolink", positionals=id_arg, flags=[
          @arg.FlagArg("yes", required=true),
        ]),
      ],
    ),
  )
  commands.push(
    @arg.Command(
      "deploy-key",
      about="Manage SSH deploy keys",
      arg_required_else_help=true,
      subcommands=[
        @arg.Command("list", about="List deploy keys", options=output_options),
        @arg.Command(
          "add",
          about="Upload an SSH public key",
          positionals=[name],
          options=[@arg.OptionArg("title", short='t')],
          flags=[@arg.FlagArg("allow-write", short='w')],
        ),
        @arg.Command("delete", about="Remove a deploy key", positionals=id_arg),
      ],
    ),
  )
  commands
}

///|
fn repo_changes() -> Array[@arg.Command] {
  let repository = [@arg.PositionArg("repository")]
  let yes = [
    @arg.FlagArg(
      "yes",
      short='y',
      required=true,
      about="Confirm this operation",
    ),
  ]
  let visibility = [
    @arg.FlagArg("private"),
    @arg.FlagArg("internal"),
    @arg.FlagArg("public"),
  ]
  let description = [
    @arg.OptionArg("description", short='d'),
    @arg.OptionArg("homepage"),
  ]
  return [
    @arg.Command(
      "create",
      about="Create a repository",
      positionals=[@arg.PositionArg("name", num_args=@arg.ValueRange::single())],
      options=[
        ..description,
        @arg.OptionArg("license", short='l'),
        @arg.OptionArg("gitignore", short='g'),
      ],
      flags=[
        ..visibility,
        @arg.FlagArg("add-readme"),
        @arg.FlagArg("disable-issues"),
        @arg.FlagArg("disable-wiki"),
        @arg.FlagArg("clone", short='c'),
      ],
      groups=[
        @arg.ArgGroup(
          "visibility",
          args=["public", "private", "internal"],
          required=true,
        ),
      ],
    ),
    @arg.Command(
      "edit",
      about="Edit repository settings",
      positionals=repository,
      options=[
        ..description,
        @arg.OptionArg("default-branch"),
        @arg.OptionArg("visibility"),
      ],
      flags=[
        @arg.FlagArg("accept-visibility-change-consequences"),
        @arg.FlagArg("delete-branch-on-merge"),
        @arg.FlagArg("enable-issues"),
        @arg.FlagArg("enable-wiki"),
        @arg.FlagArg("enable-discussions"),
      ],
    ),
    @arg.Command(
      "fork",
      about="Fork a repository",
      positionals=repository,
      options=[@arg.OptionArg("org"), @arg.OptionArg("fork-name")],
      flags=[@arg.FlagArg("default-branch-only"), @arg.FlagArg("clone")],
    ),
    @arg.Command(
      "archive",
      about="Archive a repository",
      positionals=repository,
      flags=yes,
    ),
    @arg.Command(
      "unarchive",
      about="Unarchive a repository",
      positionals=repository,
      flags=yes,
    ),
    @arg.Command(
      "delete",
      about="Delete a repository",
      positionals=repository,
      flags=[@arg.FlagArg("yes", required=true)],
    ),
    @arg.Command(
      "rename",
      about="Rename a repository",
      positionals=[@arg.PositionArg("name", num_args=@arg.ValueRange::single())],
      flags=yes,
    ),
  ]
}

///|
fn browse_command(cmd : String) -> @arg.Command {
  @arg.Command(
    cmd,
    about="Open a GitHub page or print its URL",
    positionals=[@arg.PositionArg("target")],
    flags=[
      @arg.FlagArg("no-browser", short='n'),
      @arg.FlagArg("actions", short='a'),
      @arg.FlagArg("projects", short='p'),
      @arg.FlagArg("releases", short='r'),
      @arg.FlagArg("settings", short='s'),
      @arg.FlagArg("wiki", short='w'),
      @arg.FlagArg("blame"),
    ],
    options=[
      @arg.OptionArg("branch", short='b'),
      @arg.OptionArg("commit", short='c'),
    ],
    groups=[
      @arg.ArgGroup("section", args=[
        "actions", "projects", "releases", "settings", "wiki", "commit", "target",
      ]),
    ],
  )
}

///|
fn content_commands() -> Array[@arg.Command] {
  let options = [
    ..output_options,
    @arg.OptionArg("ref", about="Branch, tag or commit"),
  ]
  [
    @arg.Command(
      "read-dir",
      about="List a directory",
      positionals=[@arg.PositionArg("path")],
      options~,
    ),
    @arg.Command(
      "read-file",
      about="Read a file",
      positionals=[@arg.PositionArg("path", num_args=@arg.ValueRange::single())],
      options=[
        ..options,
        @arg.OptionArg("output", short='o', conflicts_with=["json"]),
      ],
      flags=[
        @arg.FlagArg("clobber", requires=["output"]),
        @arg.FlagArg("allow-escape-sequences"),
      ],
    ),
  ]
}
