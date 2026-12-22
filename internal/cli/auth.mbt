///|
let login_options : Array[OptionSpec] = [
  option("clipboard", "Copy one-time OAuth device code to clipboard", short='c'),
  option(
    "git-protocol",
    "The protocol to use for git operations on this host: {ssh|https}",
    short='p',
    value="string",
  ),
  option(
    "hostname",
    "The hostname of the GitHub instance to authenticate with",
    short='h',
    value="string",
  ),
  option(
    "insecure-storage", "Save authentication credentials in plain text instead of credential store",
  ),
  option(
    "scopes",
    "Additional authentication scopes to request",
    short='s',
    value="strings",
    repeat=true,
  ),
  option("skip-ssh-key", "Skip generate/upload SSH key prompt"),
  option("web", "Open a browser to authenticate", short='w'),
  option("with-token", "Read token from standard input"),
]

///|
let refresh_options : Array[OptionSpec] = [
  option("clipboard", "Copy one-time OAuth device code to clipboard", short='c'),
  option(
    "hostname",
    "The GitHub host to use for authentication",
    short='h',
    value="string",
  ),
  option(
    "insecure-storage", "Save authentication credentials in plain text instead of credential store",
  ),
  option(
    "remove-scopes",
    "Authentication scopes to remove from gh",
    short='r',
    value="strings",
    repeat=true,
  ),
  option(
    "reset-scopes", "Reset authentication scopes to the default minimum set of scopes",
  ),
  option(
    "scopes",
    "Additional authentication scopes for gh to have",
    short='s',
    value="strings",
    repeat=true,
  ),
]

///|
fn auth_command(cmd : String) -> @arg.Command {
  let host = @arg.OptionArg("hostname", short='h', about="GitHub hostname")
  let user = @arg.OptionArg("user", short='u', about="Account name")
  let (login_flags, login) = arguments(login_options)
  let (refresh_flags, refresh) = arguments(refresh_options)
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
        flags=login_flags,
        options=login,
      ),
      @arg.Command(
        "refresh",
        about="Refresh stored OAuth scopes",
        flags=refresh_flags,
        options=refresh,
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
