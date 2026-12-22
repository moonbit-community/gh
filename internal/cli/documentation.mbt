// Command descriptions, examples and help topics adapted from cli/cli v2.102.0.
// Copyright (c) 2019 GitHub Inc. See LICENSE.gh.txt.

///|
const ENVIRONMENT =
  #|`GH_TOKEN`, `GITHUB_TOKEN` (in order of precedence): an authentication token that will be used when
  #|a command targets either `github.com` or a subdomain of `ghe.com`. Setting this avoids being prompted to
  #|authenticate and takes precedence over previously stored credentials.
  #|
  #|`GH_ENTERPRISE_TOKEN`, `GITHUB_ENTERPRISE_TOKEN` (in order of precedence): an authentication
  #|token that will be used when a command targets a GitHub Enterprise Server host.
  #|
  #|`GH_HOST`: specify the GitHub hostname for commands where a hostname has not been provided, or
  #|cannot be inferred from the context of a local Git repository. If this host was previously
  #|authenticated with, the stored credentials will be used. Otherwise, setting `GH_TOKEN` or
  #|`GH_ENTERPRISE_TOKEN` is required, depending on the targeted host.
  #|
  #|`GH_REPO`: specify the GitHub repository in the `[HOST/]OWNER/REPO` format for commands
  #|that otherwise operate on a local repository.
  #|
  #|`GH_EDITOR`, `GIT_EDITOR`, `VISUAL`, `EDITOR` (in order of precedence): the editor tool to use
  #|for authoring text.
  #|
  #|`GH_BROWSER`, `BROWSER` (in order of precedence): the web browser to use for opening links.
  #|
  #|`GH_DEBUG`: set to a truthy value to enable verbose output on standard error. Set to `api`
  #|to additionally log details of HTTP traffic.
  #|
  #|`DEBUG` (deprecated): set to `1`, `true`, or `yes` to enable verbose output on standard
  #|error.
  #|
  #|`GH_PAGER`, `PAGER` (in order of precedence): a terminal paging program to send standard output
  #|to, e.g. `less`.
  #|
  #|`GLAMOUR_STYLE`: the style to use for rendering Markdown. See
  #|<https://github.com/charmbracelet/glamour#styles>
  #|
  #|`NO_COLOR`: set to any value to avoid printing ANSI escape sequences for color output.
  #|
  #|`CLICOLOR`: set to `0` to disable printing ANSI colors in output.
  #|
  #|`CLICOLOR_FORCE`: set to a value other than `0` to keep ANSI colors in output
  #|even when the output is piped.
  #|
  #|`GH_COLOR_LABELS`: set to any value to display labels using their RGB hex color codes in terminals that
  #|support truecolor.
  #|
  #|`GH_ACCESSIBLE_COLORS` (preview): set to a truthy value to use customizable, 4-bit accessible colors.
  #|
  #|`GH_FORCE_TTY`: set to any value to force terminal-style output even when the output is
  #|redirected. When the value is a number, it is interpreted as the number of columns
  #|available in the viewport. When the value is a percentage, it will be applied against
  #|the number of columns available in the current viewport.
  #|
  #|`GH_NO_UPDATE_NOTIFIER`: set to any value to disable GitHub CLI update notifications.
  #|When any command is executed, gh checks for new versions once every 24 hours.
  #|If a newer version was found, an upgrade notice is displayed on standard error.
  #|
  #|`GH_NO_EXTENSION_UPDATE_NOTIFIER`: set to any value to disable GitHub CLI extension update notifications.
  #|When an extension is executed, gh checks for new versions for the executed extension once every 24 hours.
  #|If a newer version was found, an upgrade notice is displayed on standard error.
  #|
  #|`GH_EXTENSION`: set to `1` by gh when it invokes an extension, allowing an extension to
  #|tell whether it was run as `gh <extension>` or directly as a standalone program.
  #|
  #|`GH_CONFIG_DIR`: the directory where gh will store configuration files. If not specified,
  #|the default value will be one of the following paths (in order of precedence):
  #|  - `$XDG_CONFIG_HOME/gh` (if `$XDG_CONFIG_HOME` is set),
  #|  - `$AppData/GitHub CLI` (on Windows if `$AppData` is set), or
  #|  - `$HOME/.config/gh`.
  #|
  #|`GH_PROMPT_DISABLED`: set to any value to disable interactive prompting in the terminal.
  #|
  #|`GH_PATH`: set the path to the gh executable, useful for when gh can not properly determine
  #|its own path such as in the cygwin terminal. gh also sets this when invoking extensions so they
  #|can call back into the same gh executable.
  #|
  #|`GH_MDWIDTH`: default maximum width for markdown render wrapping.  The max width of lines
  #|wrapped on the terminal will be taken as the lesser of the terminal width, this value, or 120 if
  #|not specified.  This value is used, for example, with `pr view` subcommand.
  #|
  #|`GH_ACCESSIBLE_PROMPTER` (preview): set to a truthy value to enable prompts that are
  #|more compatible with speech synthesis and braille screen readers.
  #|
  #|`GH_TELEMETRY`: set to `log` to print telemetry data to standard error instead of sending it.
  #|Set to `false` or `0` to disable telemetry. Takes precedence over `DO_NOT_TRACK`.
  #|
  #|`DO_NOT_TRACK`: set to `true` or `1` to disable telemetry. Ignored when
  #|`GH_TELEMETRY` is set, which takes precedence.
  #|
  #|`GH_SPINNER_DISABLED`: set to a truthy value to replace the spinner animation with
  #|a textual progress indicator.

///|
const FORMATTING =
  #|By default, the result of `gh` commands are output in line-based plain text format.
  #|Some commands support passing the `--json` flag, which converts the output to JSON format.
  #|Once in JSON, the output can be further formatted according to a required formatting string by
  #|adding either the `--jq` or `--template` flag. This is useful for selecting a subset of data,
  #|creating new data structures, displaying the data in a different format, or as input to another
  #|command line script.
  #|
  #|The `--json` flag requires a comma separated list of fields to fetch. To view the possible JSON
  #|field names for a command omit the string argument to the `--json` flag when you run the command.
  #|Note that you must pass the `--json` flag and field names to use the `--jq` or `--template` flags.
  #|
  #|The `--jq` flag requires a string argument in jq query syntax, and will only print
  #|those JSON values which match the query. jq queries can be used to select elements from an
  #|array, fields from an object, create a new array, and more. The `jq` utility does not need
  #|to be installed on the system to use this formatting directive. When connected to a terminal,
  #|the output is automatically pretty-printed. To learn about jq query syntax, see:
  #|<https://jqlang.github.io/jq/manual/>
  #|
  #|The `--template` flag requires a string argument in Go template syntax, and will only print
  #|those JSON values which match the query.
  #|
  #|In addition to the Go template functions in the standard library, the following functions can be used
  #|with this formatting directive:
  #|- `autocolor`: like `color`, but only emits color to terminals
  #|- `color <style> <input>`: colorize input using <https://github.com/mgutz/ansi>
  #|- `join <sep> <list>`: joins values in the list using a separator
  #|- `pluck <field> <list>`: collects values of a field from all items in the input
  #|- `tablerow <fields>...`: aligns fields in output vertically as a table
  #|- `tablerender`: renders fields added by tablerow in place
  #|- `timeago <time>`: renders a timestamp as relative to now
  #|- `timefmt <format> <time>`: formats a timestamp using Go's `Time.Format` function
  #|- `truncate <length> <input>`: ensures input fits within length
  #|- `hyperlink <url> <text>`: renders a terminal hyperlink
  #|
  #|The following Sprig template library functions can also be used with this formatting directive:
  #|- `contains <arg> <string>`: checks if `string` contains `arg`
  #|- `hasPrefix <prefix> <string>`: checks if `string` starts with `prefix`
  #|- `hasSuffix <suffix> <string>`: checks if `string` ends with `suffix`
  #|- `regexMatch <regex> <string>`: checks if `string` has any matches for `regex`
  #|
  #|For more information about the Sprig library, see <https://masterminds.github.io/sprig/>.
  #|
  #|To learn more about Go templates, see: <https://golang.org/pkg/text/template/>.

///|
const FORMAT_EXAMPLES =
  #|# Default output format
  #|$ gh pr list
  #|Showing 23 of 23 open pull requests in cli/cli
  #|
  #|#123  A helpful contribution          contribution-branch              about 1 day ago
  #|#124  Improve the docs                docs-branch                      about 2 days ago
  #|#125  An exciting new feature         feature-branch                   about 2 days ago
  #|
  #|
  #|# Adding the --json flag with a list of field names
  #|$ gh pr list --json number,title,author
  #|[
  #|  {
  #|    "author": {
  #|      "login": "monalisa"
  #|    },
  #|    "number": 123,
  #|    "title": "A helpful contribution"
  #|  },
  #|  {
  #|    "author": {
  #|      "login": "codercat"
  #|    },
  #|    "number": 124,
  #|    "title": "Improve the docs"
  #|  },
  #|  {
  #|    "author": {
  #|      "login": "cli-maintainer"
  #|    },
  #|    "number": 125,
  #|    "title": "An exciting new feature"
  #|  }
  #|]
  #|
  #|
  #|# Adding the --jq flag and selecting fields from the array
  #|$ gh pr list --json author --jq '.[].author.login'
  #|monalisa
  #|codercat
  #|cli-maintainer
  #|
  #|
  #|# --jq can be used to implement more complex filtering and output changes
  #|$ gh issue list --json number,title,labels --jq \
  #|  'map(select((.labels | length) > 0))    # must have labels
  #|  | map(.labels = (.labels | map(.name))) # show only the label names
  #|  | .[:3]                                 # select the first 3 results'
  #|  [
  #|    {
  #|      "labels": [
  #|        "enhancement",
  #|        "needs triage"
  #|      ],
  #|      "number": 123,
  #|      "title": "A helpful contribution"
  #|    },
  #|    {
  #|      "labels": [
  #|        "help wanted",
  #|        "docs",
  #|        "good first issue"
  #|      ],
  #|      "number": 125,
  #|      "title": "Improve the docs"
  #|    },
  #|    {
  #|      "labels": [
  #|        "enhancement",
  #|      ],
  #|      "number": 7221,
  #|      "title": "An exciting new feature"
  #|    }
  #|  ]
  #|
  #|
  #|# Using the --template flag with the hyperlink helper
  #|$ gh issue list --json title,url --template '{{range .}}{{hyperlink .url .title}}{{"\n"}}{{end}}'
  #|
  #|
  #|# Adding the --template flag and modifying the display format
  #|$ gh pr list --json number,title,headRefName,updatedAt --template \
  #|	'{{range .}}{{tablerow (printf "#%v" .number | autocolor "green") .title .headRefName (timeago .updatedAt)}}{{end}}'
  #|
  #|#123  A helpful contribution      contribution-branch       about 1 day ago
  #|#124  Improve the docs            docs-branch               about 2 days ago
  #|#125  An exciting new feature     feature-branch            about 2 days ago
  #|
  #|
  #|# A more complex example with the --template flag which formats a pull request using multiple tables with headers
  #|$ gh pr view 3519 --json number,title,body,reviews,assignees --template \
  #|'{{printf "#%v" .number}} {{.title}}
  #|
  #|{{.body}}
  #|
  #|{{tablerow "ASSIGNEE" "NAME"}}{{range .assignees}}{{tablerow .login .name}}{{end}}{{tablerender}}
  #|{{tablerow "REVIEWER" "STATE" "COMMENT"}}{{range .reviews}}{{tablerow .author.login .state .body}}{{end}}
  #|'
  #|
  #|#3519 Add table and helper template functions
  #|
  #|Resolves #3488
  #|
  #|ASSIGNEE  NAME
  #|mislav    Mislav Marohnić
  #|
  #|
  #|REVIEWER  STATE              COMMENT
  #|mislav    COMMENTED          This is going along great! Thanks for working on this ❤️

///|
const EXIT_CODES =
  #|gh follows normal conventions regarding exit codes.
  #|
  #|- If a command completes successfully, the exit code will be 0
  #|
  #|- If a command fails for any reason, the exit code will be 1
  #|
  #|- If a command is running but gets cancelled, the exit code will be 2
  #|
  #|- If a command requires authentication, the exit code will be 4
  #|
  #|NOTE: It is possible that a particular command may have more exit codes, so it is a good
  #|practice to check documentation for the command if you are relying on exit codes to
  #|control some behavior.

///|
const ACTIONS =
  #|Welcome to GitHub Actions on the command line.
  #|
  #|GitHub CLI integrates with GitHub Actions to help you manage runs and workflows.
  #|
  #|Interacting with workflow runs
  #|gh run list:      List recent workflow runs
  #|gh run view:      View details for a workflow run or one of its jobs
  #|gh run watch:     Watch a workflow run while it executes
  #|gh run rerun:     Rerun a failed workflow run
  #|gh run download:  Download artifacts generated by runs
  #|
  #|To see more help, run `gh help run <subcommand>`
  #|
  #|Interacting with workflow files
  #|gh workflow list:     List workflow files in your repository
  #|gh workflow view:     View details for a workflow file
  #|gh workflow enable:   Enable a workflow file
  #|gh workflow disable:  Disable a workflow file
  #|gh workflow run:      Trigger a workflow_dispatch run for a workflow file
  #|
  #|To see more help, run `gh help workflow <subcommand>`
  #|
  #|Interacting with the GitHub Actions cache
  #|gh cache list:    List all the caches saved in GitHub Actions for a repository
  #|gh cache delete:  Delete one or all saved caches in GitHub Actions for a repository
  #|
  #|To see more help, run `gh help cache <subcommand>`

///|
const MORE =
  #|  Use `gh <command> <subcommand> --help` for more information about a command.
  #|  Read the manual at https://cli.github.com/manual
  #|  Learn about exit codes using `gh help exit-codes`
  #|  Learn about accessibility experiences using `gh help accessibility`

///|
const API_INTRO =
  #|Makes an authenticated HTTP request to the GitHub API and prints the response.
  #|
  #|The endpoint argument should either be a path of a GitHub API v3 endpoint, or
  #|`graphql` to access the GitHub API v4.
  #|
  #|Placeholder values `{owner}`, `{repo}`, and `{branch}` in the endpoint
  #|argument will get replaced with values from the repository of the current
  #|directory or the repository specified in the `GH_REPO` environment variable.
  #|Note that in some shells, for example PowerShell, you may need to enclose
  #|any value that contains `{...}` in quotes to prevent the shell from
  #|applying special meaning to curly braces.
  #|
  #|The `-p/--preview` flag enables opting into previews, which are feature-flagged,
  #|experimental API endpoints or behaviors. The API expects opt-in via the `Accept`
  #|header with format `application/vnd.github.<preview-name>-preview+json` and this
  #|command facilitates that via `--preview <preview-name>`. To send a request for
  #|the corsair and scarlet witch previews, you could use `-p corsair,scarlet-witch`
  #|or `--preview corsair --preview scarlet-witch`.
  #|
  #|The default HTTP request method is `GET` normally and `POST` if any parameters
  #|were added. Override the method with `--method`.
  #|
  #|Pass one or more `-f/--raw-field` values in `key=value` format to add static string
  #|parameters to the request payload. To add non-string or placeholder-determined values, see
  #|`-F/--field` below. Note that adding request parameters will automatically switch the
  #|request method to `POST`. To send the parameters as a `GET` query string instead, use
  #|`--method GET`.
  #|
  #|The `-F/--field` flag has magic type conversion based on the format of the value:
  #|
  #|- literal values `true`, `false`, `null`, and integer numbers get converted to
  #|  appropriate JSON types;
  #|- placeholder values `{owner}`, `{repo}`, and `{branch}` get populated with values
  #|  from the repository of the current directory;
  #|- if the value starts with `@`, the rest of the value is interpreted as a
  #|  filename to read the value from. Pass `-` to read from standard input.
  #|
  #|For GraphQL requests, all fields other than `query` and `operationName` are
  #|interpreted as GraphQL variables.
  #|
  #|To pass nested parameters in the request payload, use `key[subkey]=value` syntax when
  #|declaring fields. To pass nested values as arrays, declare multiple fields with the
  #|syntax `key[]=value1`, `key[]=value2`. To pass an empty array, use `key[]` without a
  #|value.
  #|
  #|To pass pre-constructed JSON or payloads in other formats, a request body may be read
  #|from file specified by `--input`. Use `-` to read from standard input. When passing the
  #|request body this way, any parameters specified via field flags are added to the query
  #|string of the endpoint URL.
  #|
  #|In `--paginate` mode, all pages of results will sequentially be requested until
  #|there are no more pages of results. For GraphQL requests, this requires that the
  #|original query accepts an `$endCursor: String` variable and that it fetches the
  #|`pageInfo{ hasNextPage, endCursor }` set of fields from a collection. Each page is a separate
  #|JSON array or object. Pass `--slurp` to wrap all pages of JSON arrays or objects
  #|into an outer JSON array.
  #|
  #|For more information about output formatting flags, see `gh help formatting`.

///|
const API_EXAMPLES =
  #|# List releases in the current repository
  #|$ gh api repos/{owner}/{repo}/releases
  #|
  #|# Post an issue comment
  #|$ gh api repos/{owner}/{repo}/issues/123/comments -f body='Hi from CLI'
  #|
  #|# Post nested parameter read from a file
  #|$ gh api gists -F 'files[myfile.txt][content]=@myfile.txt'
  #|
  #|# Add parameters to a GET request
  #|$ gh api -X GET search/issues -f q='repo:cli/cli is:open remote'
  #|
  #|# Use a JSON file as request body
  #|$ gh api repos/{owner}/{repo}/rulesets --input file.json
  #|
  #|# Set a custom HTTP header
  #|$ gh api -H 'Accept: application/vnd.github.v3.raw+json' ...
  #|
  #|# Opt into GitHub API previews
  #|$ gh api --preview baptiste,nebula ...
  #|
  #|# Print only specific fields from the response
  #|$ gh api repos/{owner}/{repo}/issues --jq '.[].title'
  #|
  #|# Use a template for the output
  #|$ gh api repos/{owner}/{repo}/issues --template \
  #|  '{{range .}}{{.title}} ({{.labels | pluck "name" | join ", " | color "yellow"}}){{"\n"}}{{end}}'
  #|
  #|# Update allowed values of the "environment" custom property in a deeply nested array
  #|$ gh api -X PATCH /orgs/{org}/properties/schema \
  #|   -F 'properties[][property_name]=environment' \
  #|   -F 'properties[][default_value]=production' \
  #|   -F 'properties[][allowed_values][]=staging' \
  #|   -F 'properties[][allowed_values][]=production'
  #|
  #|# List releases with GraphQL
  #|$ gh api graphql -F owner='{owner}' -F name='{repo}' -f query='
  #|  query($name: String!, $owner: String!) {
  #|    repository(owner: $owner, name: $name) {
  #|      releases(last: 3) {
  #|        nodes { tagName }
  #|      }
  #|    }
  #|  }
  #|'
  #|
  #|# List all repositories for a user
  #|$ gh api graphql --paginate -f query='
  #|  query($endCursor: String) {
  #|    viewer {
  #|      repositories(first: 100, after: $endCursor) {
  #|        nodes { nameWithOwner }
  #|        pageInfo {
  #|          hasNextPage
  #|          endCursor
  #|        }
  #|      }
  #|    }
  #|  }
  #|'
  #|
  #|# Get the percentage of forks for the current user
  #|$ gh api graphql --paginate --slurp -f query='
  #|  query($endCursor: String) {
  #|    viewer {
  #|      repositories(first: 100, after: $endCursor) {
  #|        nodes { isFork }
  #|        pageInfo {
  #|          hasNextPage
  #|          endCursor
  #|        }
  #|      }
  #|    }
  #|  }
  #|' | jq 'def count(e): reduce e as $_ (0;.+1);
  #|[.[].data.viewer.repositories.nodes[]] as $r | count(select($r[].isFork))/count($r[])'

///|
const API_ENVIRONMENT_VARIABLES =
  #|GH_TOKEN, GITHUB_TOKEN (in order of precedence): an authentication token for
  #|`github.com` API requests.
  #|
  #|GH_ENTERPRISE_TOKEN, GITHUB_ENTERPRISE_TOKEN (in order of precedence): an
  #|authentication token for API requests to GitHub Enterprise.
  #|
  #|GH_HOST: make the request to a GitHub host other than `github.com`.

///|
const ISSUE_LIST_INTRO =
  #|List issues in a GitHub repository. By default, this only lists open issues.
  #|
  #|The search query syntax is documented here:
  #|<https://docs.github.com/en/search-github/searching-on-github/searching-issues-and-pull-requests>
  #|
  #|On supported GitHub hosts, advanced issue search syntax can be used in the
  #|`--search` query. For more information about advanced issue search, see:
  #|<https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/filtering-and-searching-issues-and-pull-requests#building-advanced-filters-for-issues>
  #|
  #|For more information about output formatting flags, see `gh help formatting`.

///|
const ISSUE_LIST_EXAMPLES =
  #|$ gh issue list --label "bug" --label "help wanted"
  #|$ gh issue list --author monalisa
  #|$ gh issue list --app dependabot
  #|$ gh issue list --assignee "@me"
  #|$ gh issue list --milestone "The big 1.0"
  #|$ gh issue list --search "error no:assignee sort:created-asc"
  #|$ gh issue list --state all
  #|$ gh issue list --type Bug

///|
const ISSUE_LIST_JSON_FIELDS =
  #|assignees, author, blockedBy, blocking, body, closed, closedAt,
  #|closedByPullRequestsReferences, comments, createdAt, id, isPinned, issueType,
  #|labels, milestone, number, parent, projectCards, projectItems, reactionGroups,
  #|state, stateReason, subIssues, subIssuesSummary, title, updatedAt, url

///|
const PR_LIST_INTRO =
  #|List pull requests in a GitHub repository. By default, this only lists open PRs.
  #|
  #|The search query syntax is documented here:
  #|<https://docs.github.com/en/search-github/searching-on-github/searching-issues-and-pull-requests>
  #|
  #|On supported GitHub hosts, advanced issue search syntax can be used in the
  #|`--search` query. For more information about advanced issue search, see:
  #|<https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/filtering-and-searching-issues-and-pull-requests#building-advanced-filters-for-issues>
  #|
  #|For more information about output formatting flags, see `gh help formatting`.

///|
const PR_LIST_EXAMPLES =
  #|# List PRs authored by you
  #|$ gh pr list --author "@me"
  #|
  #|# List PRs opened by a GitHub App such as Dependabot
  #|$ gh pr list --app dependabot
  #|
  #|# List PRs with a specific head branch name
  #|$ gh pr list --head "typo"
  #|
  #|# List only PRs with all of the given labels
  #|$ gh pr list --label bug --label "priority 1"
  #|
  #|# Filter PRs using search syntax
  #|$ gh pr list --search "status:success review:required"
  #|
  #|# Find a PR that introduced a given commit
  #|$ gh pr list --search "<SHA>" --state merged

///|
const PR_LIST_JSON_FIELDS =
  #|additions, assignees, author, autoMergeRequest, baseRefName, baseRefOid, body,
  #|changedFiles, closed, closedAt, closingIssuesReferences, comments, commits,
  #|createdAt, deletions, files, fullDatabaseId, headRefName, headRefOid,
  #|headRepository, headRepositoryOwner, id, isCrossRepository, isDraft, labels,
  #|latestReviews, maintainerCanModify, mergeCommit, mergeStateStatus, mergeable,
  #|mergedAt, mergedBy, milestone, number, potentialMergeCommit, projectCards,
  #|projectItems, reactionGroups, reviewDecision, reviewRequests, reviews, state,
  #|statusCheckRollup, title, updatedAt, url

///|
const ISSUE_INTRO =
  #|Work with GitHub issues.

///|
const ISSUE_EXAMPLES =
  #|$ gh issue list
  #|$ gh issue create --label bug
  #|$ gh issue view 123 --web

///|
const ISSUE_ARGUMENTS =
  #|An issue can be supplied as argument in any of the following formats:
  #|- by number, e.g. "123"; or
  #|- by URL, e.g. "https://github.com/OWNER/REPO/issues/123".

///|
const REPO_INTRO =
  #|Work with GitHub repositories.

///|
const REPO_EXAMPLES =
  #|$ gh repo create
  #|$ gh repo clone cli/cli
  #|$ gh repo view --web

///|
const REPO_ARGUMENTS =
  #|A repository can be supplied as an argument in any of the following formats:
  #|- "OWNER/REPO"
  #|- by URL, e.g. "https://github.com/OWNER/REPO"

///|
const MINTTY =
  #|MinTTY is the terminal emulator that comes by default with Git
  #|for Windows. It has known issues with gh's ability to prompt a
  #|user for input.
  #|
  #|There are a few workarounds to make gh work with MinTTY:
  #|
  #|- Reinstall Git for Windows, checking "Enable experimental support for pseudo consoles".
  #|
  #|- Use a different terminal emulator with Git for Windows like Windows Terminal.
  #|  You can run `C:\Program Files\Git\bin\bash.exe` from any terminal emulator to continue
  #|  using all of the tooling in Git For Windows without MinTTY.
  #|
  #|- Prefix invocations of gh with `winpty`, eg: `winpty gh auth login`.
  #|  NOTE: this can lead to some UI bugs.
