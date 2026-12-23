///|
fn remote_options(copy~ : Bool) -> Array[OptionSpec] {
  let options = [
    option("codespace", "Name of the codespace", short='c', value="string"),
  ]
  if copy {
    options.append([
      option("expand", "Expand remote file names on remote shell", short='e'),
      option(
        "profile",
        "Name of the SSH profile to use",
        short='p',
        value="string",
      ),
      option("recursive", "Recursively copy directories", short='r'),
    ])
  } else {
    options.append([
      option("config", "Write OpenSSH configuration to stdout"),
      option("debug", "Log debug data to a file", short='d'),
      option("debug-file", "Path of the file log to", value="string"),
      option("profile", "Name of the SSH profile to use", value="string"),
    ])
  }
  options.push(
    option(
      "repo",
      "Filter codespace selection by repository name (user/repo)",
      short='R',
      value="string",
    ),
  )
  options.push(
    option(
      "repo-owner",
      "Filter codespace selection by repository owner (username or org)",
      value="string",
    ),
  )
  if !copy {
    options.push(
      option(
        "server-port",
        "SSH server port number (0 => pick unused)",
        value="int",
      ),
    )
  }
  options
}

///|
pub fn check_copy(paths : Array[String]) -> Unit raise {
  if !paths.any(s => s.has_prefix("remote:")) {
    raise UsageError(
      usage_text(
        "at least one argument must have a 'remote:' prefix",
        "codespace cp [-e] [-r] [-- [<scp flags>...]] <sources>... <dest>",
        remote_options(copy=true),
        flags=false,
      ),
    )
  }
}

///|
fn codespace_command(name : String) -> @arg.Command {
  // --repo is inherited from the root parser for Codespaces.
  let (cp_flags, cp_options) = arguments(
    remote_options(copy=true).filter(o => o.name != "repo"),
  )
  let (ssh_flags, ssh_options) = arguments(
    remote_options(copy=false).filter(o => o.name != "repo"),
  )
  let select = [
    @arg.OptionArg("codespace", short='c', about="Codespace name"),
    @arg.OptionArg("repo-owner"),
  ]
  let scope = [
    @arg.OptionArg("org", short='o'),
    @arg.OptionArg("user", short='u', requires=["org"]),
  ]
  let edit = [
    @arg.OptionArg("display-name", short='d'),
    @arg.OptionArg("machine", short='m'),
  ]
  let ports = [@arg.PositionArg("ports", num_args=@arg.ValueRange(lower=1))]
  @arg.Command(
    name,
    about="Connect to and manage codespaces",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(
        about="List codespaces",
        options=[..scope, limit_option, ..output_options],
        flags=[web_flag],
      ),
      @arg.Command(
        "view",
        about="View a codespace",
        options=[..select, ..output_options],
      ),
      @arg.Command("code", about="Open in VS Code", options=select, flags=[
        web_flag,
        @arg.FlagArg("insiders"),
      ]),
      @arg.Command(
        "create",
        about="Create a codespace",
        options=[
          ..edit,
          @arg.OptionArg("branch", short='b'),
          @arg.OptionArg("devcontainer-path"),
          @arg.OptionArg("idle-timeout"),
          @arg.OptionArg("location", short='l'),
          @arg.OptionArg("retention-period"),
        ],
        flags=[
          web_flag,
          @arg.FlagArg("default-permissions"),
          @arg.FlagArg("status", short='s'),
        ],
      ),
      @arg.Command(
        "edit",
        about="Change the display name or machine",
        options=[..select, ..edit],
      ),
      @arg.Command(
        "stop",
        about="Stop a codespace",
        options=[..select, ..scope],
      ),
      @arg.Command(
        "delete",
        about="Delete codespaces",
        options=[
          ..select,
          ..scope,
          @arg.OptionArg("days", conflicts_with=["codespace", "all"]),
        ],
        flags=[
          @arg.FlagArg("force", short='f'),
          @arg.FlagArg("all", conflicts_with=["codespace"]),
        ],
      ),
      @arg.Command(
        "cp",
        about="Copy files using SCP",
        options=cp_options,
        flags=cp_flags,
        positionals=extra_args,
      ),
      @arg.Command(
        "ssh",
        about="Connect via SSH",
        options=ssh_options,
        flags=[..ssh_flags, @arg.FlagArg("stdio", hidden=true)],
        positionals=extra_args,
      ),
      @arg.Command("jupyter", about="Open a Jupyter notebook", options=select),
      @arg.Command("logs", about="Read creation logs", options=select, flags=[
        @arg.FlagArg("follow", short='f'),
      ]),
      @arg.Command(
        "rebuild",
        about="Rebuild the dev container",
        options=select,
        flags=[@arg.FlagArg("full")],
      ),
      @arg.Command(
        "ports",
        about="List forwarded ports",
        options=[..select, ..output_options],
        subcommands=[
          @arg.Command(
            "forward",
            about="Forward remote:local port pairs",
            options=select,
            positionals=[
              @arg.PositionArg("ports", num_args=@arg.ValueRange(lower=0)),
            ],
            flags=[@arg.FlagArg("all-interfaces")],
          ),
          @arg.Command(
            "visibility",
            about="Set port:public, port:private or port:org",
            options=select,
            positionals=ports,
          ),
        ],
      ),
    ],
  )
}
