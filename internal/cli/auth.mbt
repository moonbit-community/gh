///|
fn auth_command(cmd : String) -> @arg.Command {
  let host = @arg.OptionArg("hostname", short='h', about="GitHub hostname")
  let user = @arg.OptionArg("user", short='u', about="Account name")
  let scopes = @arg.OptionArg("scopes", short='s', action=Append)
  let insecure = @arg.FlagArg(
    "insecure-storage",
    about="Allow plaintext token storage in hosts.yml",
  )
  @arg.Command(
    cmd,
    about="Manage authentication",
    arg_required_else_help=true,
    subcommands=[
      @arg.Command(
        "status",
        about="Verify the active account",
        options=[
          host,
          @arg.OptionArg("json"),
          @arg.OptionArg("jq", requires=["json"]),
          @arg.OptionArg("template", requires=["json"], conflicts_with=["jq"]),
        ],
        flags=[
          @arg.FlagArg("show-token", short='t'),
          @arg.FlagArg("active", short='a'),
        ],
      ),
      @arg.Command("token", about="Print the active token", options=[host, user]),
      @arg.Command(
        "login",
        about="Log in using stdin or device authorization (GH_OAUTH_CLIENT_ID)",
        flags=[
          @arg.FlagArg("clipboard", short='c'),
          @arg.FlagArg(
            "skip-ssh-key",
            about="Skip the SSH key prompt when using SSH",
          ),
          @arg.FlagArg("with-token", conflicts_with=["web", "scopes"]),
          @arg.FlagArg("web", short='w'),
          insecure,
        ],
        options=[host, scopes, @arg.OptionArg("git-protocol", short='p')],
      ),
      @arg.Command(
        "refresh",
        about="Refresh stored OAuth scopes",
        flags=[
          @arg.FlagArg("clipboard", short='c'),
          @arg.FlagArg("reset-scopes"),
          insecure,
        ],
        options=[
          host,
          scopes,
          @arg.OptionArg("remove-scopes", short='r', action=Append),
        ],
      ),
      @arg.Command(
        "setup-git",
        about="Configure Git to use this client for HTTPS",
        options=[host],
        flags=[@arg.FlagArg("force", short='f', requires=["hostname"])],
      ),
      @arg.Command(
        "git-credential",
        hidden=true,
        options=[@arg.OptionArg("hostname", required=true)],
        positionals=[
          @arg.PositionArg("operation", num_args=@arg.ValueRange::single()),
        ],
      ),
      @arg.Command("logout", about="Remove a local account", options=[
        host, user,
      ]),
      @arg.Command("switch", about="Select the active account", options=[
        host, user,
      ]),
    ],
  )
}

///|
fn key_command(kind : String) -> @arg.Command {
  let options = if kind == "ssh-key" {
    [
      @arg.OptionArg("title", short='t'),
      @arg.OptionArg("type", about="authentication or signing"),
    ]
  } else {
    [@arg.OptionArg("title", short='t')]
  }
  @arg.Command(
    kind,
    about="Manage public keys",
    arg_required_else_help=true,
    subcommands=[
      ..list_commands(about="List public keys"),
      @arg.Command(
        "add",
        about="Upload a public key from a file or stdin",
        options~,
        positionals=[@arg.PositionArg("file")],
      ),
      @arg.Command(
        "delete",
        about="Remove a public key by ID",
        positionals=id_arg,
        flags=[@arg.FlagArg("yes", short='y', required=true)],
      ),
    ],
  )
}
