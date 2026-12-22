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
        about=repo_commands["set-default"],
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
        about=repo_commands["sync"],
        positionals=[@arg.PositionArg("repository")],
        options=[
          @arg.OptionArg("branch", short='b'),
          @arg.OptionArg("source", short='s'),
        ],
        flags=[@arg.FlagArg("force")],
      ),
      ..content_commands(),
      @arg.Command(
        "clone",
        about=repo_commands["clone"],
        positionals=[
          @arg.PositionArg("repository", num_args=@arg.ValueRange::single()),
          @arg.PositionArg("directory"),
        ],
        flags=[@arg.FlagArg("no-upstream")],
        options=[@arg.OptionArg("upstream-remote-name", short='u')],
      ),
      @arg.Command(
        "view",
        about=repo_commands["view"],
        positionals=[@arg.PositionArg("repository")],
        options=[..output_options, @arg.OptionArg("branch", short='b')],
        flags=[web_flag],
      ),
      ..list_commands(
        about=repo_commands["list"],
        positionals=[@arg.PositionArg("owner")],
        options=[
          @arg.OptionArg("topic", action=Append),
          ..output_options,
          limit_option,
          @arg.OptionArg("visibility"),
          @arg.OptionArg("language", short='l'),
        ],
        flags=[
          @arg.FlagArg("archived", conflicts_with=["no-archived"]),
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
        about=repo_commands[kind],
        arg_required_else_help=true,
        subcommands=[
          ..list_commands(about="List templates"),
          @arg.Command(
            "view",
            about="Read a template",
            flags=if kind == "license" { [web_flag] } else { [] },
            positionals=[name],
          ),
        ],
      ),
    )
  }
  commands.push(
    @arg.Command(
      "autolink",
      about=repo_commands["autolink"],
      arg_required_else_help=true,
      subcommands=[
        ..list_commands(
          about="List autolinks",
          flags=[web_flag],
          options=output_options,
        ),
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
      about=repo_commands["deploy-key"],
      arg_required_else_help=true,
      subcommands=[
        ..list_commands(about="List deploy keys", options=output_options),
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
      about=repo_commands["create"],
      positionals=[@arg.PositionArg("name")],
      options=[
        @arg.OptionArg("remote", requires=["source"], short='r'),
        @arg.OptionArg("source", short='s', conflicts_with=[
          "clone", "template", "add-readme", "gitignore", "license",
        ]),
        @arg.OptionArg("team", short='t'),
        @arg.OptionArg("template", short='p'),
        ..description,
        @arg.OptionArg("license", short='l'),
        @arg.OptionArg("gitignore", short='g'),
      ],
      flags=[
        @arg.FlagArg("include-all-branches", requires=["template"]),
        @arg.FlagArg("push", requires=["source"]),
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
      about=repo_commands["edit"],
      positionals=repository,
      options=[
        @arg.OptionArg("add-topic", action=Append),
        @arg.OptionArg("remove-topic", action=Append),
        @arg.OptionArg("squash-merge-commit-message"),
        ..description,
        @arg.OptionArg("default-branch"),
        @arg.OptionArg("visibility"),
      ],
      flags=[
        @arg.FlagArg("allow-forking"),
        @arg.FlagArg("allow-update-branch"),
        @arg.FlagArg("enable-advanced-security"),
        @arg.FlagArg("enable-auto-merge"),
        @arg.FlagArg("enable-merge-commit"),
        @arg.FlagArg("enable-projects"),
        @arg.FlagArg("enable-rebase-merge"),
        @arg.FlagArg("enable-secret-scanning"),
        @arg.FlagArg("enable-secret-scanning-push-protection"),
        @arg.FlagArg("enable-squash-merge"),
        @arg.FlagArg("template"),
        @arg.FlagArg("accept-visibility-change-consequences"),
        @arg.FlagArg("delete-branch-on-merge"),
        @arg.FlagArg("enable-issues"),
        @arg.FlagArg("enable-wiki"),
        @arg.FlagArg("enable-discussions"),
      ],
    ),
    @arg.Command(
      "fork",
      about=repo_commands["fork"],
      positionals=repository,
      options=[
        @arg.OptionArg("remote-name"),
        @arg.OptionArg("org"),
        @arg.OptionArg("fork-name"),
      ],
      flags=[
        @arg.FlagArg("remote"),
        @arg.FlagArg("default-branch-only"),
        @arg.FlagArg("clone"),
      ],
    ),
    @arg.Command(
      "archive",
      about=repo_commands["archive"],
      positionals=repository,
      flags=yes,
    ),
    @arg.Command(
      "unarchive",
      about=repo_commands["unarchive"],
      positionals=repository,
      flags=yes,
    ),
    @arg.Command(
      "delete",
      about=repo_commands["delete"],
      positionals=repository,
      flags=[@arg.FlagArg("yes", required=true)],
    ),
    @arg.Command(
      "rename",
      about=repo_commands["rename"],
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
      about=repo_commands["read-dir"],
      positionals=[@arg.PositionArg("path")],
      options~,
    ),
    @arg.Command(
      "read-file",
      about=repo_commands["read-file"],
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
