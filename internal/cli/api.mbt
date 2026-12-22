///|
fn api_command(cmd : String) -> @arg.Command {
  @arg.Command(
    cmd,
    about="Make an authenticated REST or GraphQL request",
    positionals=[
      @arg.PositionArg("endpoint", num_args=@arg.ValueRange::single()),
    ],
    options=[
      @arg.OptionArg("method", short='X', about="HTTP method"),
      @arg.OptionArg(
        "header",
        short='H',
        action=Append,
        about="Additional header (name:value)",
      ),
      @arg.OptionArg(
        "raw-field",
        short='f',
        action=Append,
        about="String parameter (key=value)",
      ),
      @arg.OptionArg(
        "field",
        short='F',
        action=Append,
        about="Typed parameter (key=value or key=@file)",
      ),
      @arg.OptionArg(
        "preview",
        short='p',
        action=Append,
        about="Opt in to a GitHub API preview",
      ),
      @arg.OptionArg("hostname", about="GitHub hostname"),
      @arg.OptionArg(
        "cache",
        about="Cache GET responses for a duration such as 60s, 5m or 1h",
      ),
      @arg.OptionArg("input", about="Request body from a file or - for stdin"),
      @arg.OptionArg("jq", short='q', about="Filter JSON with jq"),
      @arg.OptionArg("template", short='t', about="Format JSON with a template"),
    ],
    flags=[
      @arg.FlagArg(
        "include",
        short='i',
        about="Print response status and headers",
      ),
      @arg.FlagArg(
        "verbose",
        about="Show redacted HTTP exchange details on stderr",
      ),
      @arg.FlagArg("silent", about="Suppress the response body"),
      @arg.FlagArg("paginate", about="Follow REST links or GraphQL cursors"),
      @arg.FlagArg("slurp", about="Collect all pages in an array"),
      @arg.FlagArg("allow-escape-sequences", about="Keep raw terminal escapes"),
    ],
  )
}
