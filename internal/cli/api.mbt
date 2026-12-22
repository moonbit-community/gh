///|
let api_options : Array[OptionSpec] = [
  option("allow-escape-sequences", "Allow printing terminal escape sequences"),
  option(
    "cache",
    "Cache the response, e.g. \"3600s\", \"60m\", \"1h\"",
    value="duration",
  ),
  option(
    "field",
    "Add a typed parameter in key=value format (use \"@<path>\" or \"@-\" to read value from file or stdin)",
    short='F',
    value="key=value",
    repeat=true,
  ),
  option(
    "header",
    "Add a HTTP request header in key:value format",
    short='H',
    value="key:value",
    repeat=true,
  ),
  option(
    "hostname",
    "The GitHub hostname for the request (default \"github.com\")",
    value="string",
  ),
  option(
    "include",
    "Include HTTP response status line and headers in the output",
    short='i',
  ),
  option(
    "input",
    "The file to use as body for the HTTP request (use \"-\" to read from standard input)",
    value="file",
  ),
  option(
    "jq",
    "Query to select values from the response using jq syntax",
    short='q',
    value="string",
  ),
  option(
    "method",
    "The HTTP method for the request (default \"GET\")",
    short='X',
    value="string",
  ),
  option(
    "paginate", "Make additional HTTP requests to fetch all pages of results",
  ),
  option(
    "preview",
    "Opt into GitHub API previews (names should omit '-preview')",
    short='p',
    value="strings",
    repeat=true,
  ),
  option(
    "raw-field",
    "Add a string parameter in key=value format",
    short='f',
    value="key=value",
    repeat=true,
  ),
  option("silent", "Do not print the response body"),
  option(
    "slurp", "Use with \"--paginate\" to return an array of all pages of either JSON arrays or objects",
  ),
  option(
    "template",
    "Format JSON output using a Go template; see \"gh help formatting\"",
    short='t',
    value="string",
  ),
  option("verbose", "Include full HTTP request and response in the output"),
]

///|
fn api_command(cmd : String) -> @arg.Command {
  let (flags, options) = arguments(api_options)
  @arg.Command(
    cmd,
    about="Make an authenticated GitHub API request",
    flags~,
    options~,
    positionals=[
      @arg.PositionArg("endpoint", num_args=@arg.ValueRange::single()),
    ],
  )
}
