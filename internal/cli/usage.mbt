// Command metadata adapted from cli/cli v2.102.0.
// Copyright (c) 2019 GitHub Inc. See LICENSE.gh.txt.

///|
let allow_escape_sequences_help : OptionSpec = option(
  "allow-escape-sequences", "Allow printing terminal escape sequences",
)

///|
let template_help : OptionSpec = option(
  "template",
  "Format JSON output using a Go template; see \"gh help formatting\"",
  short='t',
  value="string",
)

///|
let json_help : OptionSpec = option(
  "json",
  "Output JSON with the specified fields",
  value="fields",
)

///|
let codespace_help : OptionSpec = option(
  "codespace",
  "Name of the codespace",
  short='c',
  value="string",
)

///|
let codespace_repo_option : OptionSpec = option(
  "repo",
  "Filter codespace selection by repository name (user/repo)",
  short='R',
  value="string",
)

///|
let repo_owner_help : OptionSpec = option(
  "repo-owner",
  "Filter codespace selection by repository owner (username or org)",
  value="string",
)

///|
let jq_help : OptionSpec = option(
  "jq",
  "Filter JSON output using a jq expression",
  short='q',
  value="expression",
)

///|
let yes_help : OptionSpec = option("yes", "Confirm deletion without prompting")

///|
let attach_help : OptionSpec = option(
  "attach",
  "Attach an image or video file, in '<file>#<image alt text>' format",
  value="file",
)

///|
let body_file_help : OptionSpec = option(
  "body-file",
  "Read body text from file (use \"-\" to read from standard input)",
  short='F',
  value="file",
)

///|
let app_help : OptionSpec = option(
  "app",
  "Filter by GitHub App author",
  value="string",
)

///|
let format_help : OptionSpec = option(
  "format",
  "Output format: {json}",
  value="string",
)

///|
let owner_help : OptionSpec = option(
  "owner",
  "Login of the owner. Use \"@me\" for the current user.",
  value="string",
)

///|
let skip_confirmation_option : OptionSpec = option(
  "yes",
  "Skip the confirmation prompt",
  short='y',
)

///|
let web_help : OptionSpec = option(
  "web",
  "Open the search query in the web browser",
  short='w',
)

///|
let search_repo_option : OptionSpec = option(
  "repo",
  "Filter on repository, in OWNER/REPO format",
  short='R',
  value="OWNER/REPO",
)

///|
fn synopsis(path : String) -> (String, Array[OptionSpec])? {
  let (suffix, opts) = match path {
    "browse" =>
      (
        " [<number> | <path> | <commit-sha>] [flags]",
        [
          option("actions", "Open repository actions", short='a'),
          option("blame", "Open blame view for a file"),
          option(
            "branch",
            "Select another branch by passing in the branch name",
            short='b',
            value="string",
          ),
          option(
            "commit",
            "Select another commit by passing in the commit SHA, default is the last commit",
            short='c',
            value="string[=\"last\"]",
          ),
          option(
            "no-browser",
            "Print destination URL instead of opening the browser",
            short='n',
          ),
          option("projects", "Open repository projects", short='p'),
          option("releases", "Open repository releases", short='r'),
          repo_option,
          option("settings", "Open repository settings", short='s'),
          option("wiki", "Open repository wiki", short='w'),
        ],
      )
    "api" => (" <endpoint> [flags]", api_options)
    "completion" =>
      (
        " -s <shell>",
        [
          option(
            "shell",
            "Shell type: {bash|zsh|fish|powershell}",
            short='s',
            value="string",
          ),
        ],
      )
    "licenses" => (" [flags]", [])
    "status" =>
      (
        " [flags]",
        [
          option(
            "exclude",
            "Comma separated list of repos to exclude in owner/name format",
            short='e',
            value="strings",
          ),
          option(
            "org",
            "Report status within an organization",
            short='o',
            value="string",
          ),
        ],
      )
    "auth login" => (" [flags]", login_options)
    "auth logout" =>
      (
        " [flags]",
        [
          option(
            "hostname",
            "The hostname of the GitHub instance to log out of",
            short='h',
            value="string",
          ),
          option("user", "The account to log out of", short='u', value="string"),
        ],
      )
    "auth refresh" => (" [flags]", refresh_options)
    "auth setup-git" =>
      (
        " [flags]",
        [
          option(
            "force",
            "Force setup even if the host is not known. Must be used in conjunction with --hostname",
            short='f',
            value="--hostname",
          ),
          option(
            "hostname",
            "The hostname to configure git for",
            short='h',
            value="string",
          ),
        ],
      )
    "auth status" =>
      (
        " [flags]",
        [
          option("active", "Display the active account only", short='a'),
          option(
            "hostname",
            "Check only a specific hostname's auth status",
            short='h',
            value="string",
          ),
          option(
            "jq",
            "Filter JSON output using a jq expression",
            value="expression",
          ),
          json_help,
          option("show-token", "Display the auth token", short='t'),
          option(
            "template",
            "Format JSON output using a Go template; see \"gh help formatting\"",
            value="string",
          ),
        ],
      )
    "auth switch" =>
      (
        " [flags]",
        [
          option(
            "hostname",
            "The hostname of the GitHub instance to switch account for",
            short='h',
            value="string",
          ),
          option("user", "The account to switch to", short='u', value="string"),
        ],
      )
    "auth token" =>
      (
        " [flags]",
        [
          option(
            "hostname",
            "The hostname of the GitHub instance authenticated with",
            short='h',
            value="string",
          ),
          option(
            "user",
            "The account to output the token for",
            short='u',
            value="string",
          ),
        ],
      )
    "codespace code" =>
      (
        " [flags]",
        [
          codespace_help,
          option("insiders", "Use the insiders version of Visual Studio Code"),
          codespace_repo_option,
          repo_owner_help,
          option("web", "Use the web version of Visual Studio Code", short='w'),
        ],
      )
    "codespace cp" =>
      (
        " [-e] [-r] [-- [<scp flags>...]] <sources>... <dest>",
        remote_options(copy=true),
      )
    "codespace create" =>
      (
        " [flags]",
        [
          option("branch", "Repository branch", short='b', value="string"),
          option(
            "default-permissions", "Do not prompt to accept additional permissions requested by the codespace",
          ),
          option(
            "devcontainer-path",
            "Path to the devcontainer.json file to use when creating codespace",
            value="string",
          ),
          option(
            "display-name",
            "Display name for the codespace (48 characters or less)",
            short='d',
            value="string",
          ),
          option(
            "idle-timeout",
            "Allowed inactivity before codespace is stopped, e.g. \"10m\", \"1h\"",
            value="duration",
          ),
          option(
            "location",
            "Location: {EastUs|SouthEastAsia|WestEurope|WestUs2} (determined automatically if not provided)",
            short='l',
            value="string",
          ),
          option(
            "machine",
            "Hardware specifications for the VM",
            short='m',
            value="string",
          ),
          option(
            "repo",
            "Repository name with owner: user/repo",
            short='R',
            value="string",
          ),
          option(
            "retention-period",
            "Allowed time after shutting down before the codespace is automatically deleted (maximum 30 days), e.g. \"1h\", \"72h\"",
            value="duration",
          ),
          option(
            "status",
            "Show status of post-create command and dotfiles",
            short='s',
          ),
          option(
            "web",
            "Create codespace from browser, cannot be used with --display-name, --idle-timeout, or --retention-period",
            short='w',
          ),
        ],
      )
    "codespace delete" =>
      (
        " [flags]",
        [
          option("all", "Delete all codespaces"),
          codespace_help,
          option("days", "Delete codespaces older than N days", value="N"),
          option(
            "force",
            "Skip confirmation for codespaces that contain unsaved changes",
            short='f',
          ),
          option(
            "org",
            "The login handle of the organization (admin-only)",
            short='o',
            value="login",
          ),
          codespace_repo_option,
          repo_owner_help,
          option(
            "user",
            "The username to delete codespaces for (used with --org)",
            short='u',
            value="username",
          ),
        ],
      )
    "codespace edit" =>
      (
        " [flags]",
        [
          codespace_help,
          option(
            "display-name",
            "Set the display name",
            short='d',
            value="string",
          ),
          option(
            "machine",
            "Set hardware specifications for the VM",
            short='m',
            value="string",
          ),
          codespace_repo_option,
          repo_owner_help,
        ],
      )
    "codespace jupyter" =>
      (" [flags]", [codespace_help, codespace_repo_option, repo_owner_help])
    "codespace list" =>
      (
        " [flags]",
        [
          jq_help,
          json_help,
          option(
            "limit",
            "Maximum number of codespaces to list (default 30)",
            short='L',
            value="int",
          ),
          option(
            "org",
            "The login handle of the organization to list codespaces for (admin-only)",
            short='o',
            value="login",
          ),
          option(
            "repo",
            "Repository name with owner: user/repo",
            short='R',
            value="string",
          ),
          template_help,
          option(
            "user",
            "The username to list codespaces for (used with --org)",
            short='u',
            value="username",
          ),
          option(
            "web",
            "List codespaces in the web browser, cannot be used with --user or --org",
            short='w',
          ),
        ],
      )
    "codespace logs" =>
      (
        " [flags]",
        [
          codespace_help,
          option("follow", "Tail and follow the logs", short='f'),
          codespace_repo_option,
          repo_owner_help,
        ],
      )
    "codespace rebuild" =>
      (
        " [flags]",
        [
          codespace_help,
          option("full", "Perform a full rebuild"),
          codespace_repo_option,
          repo_owner_help,
        ],
      )
    "codespace ssh" =>
      (
        " [<flags>...] [-- <ssh-flags>...] [<command>]",
        remote_options(copy=false),
      )
    "codespace stop" =>
      (
        " [flags]",
        [
          codespace_help,
          option(
            "org",
            "The login handle of the organization (admin-only)",
            short='o',
            value="login",
          ),
          codespace_repo_option,
          repo_owner_help,
          option(
            "user",
            "The username to stop codespace for (used with --org)",
            short='u',
            value="username",
          ),
        ],
      )
    "codespace view" =>
      (
        " [flags]",
        [
          codespace_help, jq_help, json_help, codespace_repo_option, repo_owner_help,
          template_help,
        ],
      )
    "discussion create" =>
      (
        " [flags]",
        [
          option("body", "Body for the discussion", short='b', value="string"),
          option(
            "body-file",
            "Read body text from file (use \"-\" to read from stdin)",
            short='F',
            value="string",
          ),
          option(
            "category",
            "Category name or slug for the discussion",
            short='c',
            value="string",
          ),
          option(
            "label",
            "Labels to apply to the discussion",
            short='l',
            value="strings",
          ),
          repo_option,
          option("title", "Title for the discussion", short='t', value="string"),
        ],
      )
    "discussion list" =>
      (
        " [flags]",
        [
          option("after", "Cursor for the next page of results", value="string"),
          option("answered", "Filter by answered state"),
          option("author", "Filter by author", short='A', value="string"),
          option(
            "category",
            "Filter by category name or slug",
            short='c',
            value="string",
          ),
          jq_help,
          json_help,
          option("label", "Filter by label", short='l', value="strings"),
          option(
            "limit",
            "Maximum number of discussions to fetch (default 30)",
            short='L',
            value="int",
          ),
          option(
            "order",
            "Order of results: {asc|desc} (default \"desc\")",
            value="string",
          ),
          repo_option,
          option(
            "search",
            "Search discussions with query",
            short='S',
            value="query",
          ),
          option(
            "sort",
            "Sort by field: {created|updated} (default \"updated\")",
            value="string",
          ),
          option(
            "state",
            "Filter by state: {open|closed|all} (default \"open\")",
            short='s',
            value="string",
          ),
          template_help,
          option("web", "List discussions in the web browser", short='w'),
        ],
      )
    "discussion comment" =>
      (
        " {<number> | <discussion-url> | <comment-id> | <comment-url>} [flags]",
        [
          option("body", "Comment body text", short='b', value="string"),
          option(
            "body-file",
            "Read body text from file (use \"-\" to read from standard input)",
            short='F',
            value="string",
          ),
          option("delete", "Delete the specified comment"),
          option("edit", "Edit the specified comment"),
          repo_option,
          option("yes", "Skip the delete confirmation prompt"),
        ],
      )
    "discussion edit" =>
      (
        " {<number> | <discussion-url>} [flags]",
        [
          option("add-label", "Add labels by name", value="name"),
          option(
            "body",
            "New body for the discussion",
            short='b',
            value="string",
          ),
          option(
            "body-file",
            "Read body text from file (use \"-\" to read from standard input)",
            short='F',
            value="string",
          ),
          option(
            "category",
            "New category name or slug for the discussion",
            short='c',
            value="string",
          ),
          option("remove-label", "Remove labels by name", value="name"),
          repo_option,
          option(
            "title",
            "New title for the discussion",
            short='t',
            value="string",
          ),
        ],
      )
    "discussion view" =>
      (
        " {<number> | <discussion-url> | <comment-id> | <comment-url>} [flags]",
        [
          option("after", "Cursor for the next page", value="string"),
          option("comments", "View discussion comments", short='c'),
          jq_help,
          json_help,
          option(
            "limit",
            "Maximum number of comments or replies to fetch (default 30)",
            short='L',
            value="int",
          ),
          option(
            "order",
            "Order of comments or replies: {oldest|newest} (default \"newest\")",
            value="string",
          ),
          repo_option,
          template_help,
          option("web", "Open a discussion in the browser", short='w'),
        ],
      )
    "gist clone" => (" <gist> [<directory>] [-- <gitflags>...]", [])
    "gist create" =>
      (
        " [<filename>... | <pattern>... | -] [flags]",
        [
          option(
            "desc",
            "A description for this gist",
            short='d',
            value="string",
          ),
          option(
            "filename",
            "Provide a filename to be used when reading from standard input",
            short='f',
            value="string",
          ),
          option(
            "public",
            "List the gist publicly (default \"secret\")",
            short='p',
          ),
          option("web", "Open the web browser with created gist", short='w'),
        ],
      )
    "gist delete" => (" {<id> | <url>} [flags]", [yes_help])
    "gist edit" =>
      (
        " {<id> | <url>} [<filename>] [flags]",
        [
          option("add", "Add a new file to the gist", short='a', value="string"),
          option(
            "desc",
            "New description for the gist",
            short='d',
            value="string",
          ),
          option("filename", "Select a file to edit", short='f', value="string"),
          option(
            "remove",
            "Remove a file from the gist",
            short='r',
            value="string",
          ),
        ],
      )
    "gist list" =>
      (
        " [flags]",
        [
          option(
            "filter",
            "Filter gists using a regular expression",
            value="expression",
          ),
          option(
            "include-content", "Include gists' file content when filtering",
          ),
          option(
            "limit",
            "Maximum number of gists to fetch (default 10)",
            short='L',
            value="int",
          ),
          option("public", "Show only public gists"),
          option("secret", "Show only secret gists"),
        ],
      )
    "gist rename" =>
      (" {<id> | <url>} <old-filename> <new-filename> [flags]", [])
    "gist view" =>
      (
        " [<id> | <url>] [flags]",
        [
          allow_escape_sequences_help,
          option(
            "filename",
            "Display a single file from the gist",
            short='f',
            value="string",
          ),
          option("files", "List file names from the gist"),
          option(
            "raw",
            "Print raw instead of rendered gist contents",
            short='r',
          ),
          option("web", "Open gist in the browser", short='w'),
        ],
      )
    "issue create" =>
      (
        " [flags]",
        [
          option(
            "assignee",
            "Assign people by their login. Use \"@me\" to self-assign.",
            short='a',
            value="login",
          ),
          attach_help,
          option(
            "blocked-by",
            "Mark the new issue as blocked by these issue numbers or URLs",
            value="numbers",
          ),
          option(
            "blocking",
            "Mark the new issue as blocking these issue numbers or URLs",
            value="numbers",
          ),
          option(
            "body",
            "Supply a body. Will prompt for one otherwise.",
            short='b',
            value="string",
          ),
          body_file_help,
          option(
            "editor",
            "Skip prompts and open the text editor to write the title and body in. The first line is the title and the remaining text is the body.",
            short='e',
          ),
          option("label", "Add labels by name", short='l', value="name"),
          option(
            "milestone",
            "Add the issue to a milestone by name",
            short='m',
            value="name",
          ),
          option(
            "parent",
            "Add the new issue as a sub-issue of the specified parent number or URL",
            value="number",
          ),
          option(
            "project",
            "Add the issue to projects by title",
            short='p',
            value="title",
          ),
          option(
            "recover",
            "Recover input from a failed run of create",
            value="string",
          ),
          option(
            "template",
            "Template name to use as starting body text",
            short='T',
            value="name",
          ),
          option(
            "title",
            "Supply a title. Will prompt for one otherwise.",
            short='t',
            value="string",
          ),
          option("type", "Set the issue type by name", value="name"),
          option("web", "Open the browser to create an issue", short='w'),
        ],
      )
    "issue list" => (" [flags]", ticket_options(false))
    "issue status" => (" [flags]", [jq_help, json_help, template_help])
    "issue close" =>
      (
        " {<number> | <url>} [flags]",
        [
          option(
            "comment",
            "Leave a closing comment",
            short='c',
            value="string",
          ),
          option(
            "duplicate-of",
            "Mark as duplicate of another issue by number or URL",
            value="string",
          ),
          option(
            "reason",
            "Reason for closing: {completed|not planned|duplicate}",
            short='r',
            value="string",
          ),
        ],
      )
    "issue comment" =>
      (
        " {<number> | <url>} [flags]",
        [
          attach_help,
          option("body", "The comment body text", short='b', value="text"),
          body_file_help,
          option(
            "create-if-none", "Create a new comment if no comments are found. Can be used only with --edit-last",
          ),
          option("delete-last", "Delete the last comment of the current user"),
          option("edit-last", "Edit the last comment of the current user"),
          option(
            "editor",
            "Skip prompts and open the text editor to write the body in",
            short='e',
          ),
          option("web", "Open the web browser to write the comment", short='w'),
          option(
            "yes", "Skip the delete confirmation prompt when --delete-last is provided",
          ),
        ],
      )
    "issue delete" => (" {<number> | <url>} [flags]", [yes_help])
    "issue develop" =>
      (
        " {<number> | <url>} [flags]",
        [
          option(
            "base",
            "Name of the remote branch you want to make your new branch from",
            short='b',
            value="string",
          ),
          option(
            "branch-repo",
            "Name or URL of the repository where you want to create your new branch",
            value="string",
          ),
          option("checkout", "Checkout the branch after creating it", short='c'),
          option("list", "List linked branches for the issue", short='l'),
          option(
            "name",
            "Name of the branch to create",
            short='n',
            value="string",
          ),
          option(
            "worktree",
            "Check out the branch into a worktree at the given path",
            value="path",
          ),
        ],
      )
    "issue edit" =>
      (
        " {<numbers> | <urls>} [flags]",
        [
          option(
            "add-assignee",
            "Add assigned users by their login. Use \"@me\" to assign yourself, or \"@copilot\" to assign Copilot.",
            value="login",
          ),
          option(
            "add-blocked-by",
            "Add 'blocked by' relationships by issue number or URL",
            value="number",
          ),
          option(
            "add-blocking",
            "Add 'blocking' relationships by issue number or URL",
            value="number",
          ),
          option("add-label", "Add labels by name", value="name"),
          option(
            "add-project",
            "Add the issue to projects by title",
            value="title",
          ),
          option(
            "add-sub-issue",
            "Add sub-issues by number or URL",
            value="number",
          ),
          attach_help,
          option("body", "Set the new body.", short='b', value="string"),
          body_file_help,
          option(
            "milestone",
            "Edit the milestone the issue belongs to by name",
            short='m',
            value="name",
          ),
          option(
            "parent",
            "Set the parent issue by number or URL",
            value="number",
          ),
          option(
            "remove-assignee",
            "Remove assigned users by their login. Use \"@me\" to unassign yourself, or \"@copilot\" to unassign Copilot.",
            value="login",
          ),
          option(
            "remove-blocked-by",
            "Remove 'blocked by' relationships by issue number or URL",
            value="number",
          ),
          option(
            "remove-blocking",
            "Remove 'blocking' relationships by issue number or URL",
            value="number",
          ),
          option("remove-label", "Remove labels by name", value="name"),
          option(
            "remove-milestone", "Remove the milestone association from the issue",
          ),
          option("remove-parent", "Remove the parent issue"),
          option(
            "remove-project",
            "Remove the issue from projects by title",
            value="title",
          ),
          option(
            "remove-sub-issue",
            "Remove sub-issues by number or URL",
            value="number",
          ),
          option("remove-type", "Remove the issue type from the issue"),
          option("title", "Set the new title.", short='t', value="string"),
          option("type", "Set the issue type by name", value="name"),
        ],
      )
    "issue lock" =>
      (
        " {<number> | <url>} [flags]",
        [
          option(
            "reason",
            "Optional reason for locking conversation (off_topic, resolved, spam, too_heated).",
            short='r',
            value="string",
          ),
        ],
      )
    "issue pin" => (" {<number> | <url>} [flags]", [])
    "issue reopen" =>
      (
        " {<number> | <url>} [flags]",
        [
          option(
            "comment",
            "Add a reopening comment",
            short='c',
            value="string",
          ),
        ],
      )
    "issue transfer" => (" {<number> | <url>} <destination-repo> [flags]", [])
    "issue unlock" => (" {<number> | <url>} [flags]", [])
    "issue unpin" => (" {<number> | <url>} [flags]", [])
    "issue view" =>
      (
        " {<number> | <url>} [flags]",
        [
          option("comments", "View issue comments", short='c'),
          jq_help,
          json_help,
          template_help,
          option("web", "Open an issue in the browser", short='w'),
        ],
      )
    "org list" =>
      (
        " [flags]",
        [
          option(
            "limit",
            "Maximum number of organizations to list (default 30)",
            short='L',
            value="int",
          ),
        ],
      )
    "pr create" =>
      (
        " [flags]",
        [
          option(
            "assignee",
            "Assign people by their login. Use \"@me\" to self-assign.",
            short='a',
            value="login",
          ),
          attach_help,
          option(
            "base",
            "The branch into which you want your code merged",
            short='B',
            value="branch",
          ),
          option("body", "Body for the pull request", short='b', value="string"),
          body_file_help,
          option("draft", "Mark pull request as a draft", short='d'),
          option(
            "dry-run", "Print details instead of creating the PR. May still push git changes.",
          ),
          option(
            "editor",
            "Skip prompts and open the text editor to write the title and body in. The first line is the title and the remaining text is the body.",
            short='e',
          ),
          option("fill", "Use commit info for title and body", short='f'),
          option("fill-first", "Use first commit info for title and body"),
          option("fill-verbose", "Use commits msg+body for description"),
          option(
            "head",
            "The branch that contains commits for your pull request (default [current branch])",
            short='H',
            value="branch",
          ),
          option("label", "Add labels by name", short='l', value="name"),
          option(
            "milestone",
            "Add the pull request to a milestone by name",
            short='m',
            value="name",
          ),
          option(
            "no-maintainer-edit", "Disable maintainer's ability to modify pull request",
          ),
          option(
            "project",
            "Add the pull request to projects by title",
            short='p',
            value="title",
          ),
          option(
            "recover",
            "Recover input from a failed run of create",
            value="string",
          ),
          option(
            "reviewer",
            "Request reviews from people or teams by their handle",
            short='r',
            value="handle",
          ),
          option(
            "template",
            "Template file to use as starting body text",
            short='T',
            value="file",
          ),
          option(
            "title",
            "Title for the pull request",
            short='t',
            value="string",
          ),
          option(
            "web",
            "Open the web browser to create a pull request",
            short='w',
          ),
        ],
      )
    "pr list" => (" [flags]", ticket_options(true))
    "pr status" =>
      (
        " [flags]",
        [
          option(
            "conflict-status",
            "Display the merge conflict status of each pull request",
            short='c',
          ),
          jq_help,
          json_help,
          template_help,
        ],
      )
    "pr checkout" =>
      (
        " [<number> | <url> | <branch>] [flags]",
        [
          option(
            "branch",
            "Local branch name to use (default [the name of the head branch])",
            short='b',
            value="string",
          ),
          option("detach", "Checkout PR with a detached HEAD"),
          option(
            "force",
            "Reset the existing local branch to the latest state of the pull request",
            short='f',
          ),
          option("recurse-submodules", "Update all submodules after checkout"),
          option(
            "worktree",
            "Check out the pull request into a worktree at the given path",
            value="path",
          ),
        ],
      )
    "pr checks" =>
      (
        " [<number> | <url> | <branch>] [flags]",
        [
          option("fail-fast", "Exit watch mode on first check failure"),
          option(
            "interval",
            "Refresh interval in seconds in watch mode (default 10)",
            short='i',
            value="int",
          ),
          jq_help,
          json_help,
          option("required", "Only show checks that are required"),
          template_help,
          option("watch", "Watch checks until they finish"),
          option(
            "web",
            "Open the web browser to show details about checks",
            short='w',
          ),
        ],
      )
    "pr close" =>
      (
        " {<number> | <url> | <branch>} [flags]",
        [
          option(
            "comment",
            "Leave a closing comment",
            short='c',
            value="string",
          ),
          option(
            "delete-branch",
            "Delete the local and remote branch after close",
            short='d',
          ),
        ],
      )
    "pr comment" =>
      (
        " [<number> | <url> | <branch>] [flags]",
        [
          attach_help,
          option("body", "The comment body text", short='b', value="text"),
          body_file_help,
          option(
            "create-if-none", "Create a new comment if no comments are found. Can be used only with --edit-last",
          ),
          option("delete-last", "Delete the last comment of the current user"),
          option("edit-last", "Edit the last comment of the current user"),
          option(
            "editor",
            "Skip prompts and open the text editor to write the body in",
            short='e',
          ),
          option("web", "Open the web browser to write the comment", short='w'),
          option(
            "yes", "Skip the delete confirmation prompt when --delete-last is provided",
          ),
        ],
      )
    "pr diff" =>
      (
        " [<number> | <url> | <branch>] [flags]",
        [
          allow_escape_sequences_help,
          option(
            "color",
            "Use color in diff output: {always|never|auto} (default \"auto\")",
            value="string",
          ),
          option(
            "exclude",
            "Exclude files matching glob patterns from the diff",
            short='e',
            value="patterns",
          ),
          option("name-only", "Display only names of changed files"),
          option("patch", "Display diff in patch format"),
          option("web", "Open the pull request diff in the browser", short='w'),
        ],
      )
    "pr edit" =>
      (
        " [<number> | <url> | <branch>] [flags]",
        [
          option(
            "add-assignee",
            "Add assigned users by their login. Use \"@me\" to assign yourself, or \"@copilot\" to assign Copilot.",
            value="login",
          ),
          option("add-label", "Add labels by name", value="name"),
          option(
            "add-project",
            "Add the pull request to projects by title",
            value="title",
          ),
          option(
            "add-reviewer",
            "Add or re-request reviewers by their login. Use \"@copilot\" to request review from Copilot.",
            value="login",
          ),
          attach_help,
          option(
            "base",
            "Change the base branch for this pull request",
            short='B',
            value="branch",
          ),
          option("body", "Set the new body.", short='b', value="string"),
          body_file_help,
          option(
            "milestone",
            "Edit the milestone the pull request belongs to by name",
            short='m',
            value="name",
          ),
          option(
            "remove-assignee",
            "Remove assigned users by their login. Use \"@me\" to unassign yourself, or \"@copilot\" to unassign Copilot.",
            value="login",
          ),
          option("remove-label", "Remove labels by name", value="name"),
          option(
            "remove-milestone", "Remove the milestone association from the pull request",
          ),
          option(
            "remove-project",
            "Remove the pull request from projects by title",
            value="title",
          ),
          option(
            "remove-reviewer",
            "Remove reviewers by their login. Use \"@copilot\" to remove review request from Copilot.",
            value="login",
          ),
          option("title", "Set the new title.", short='t', value="string"),
        ],
      )
    "pr lock" =>
      (
        " {<number> | <url>} [flags]",
        [
          option(
            "reason",
            "Optional reason for locking conversation (off_topic, resolved, spam, too_heated).",
            short='r',
            value="string",
          ),
        ],
      )
    "pr merge" =>
      (
        " [<number> | <url> | <branch>] [flags]",
        [
          option(
            "admin", "Use administrator privileges to merge a pull request that does not meet requirements",
          ),
          option(
            "author-email",
            "Email text for merge commit author",
            short='A',
            value="text",
          ),
          option(
            "auto", "Automatically merge only after necessary requirements are met",
          ),
          option(
            "body",
            "Body text for the merge commit",
            short='b',
            value="text",
          ),
          body_file_help,
          option(
            "delete-branch",
            "Delete the local and remote branch after merge",
            short='d',
          ),
          option("disable-auto", "Disable auto-merge for this pull request"),
          option(
            "match-head-commit",
            "Commit SHA that the pull request head must match to allow merge",
            value="SHA",
          ),
          option("merge", "Merge the commits with the base branch", short='m'),
          option("rebase", "Rebase the commits onto the base branch", short='r'),
          option(
            "squash",
            "Squash the commits into one commit and merge it into the base branch",
            short='s',
          ),
          option(
            "subject",
            "Subject text for the merge commit",
            short='t',
            value="text",
          ),
        ],
      )
    "pr ready" =>
      (
        " [<number> | <url> | <branch>] [flags]",
        [option("undo", "Convert a pull request to \"draft\"")],
      )
    "pr reopen" =>
      (
        " {<number> | <url> | <branch>} [flags]",
        [
          option(
            "comment",
            "Add a reopening comment",
            short='c',
            value="string",
          ),
        ],
      )
    "pr revert" =>
      (
        " {<number> | <url> | <branch>} [flags]",
        [
          option(
            "body",
            "Body for the revert pull request",
            short='b',
            value="string",
          ),
          body_file_help,
          option("draft", "Mark revert pull request as a draft", short='d'),
          option(
            "title",
            "Title for the revert pull request",
            short='t',
            value="string",
          ),
        ],
      )
    "pr review" =>
      (
        " [<number> | <url> | <branch>] [flags]",
        [
          option("approve", "Approve pull request", short='a'),
          option(
            "body",
            "Specify the body of a review",
            short='b',
            value="string",
          ),
          body_file_help,
          option("comment", "Comment on a pull request", short='c'),
          option(
            "request-changes",
            "Request changes on a pull request",
            short='r',
          ),
        ],
      )
    "pr unlock" => (" {<number> | <url>} [flags]", [])
    "pr update-branch" =>
      (
        " [<number> | <url> | <branch>] [flags]",
        [
          option(
            "rebase", "Update PR branch by rebasing on top of latest base branch",
          ),
        ],
      )
    "pr view" =>
      (
        " [<number> | <url> | <branch>] [flags]",
        [
          option("comments", "View pull request comments", short='c'),
          jq_help,
          json_help,
          template_help,
          option("web", "Open a pull request in the browser", short='w'),
        ],
      )
    "project close" =>
      (
        " [<number>] [flags]",
        [
          format_help,
          jq_help,
          owner_help,
          template_help,
          option("undo", "Reopen a closed project"),
        ],
      )
    "project copy" =>
      (
        " [<number>] [flags]",
        [
          option("drafts", "Include draft issues when copying"),
          format_help,
          jq_help,
          option(
            "source-owner",
            "Login of the source owner. Use \"@me\" for the current user.",
            value="string",
          ),
          option(
            "target-owner",
            "Login of the target owner. Use \"@me\" for the current user.",
            value="string",
          ),
          template_help,
          option("title", "Title for the new project", value="string"),
        ],
      )
    "project create" =>
      (
        " [flags]",
        [
          format_help,
          jq_help,
          owner_help,
          template_help,
          option("title", "Title for the project", value="string"),
        ],
      )
    "project delete" =>
      (" [<number>] [flags]", [format_help, jq_help, owner_help, template_help])
    "project edit" =>
      (
        " [<number>] [flags]",
        [
          option(
            "description",
            "New description of the project",
            short='d',
            value="string",
          ),
          format_help,
          jq_help,
          owner_help,
          option("readme", "New readme for the project", value="string"),
          template_help,
          option("title", "New title for the project", value="string"),
          option(
            "visibility",
            "Change project visibility: {PUBLIC|PRIVATE}",
            value="string",
          ),
        ],
      )
    "project field-create" =>
      (
        " [<number>] [flags]",
        [
          option(
            "data-type",
            "DataType of the new field.: {TEXT|SINGLE_SELECT|DATE|NUMBER}",
            value="string",
          ),
          format_help,
          jq_help,
          option("name", "Name of the new field", value="string"),
          owner_help,
          option(
            "single-select-options",
            "Options for SINGLE_SELECT data type",
            value="strings",
          ),
          template_help,
        ],
      )
    "project field-delete" =>
      (
        " [flags]",
        [
          format_help,
          option("id", "ID of the field to delete", value="string"),
          jq_help,
          template_help,
        ],
      )
    "project field-list" =>
      (
        " [<number>] [flags]",
        [
          format_help,
          jq_help,
          option(
            "limit",
            "Maximum number of fields to fetch (default 30)",
            short='L',
            value="int",
          ),
          owner_help,
          template_help,
        ],
      )
    "project item-add" =>
      (
        " [<number>] [flags]",
        [
          format_help,
          jq_help,
          owner_help,
          template_help,
          option(
            "url",
            "URL of the issue or pull request to add to the project",
            value="string",
          ),
        ],
      )
    "project item-archive" =>
      (
        " [<number>] [flags]",
        [
          format_help,
          option("id", "ID of the item to archive", value="string"),
          jq_help,
          owner_help,
          template_help,
          option("undo", "Unarchive an item"),
        ],
      )
    "project item-create" =>
      (
        " [<number>] [flags]",
        [
          option("body", "Body for the draft issue", value="string"),
          format_help,
          jq_help,
          owner_help,
          template_help,
          option("title", "Title for the draft issue", value="string"),
        ],
      )
    "project item-delete" =>
      (
        " [<number>] [flags]",
        [
          format_help,
          option("id", "ID of the item to delete", value="string"),
          jq_help,
          owner_help,
          template_help,
        ],
      )
    "project item-edit" =>
      (
        " [<number>] [flags]",
        [
          option("body", "Body of the draft issue item", value="string"),
          option("clear", "Remove field value"),
          option(
            "date",
            "Date value for the field (YYYY-MM-DD)",
            value="string",
          ),
          option("field", "Name of the field to update", value="string"),
          option("field-id", "ID of the field to update", value="string"),
          format_help,
          option("id", "ID of the item to edit", value="string"),
          option(
            "iteration-id",
            "ID of the iteration value to set on the field",
            value="string",
          ),
          jq_help,
          option("number", "Number value for the field", value="float"),
          owner_help,
          option(
            "project-id",
            "ID of the project to which the field belongs to",
            value="string",
          ),
          option(
            "single-select-option-id",
            "ID of the single select option value to set on the field",
            value="string",
          ),
          template_help,
          option("text", "Text value for the field", value="string"),
          option("title", "Title of the draft issue item", value="string"),
          option(
            "url",
            "URL of the issue or pull request whose project item to edit",
            value="string",
          ),
          option(
            "value",
            "Value to set on the field named by --field",
            value="--field",
          ),
        ],
      )
    "project item-list" =>
      (
        " [<number>] [flags]",
        [
          option(
            "field",
            "Name of a field to show as an extra column",
            value="stringArray",
          ),
          option(
            "field-id",
            "ID of a field to show as an extra column",
            value="stringArray",
          ),
          format_help,
          jq_help,
          option(
            "limit",
            "Maximum number of items to fetch (default 30)",
            short='L',
            value="int",
          ),
          option(
            "owner",
            "Login of the owner. Use \"@me\" for the current user",
            value="string",
          ),
          option(
            "query",
            "Filter items using the Projects filter syntax, e.g. \"assignee:octocat -status:Done\"",
            value="string",
          ),
          template_help,
        ],
      )
    "project link" =>
      (
        " [<number>] [flags]",
        [
          owner_help,
          option(
            "repo",
            "The repository to be linked to this project",
            short='R',
            value="string",
          ),
          option(
            "team",
            "The team to be linked to this project",
            short='T',
            value="string",
          ),
        ],
      )
    "project list" =>
      (
        " [flags]",
        [
          option("closed", "Include closed projects"),
          format_help,
          jq_help,
          option(
            "limit",
            "Maximum number of projects to fetch (default 30)",
            short='L',
            value="int",
          ),
          option("owner", "Login of the owner", value="string"),
          template_help,
          option("web", "Open projects list in the browser", short='w'),
        ],
      )
    "project mark-template" =>
      (
        " [<number>] [flags]",
        [
          format_help,
          jq_help,
          option("owner", "Login of the org owner.", value="string"),
          template_help,
          option("undo", "Unmark the project as a template."),
        ],
      )
    "project unlink" =>
      (
        " [<number>] [flags]",
        [
          owner_help,
          option(
            "repo",
            "The repository to be unlinked from this project",
            short='R',
            value="string",
          ),
          option(
            "team",
            "The team to be unlinked from this project",
            short='T',
            value="string",
          ),
        ],
      )
    "project view" =>
      (
        " [<number>] [flags]",
        [
          format_help,
          jq_help,
          owner_help,
          template_help,
          option("web", "Open a project in the browser", short='w'),
        ],
      )
    "release create" =>
      (
        " [<tag>] [<filename>... | <pattern>...]",
        [
          option(
            "discussion-category",
            "Start a discussion in the specified category",
            value="string",
          ),
          option(
            "draft",
            "Save the release as a draft instead of publishing it",
            short='d',
          ),
          option(
            "fail-on-no-commits", "Fail if there are no commits since the last release (no impact on the first release)",
          ),
          option(
            "generate-notes", "Automatically generate title and notes for the release via GitHub Release Notes API",
          ),
          option(
            "latest", "Mark this release as \"Latest\" (default [automatic based on date and version]). --latest=false to explicitly NOT set as latest",
          ),
          option("notes", "Release notes", short='n', value="string"),
          option(
            "notes-file",
            "Read release notes from file (use \"-\" to read from standard input)",
            short='F',
            value="file",
          ),
          option(
            "notes-from-tag", "Fetch notes from the tag annotation or message of commit associated with tag",
          ),
          option(
            "notes-start-tag",
            "Tag to use as the starting point for generating release notes",
            value="string",
          ),
          option("prerelease", "Mark the release as a prerelease", short='p'),
          option(
            "target",
            "Target branch or full commit SHA (default [main branch])",
            value="branch",
          ),
          option("title", "Release title", short='t', value="string"),
          option(
            "verify-tag", "Abort in case the git tag doesn't already exist in the remote repository",
          ),
        ],
      )
    "release list" =>
      (
        " [flags]",
        [
          option("exclude-drafts", "Exclude draft releases"),
          option("exclude-pre-releases", "Exclude pre-releases"),
          jq_help,
          json_help,
          option(
            "limit",
            "Maximum number of items to fetch (default 30)",
            short='L',
            value="int",
          ),
          option(
            "order",
            "Order of releases returned: {asc|desc} (default \"desc\")",
            short='O',
            value="string",
          ),
          template_help,
        ],
      )
    "release delete" =>
      (
        " <tag> [flags]",
        [
          option(
            "cleanup-tag", "Delete the specified tag in addition to its release",
          ),
          skip_confirmation_option,
        ],
      )
    "release delete-asset" =>
      (" <tag> <asset-name> [flags]", [skip_confirmation_option])
    "release download" => (" [<tag>] [flags]", download_options)
    "release edit" =>
      (
        " <tag>",
        [
          option(
            "discussion-category",
            "Start a discussion in the specified category when publishing a draft",
            value="string",
          ),
          option(
            "draft", "Save the release as a draft instead of publishing it",
          ),
          option("latest", "Explicitly mark the release as \"Latest\""),
          option("notes", "Release notes", short='n', value="string"),
          option(
            "notes-file",
            "Read release notes from file (use \"-\" to read from standard input)",
            short='F',
            value="file",
          ),
          option("prerelease", "Mark the release as a prerelease"),
          option("tag", "The name of the tag", value="string"),
          option(
            "target",
            "Target branch or full commit SHA (default [main branch])",
            value="branch",
          ),
          option("title", "Release title", short='t', value="string"),
          option(
            "verify-tag", "Abort in case the git tag doesn't already exist in the remote repository",
          ),
        ],
      )
    "release upload" =>
      (
        " <tag> <files>... [flags]",
        [
          option(
            "clobber", "Delete and re-upload existing assets of the same name",
          ),
        ],
      )
    "release verify" =>
      (" [<tag>] [flags]", [format_help, jq_help, template_help])
    "release verify-asset" =>
      (" [<tag>] <file-path> [flags]", [format_help, jq_help, template_help])
    "release view" =>
      (
        " [<tag>] [flags]",
        [
          jq_help,
          json_help,
          template_help,
          option("web", "Open the release in the browser", short='w'),
        ],
      )
    "repo create" =>
      (
        " [<name>] [flags]",
        [
          option("add-readme", "Add a README file to the new repository"),
          option(
            "clone",
            "Clone the new repository to the current directory",
            short='c',
          ),
          option(
            "description",
            "Description of the repository",
            short='d',
            value="string",
          ),
          option("disable-issues", "Disable issues in the new repository"),
          option("disable-wiki", "Disable wiki in the new repository"),
          option(
            "gitignore",
            "Specify a gitignore template for the repository",
            short='g',
            value="string",
          ),
          option("homepage", "Repository home page URL", short='h', value="URL"),
          option(
            "include-all-branches", "Include all branches from template repository",
          ),
          option("internal", "Make the new repository internal"),
          option(
            "license",
            "Specify an Open Source License for the repository",
            short='l',
            value="string",
          ),
          option("private", "Make the new repository private"),
          option("public", "Make the new repository public"),
          option("push", "Push local commits to the new repository"),
          option(
            "remote",
            "Specify remote name for the new repository",
            short='r',
            value="string",
          ),
          option(
            "source",
            "Specify path to local repository to use as source",
            short='s',
            value="string",
          ),
          option(
            "team",
            "The name of the organization team to be granted access",
            short='t',
            value="name",
          ),
          option(
            "template",
            "Make the new repository based on a template repository",
            short='p',
            value="repository",
          ),
        ],
      )
    "repo list" =>
      (
        " [<owner>] [flags]",
        [
          option("archived", "Show only archived repositories"),
          option("fork", "Show only forks"),
          jq_help,
          json_help,
          option(
            "language",
            "Filter by primary coding language",
            short='l',
            value="string",
          ),
          option(
            "limit",
            "Maximum number of repositories to list (default 30)",
            short='L',
            value="int",
          ),
          option("no-archived", "Omit archived repositories"),
          option("source", "Show only non-forks"),
          template_help,
          option("topic", "Filter by topic", value="strings"),
          option(
            "visibility",
            "Filter by repository visibility: {public|private|internal}",
            value="string",
          ),
        ],
      )
    "repo archive" => (" [<repository>] [flags]", [skip_confirmation_option])
    "repo clone" =>
      (
        " <repository> [<directory>] [-- <gitflags>...]",
        [
          option(
            "no-upstream", "Do not add an upstream remote when cloning a fork",
          ),
          option(
            "upstream-remote-name",
            "Upstream remote name when cloning a fork (default \"upstream\")",
            short='u',
            value="string",
          ),
        ],
      )
    "repo delete" => (" [<repository>] [flags]", [yes_help])
    "repo edit" =>
      (
        " [<repository>] [flags]",
        [
          option(
            "accept-visibility-change-consequences", "Accept the consequences of changing the repository visibility",
          ),
          option("add-topic", "Add repository topic", value="strings"),
          option("allow-forking", "Allow forking of an organization repository"),
          option(
            "allow-update-branch", "Allow a pull request head branch that is behind its base branch to be updated",
          ),
          option(
            "default-branch",
            "Set the default branch name for the repository",
            value="name",
          ),
          option(
            "delete-branch-on-merge", "Delete head branch when pull requests are merged",
          ),
          option(
            "description",
            "Description of the repository",
            short='d',
            value="string",
          ),
          option(
            "enable-advanced-security", "Enable advanced security in the repository",
          ),
          option("enable-auto-merge", "Enable auto-merge functionality"),
          option("enable-discussions", "Enable discussions in the repository"),
          option("enable-issues", "Enable issues in the repository"),
          option(
            "enable-merge-commit", "Enable merging pull requests via merge commit",
          ),
          option("enable-projects", "Enable projects in the repository"),
          option(
            "enable-rebase-merge", "Enable merging pull requests via rebase",
          ),
          option(
            "enable-secret-scanning", "Enable secret scanning in the repository",
          ),
          option(
            "enable-secret-scanning-push-protection", "Enable secret scanning push protection in the repository. Secret scanning must be enabled first",
          ),
          option(
            "enable-squash-merge", "Enable merging pull requests via squashed commit",
          ),
          option("enable-wiki", "Enable wiki in the repository"),
          option("homepage", "Repository home page URL", short='h', value="URL"),
          option("remove-topic", "Remove repository topic", value="strings"),
          option(
            "squash-merge-commit-message",
            "The default value for a squash merge commit message: {default|pr-title|pr-title-commits|pr-title-description}",
            value="string",
          ),
          option(
            "template", "Make the repository available as a template repository",
          ),
          option(
            "visibility",
            "Change the visibility of the repository to {public,private,internal}",
            value="string",
          ),
        ],
      )
    "repo fork" =>
      (
        " [<repository>] [-- <gitflags>...] [flags]",
        [
          option("clone", "Clone the fork"),
          option(
            "default-branch-only", "Only include the default branch in the fork",
          ),
          option("fork-name", "Rename the forked repository", value="string"),
          option("org", "Create the fork in an organization", value="string"),
          option("remote", "Add a git remote for the fork"),
          option(
            "remote-name",
            "Specify the name for the new remote (default \"origin\")",
            value="string",
          ),
        ],
      )
    "repo read-dir" =>
      (
        " [<path>] [flags]",
        [
          jq_help,
          json_help,
          option(
            "ref",
            "The branch, tag, or commit to list from",
            value="string",
          ),
          repo_option,
          template_help,
        ],
      )
    "repo read-file" =>
      (
        " <path> [flags]",
        [
          allow_escape_sequences_help,
          option("clobber", "Overwrite the output path if it already exists"),
          jq_help,
          json_help,
          option(
            "output",
            "Write the file to a path instead of stdout",
            short='o',
            value="path",
          ),
          option(
            "ref",
            "The branch, tag, or commit to read from",
            value="string",
          ),
          repo_option,
          template_help,
        ],
      )
    "repo rename" =>
      (" [<new-name>] [flags]", [repo_option, skip_confirmation_option])
    "repo set-default" =>
      (
        " [<repository>] [flags]",
        [
          option("unset", "Unset the current default repository", short='u'),
          option("view", "View the current default repository", short='v'),
        ],
      )
    "repo sync" =>
      (
        " [<destination-repository>] [flags]",
        [
          option(
            "branch",
            "Branch to sync (default [default branch])",
            short='b',
            value="string",
          ),
          option(
            "force", "Hard reset the branch of the destination repository to match the source repository",
          ),
          option("source", "Source repository", short='s', value="string"),
        ],
      )
    "repo unarchive" => (" [<repository>] [flags]", [skip_confirmation_option])
    "repo view" =>
      (
        " [<repository>] [flags]",
        [
          option(
            "branch",
            "View a specific branch of the repository",
            short='b',
            value="string",
          ),
          jq_help,
          json_help,
          template_help,
          option("web", "Open a repository in the browser", short='w'),
        ],
      )
    "skill install" =>
      (
        " <repository> [<skill[@version]>] [flags]",
        [
          option(
            "agent",
            "Target agent (see supported values above)",
            value="string",
          ),
          option(
            "all", "Install all skills without prompting for skill selection",
          ),
          option(
            "allow-hidden-dirs", "Include skills in hidden directories (e.g. .claude/skills/, .agents/skills/)",
          ),
          option(
            "dir",
            "Install to a custom directory (overrides --agent and --scope)",
            value="string",
          ),
          option(
            "force",
            "Overwrite existing skills without prompting",
            short='f',
          ),
          option(
            "from-local", "Treat the argument as a local directory path instead of a repository",
          ),
          option(
            "pin",
            "Pin to a specific git tag or commit SHA",
            value="string",
          ),
          option(
            "scope",
            "Installation scope: {project|user} (default \"project\")",
            value="string",
          ),
          option(
            "upstream", "Install from the upstream source when a re-published skill is detected",
          ),
        ],
      )
    "skill list" =>
      (
        " [flags]",
        [
          option(
            "agent",
            "Filter by target agent: {github-copilot|claude-code|cursor|codex|gemini-cli|antigravity|antigravity-cli|antigravity2.0|adal|amp|augment|bob|cline|codebuddy|command-code|continue|cortex|crush|deepagents|devin|droid|firebender|goose|grok|iflow-cli|junie|kilo|kimi-cli|kiro-cli|kode|mcpjam|mistral-vibe|mux|neovate|openclaw|opencode|openhands|pi|pochi|qoder|qwen-code|replit|roo|trae|trae-cn|universal|warp|zencoder}",
            value="string",
          ),
          option(
            "dir",
            "Scan a custom directory for installed skills",
            value="string",
          ),
          jq_help,
          json_help,
          option(
            "scope",
            "Filter by installation scope: {project|user}",
            value="string",
          ),
          template_help,
        ],
      )
    "skill preview" =>
      (
        " <repository> [<skill>] [flags]",
        [
          option(
            "allow-hidden-dirs", "Include skills in hidden directories (e.g. .claude/skills/, .agents/skills/)",
          ),
        ],
      )
    "skill publish" => (" [<directory>] [flags]", publish_options)
    "skill search" => (" <query> [flags]", skill_search_options)
    "skill update" =>
      (
        " [<skill>...] [flags]",
        [
          option("all", "Update all skills without prompting"),
          option(
            "dir",
            "Scan a custom directory for installed skills",
            value="string",
          ),
          option("dry-run", "Report available updates without modifying files"),
          option("force", "Re-download even if already up to date"),
          option(
            "unpin", "Clear pinned version and include pinned skills in update",
          ),
        ],
      )
    "cache delete" =>
      (
        " [<cache-id> | <cache-key> | --all] [flags]",
        [
          option(
            "all",
            "Delete all caches, can be used with --ref to delete all caches for a specific ref",
            short='a',
          ),
          option(
            "ref",
            "Delete by cache key and ref, formatted as refs/heads/<branch name> or refs/pull/<number>/merge",
            short='r',
            value="string",
          ),
          option(
            "succeed-on-no-caches",
            "Return exit code 0 if no caches found. Must be used in conjunction with --all",
            value="--all",
          ),
        ],
      )
    "cache list" =>
      (
        " [flags]",
        [
          jq_help,
          json_help,
          option("key", "Filter by cache key prefix", short='k', value="string"),
          option(
            "limit",
            "Maximum number of caches to fetch (default 30)",
            short='L',
            value="int",
          ),
          option(
            "order",
            "Order of caches returned: {asc|desc} (default \"desc\")",
            short='O',
            value="string",
          ),
          option(
            "ref",
            "Filter by ref, formatted as refs/heads/<branch name> or refs/pull/<number>/merge",
            short='r',
            value="string",
          ),
          option(
            "sort",
            "Sort fetched caches: {created_at|last_accessed_at|size_in_bytes} (default \"last_accessed_at\")",
            short='S',
            value="string",
          ),
          template_help,
        ],
      )
    "run cancel" =>
      (" [<run-id>] [flags]", [option("force", "Force cancel a workflow run")])
    "run delete" => (" [<run-id>] [flags]", [])
    "run download" =>
      (
        " [<run-id>] [flags]",
        [
          option(
            "dir",
            "The directory to download artifacts into (default \".\")",
            short='D',
            value="string",
          ),
          option(
            "name",
            "Download artifacts that match any of the given names",
            short='n',
            value="stringArray",
          ),
          option(
            "pattern",
            "Download artifacts that match a glob pattern",
            short='p',
            value="stringArray",
          ),
        ],
      )
    "run list" =>
      (
        " [flags]",
        [
          option("all", "Include disabled workflows", short='a'),
          option("branch", "Filter runs by branch", short='b', value="string"),
          option(
            "commit",
            "Filter runs by the SHA of the commit",
            short='c',
            value="SHA",
          ),
          option(
            "created",
            "Filter runs by the date it was created",
            value="date",
          ),
          option(
            "event",
            "Filter runs by which event triggered the run",
            short='e',
            value="event",
          ),
          jq_help,
          json_help,
          option(
            "limit",
            "Maximum number of runs to fetch (default 20)",
            short='L',
            value="int",
          ),
          option(
            "status",
            "Filter runs by status: {queued|completed|in_progress|requested|waiting|pending|action_required|cancelled|failure|neutral|skipped|stale|startup_failure|success|timed_out}",
            short='s',
            value="string",
          ),
          template_help,
          option(
            "user",
            "Filter runs by user who triggered the run",
            short='u',
            value="string",
          ),
          option(
            "workflow",
            "Filter runs by workflow",
            short='w',
            value="string",
          ),
        ],
      )
    "run rerun" =>
      (
        " [<run-id>] [flags]",
        [
          option("debug", "Rerun with debug logging", short='d'),
          option("failed", "Rerun only failed jobs, including dependencies"),
          option(
            "job",
            "Rerun a specific job ID from a run, including dependencies",
            short='j',
            value="string",
          ),
        ],
      )
    "run view" =>
      (
        " [<run-id>] [flags]",
        [
          option(
            "attempt",
            "The attempt number of the workflow run",
            short='a',
            value="uint",
          ),
          option("exit-status", "Exit with non-zero status if run failed"),
          option(
            "job",
            "View a specific job ID from a run",
            short='j',
            value="string",
          ),
          jq_help,
          json_help,
          option("log", "View full log for either a run or specific job"),
          option(
            "log-failed", "View the log for any failed steps in a run or specific job",
          ),
          template_help,
          option("verbose", "Show job steps", short='v'),
          option("web", "Open run in the browser", short='w'),
        ],
      )
    "run watch" =>
      (
        " <run-id> [flags]",
        [
          option("compact", "Show only relevant/failed steps"),
          option("exit-status", "Exit with non-zero status if run fails"),
          option(
            "interval",
            "Refresh interval in seconds (default 3)",
            short='i',
            value="int",
          ),
        ],
      )
    "workflow disable" => (" [<workflow-id> | <workflow-name>] [flags]", [])
    "workflow enable" => (" [<workflow-id> | <workflow-name>] [flags]", [])
    "workflow list" =>
      (
        " [flags]",
        [
          option("all", "Include disabled workflows", short='a'),
          jq_help,
          json_help,
          option(
            "limit",
            "Maximum number of workflows to fetch (default 50)",
            short='L',
            value="int",
          ),
          template_help,
        ],
      )
    "workflow run" =>
      (
        " [<workflow-id> | <workflow-name>] [flags]",
        [
          option(
            "field",
            "Add a string parameter in key=value format, respecting @ syntax (see \"gh help api\").",
            short='F',
            value="key=value",
          ),
          option("json", "Read workflow inputs as JSON via STDIN"),
          option(
            "raw-field",
            "Add a string parameter in key=value format",
            short='f',
            value="key=value",
          ),
          option(
            "ref",
            "Branch or tag name which contains the version of the workflow file you'd like to run",
            short='r',
            value="string",
          ),
        ],
      )
    "workflow view" =>
      (
        " [<workflow-id> | <workflow-name> | <filename>] [flags]",
        [
          option(
            "ref",
            "The branch or tag name which contains the version of the workflow file you'd like to view",
            short='r',
            value="string",
          ),
          option("web", "Open workflow in the browser", short='w'),
          option("yaml", "View the workflow yaml file", short='y'),
        ],
      )
    "agent-task create" =>
      (
        " [<task description>] [flags]",
        [
          option(
            "base",
            "Base branch for the pull request (use default branch if not provided)",
            short='b',
            value="string",
          ),
          option(
            "custom-agent",
            "Use a custom agent for the task. e.g., use 'my-agent' for the 'my-agent.md' agent",
            short='a',
            value="string",
          ),
          option("follow", "Follow agent session logs"),
          option(
            "from-file",
            "Read task description from file (use \"-\" to read from standard input)",
            short='F',
            value="file",
          ),
          repo_option,
        ],
      )
    "agent-task list" =>
      (
        " [flags]",
        [
          jq_help,
          json_help,
          option(
            "limit",
            "Maximum number of agent tasks to fetch (default 30)",
            short='L',
            value="int",
          ),
          template_help,
          option("web", "Open agent tasks in the browser", short='w'),
        ],
      )
    "agent-task view" =>
      (
        " [<session-id> | <pr-number> | <pr-url> | <pr-branch>] [flags]",
        [
          option("follow", "Follow agent session logs"),
          jq_help,
          json_help,
          option("log", "Show agent session logs"),
          repo_option,
          template_help,
          option("web", "Open agent task in the browser", short='w'),
        ],
      )
    "alias delete" =>
      (" {<alias> | --all} [flags]", [option("all", "Delete all aliases")])
    "alias import" =>
      (
        " [<filename> | -] [flags]",
        [option("clobber", "Overwrite existing aliases of the same name")],
      )
    "alias list" => (" [flags]", [])
    "alias set" =>
      (
        " <alias> <expansion> [flags]",
        [
          option("clobber", "Overwrite existing aliases of the same name"),
          option(
            "shell",
            "Declare an alias to be passed through a shell interpreter",
            short='s',
          ),
        ],
      )
    "attestation download" =>
      (
        " [<file-path> | oci://<image-uri>] [--owner | --repo] [flags]",
        [
          option(
            "digest-alg",
            "The algorithm used to compute a digest of the artifact: {sha256|sha512} (default \"sha256\")",
            short='d',
            value="string",
          ),
          option("hostname", "Configure host to use", value="string"),
          option(
            "limit",
            "Maximum number of attestations to fetch (default 30)",
            short='L',
            value="int",
          ),
          option(
            "owner",
            "GitHub organization to scope attestation lookup by",
            short='o',
            value="string",
          ),
          option(
            "predicate-type",
            "Filter attestations by provided predicate type",
            value="string",
          ),
          option(
            "repo",
            "Repository name in the format <owner>/<repo>",
            short='R',
            value="string",
          ),
        ],
      )
    "attestation trusted-root" =>
      (
        " [--tuf-url <url> --tuf-root <file-path>] [--verify-only] [flags]",
        [
          option("hostname", "Configure host to use", value="string"),
          option(
            "tuf-root",
            "Path to the TUF root.json file on disk",
            value="string",
          ),
          option("tuf-url", "URL to the TUF repository mirror", value="string"),
          option("verify-only", "Don't output trusted_root.jsonl contents"),
        ],
      )
    "attestation verify" =>
      (
        " [<file-path> | oci://<image-uri>] [--owner | --repo] [flags]",
        [
          option(
            "bundle",
            "Path to bundle on disk, either a single bundle in a JSON file or a JSON lines file with multiple bundles",
            short='b',
            value="string",
          ),
          option(
            "bundle-from-oci", "When verifying an OCI image, fetch the attestation bundle from the OCI registry instead of from GitHub",
          ),
          option(
            "cert-identity",
            "Enforce that the certificate's SubjectAlternativeName matches the provided value exactly",
            value="string",
          ),
          option(
            "cert-identity-regex",
            "Enforce that the certificate's SubjectAlternativeName matches the provided regex",
            short='i',
            value="string",
          ),
          option(
            "cert-oidc-issuer",
            "Enforce that the issuer of the OIDC token matches the provided value (default \"https://token.actions.githubusercontent.com\")",
            value="string",
          ),
          option(
            "custom-trusted-root",
            "Path to a trusted_root.jsonl file; likely for offline verification",
            value="string",
          ),
          option(
            "deny-self-hosted-runners", "Fail verification for attestations generated on self-hosted runners",
          ),
          option(
            "digest-alg",
            "The algorithm used to compute a digest of the artifact: {sha256|sha512} (default \"sha256\")",
            short='d',
            value="string",
          ),
          format_help,
          option("hostname", "Configure host to use", value="string"),
          jq_help,
          option(
            "limit",
            "Maximum number of attestations to fetch (default 30)",
            short='L',
            value="int",
          ),
          option(
            "no-public-good", "Do not verify attestations signed with Sigstore public good instance",
          ),
          option(
            "owner",
            "GitHub organization to scope attestation lookup by",
            short='o',
            value="string",
          ),
          option(
            "predicate-type",
            "Enforce that verified attestations' predicate type matches the provided value (default \"https://slsa.dev/provenance/v1\")",
            value="string",
          ),
          option(
            "repo",
            "Repository name in the format <owner>/<repo>",
            short='R',
            value="string",
          ),
          option(
            "signer-digest",
            "Enforce that the digest associated with the signer workflow matches the provided value",
            value="string",
          ),
          option(
            "signer-repo",
            "Enforce that the workflow that signed the attestation's repository matches the provided value (<owner>/<repo>)",
            value="string",
          ),
          option(
            "signer-workflow",
            "Enforce that the workflow that signed the attestation matches the provided value ([host/]<owner>/<repo>/<path>/<to>/<workflow>)",
            value="string",
          ),
          option(
            "source-digest",
            "Enforce that the digest associated with the source repository matches the provided value",
            value="string",
          ),
          option(
            "source-ref",
            "Enforce that the git ref associated with the source repository matches the provided value",
            value="string",
          ),
          template_help,
        ],
      )
    "config clear-cache" => (" [flags]", [])
    "config get" =>
      (
        " <key> [flags]",
        [option("host", "Get per-host setting", short='h', value="string")],
      )
    "config list" =>
      (
        " [flags]",
        [
          option(
            "host",
            "Get per-host configuration",
            short='h',
            value="string",
          ),
        ],
      )
    "config set" =>
      (
        " <key> <value> [flags]",
        [option("host", "Set per-host setting", short='h', value="string")],
      )
    "extension browse" =>
      (
        " [flags]",
        [
          option("debug", "Log to /tmp/extBrowse-*"),
          option(
            "single-column",
            "Render TUI with only one column of text",
            short='s',
          ),
        ],
      )
    "extension create" =>
      (
        " [<name>] [flags]",
        [
          option(
            "precompiled",
            "Create a precompiled extension. Possible values: go, other",
            value="string",
          ),
        ],
      )
    "extension install" =>
      (
        " <repository> [flags]",
        [
          option(
            "force", "Force upgrade extension, or ignore if latest already installed",
          ),
          option(
            "pin",
            "Pin extension to a release tag or commit ref",
            value="string",
          ),
        ],
      )
    "extension list" => (" [flags]", [])
    "extension remove" => (" <name> [flags]", [])
    "extension search" =>
      (
        " [<query>] [flags]",
        [
          jq_help,
          json_help,
          option("license", "Filter based on license type", value="strings"),
          option(
            "limit",
            "Maximum number of extensions to fetch (default 30)",
            short='L',
            value="int",
          ),
          option(
            "order",
            "Order of repositories returned, ignored unless '--sort' flag is specified: {asc|desc} (default \"desc\")",
            value="string",
          ),
          option("owner", "Filter on owner", value="strings"),
          option(
            "sort",
            "Sort fetched repositories: {forks|help-wanted-issues|stars|updated} (default \"best-match\")",
            value="string",
          ),
          template_help,
          web_help,
        ],
      )
    "extension upgrade" =>
      (
        " {<name> | --all} [flags]",
        [
          option("all", "Upgrade all extensions"),
          option("dry-run", "Only display upgrades"),
          option("force", "Force upgrade extension"),
        ],
      )
    "gpg-key add" =>
      (
        " [<key-file>] [flags]",
        [option("title", "Title for the new key", short='t', value="string")],
      )
    "gpg-key delete" => (" <key-id> [flags]", [skip_confirmation_option])
    "gpg-key list" => (" [flags]", [])
    "label clone" =>
      (
        " <source-repository> [flags]",
        [
          option(
            "force",
            "Overwrite labels in the destination repository",
            short='f',
          ),
        ],
      )
    "label create" =>
      (
        " <name> [flags]",
        [
          option("color", "Color of the label", short='c', value="string"),
          option(
            "description",
            "Description of the label",
            short='d',
            value="string",
          ),
          option(
            "force",
            "Update the label color and description if label already exists",
            short='f',
          ),
        ],
      )
    "label delete" => (" <name> [flags]", [yes_help])
    "label edit" =>
      (
        " <name> [flags]",
        [
          option("color", "Color of the label", short='c', value="string"),
          option(
            "description",
            "Description of the label",
            short='d',
            value="string",
          ),
          option("name", "New name of the label", short='n', value="string"),
        ],
      )
    "label list" =>
      (
        " [flags]",
        [
          jq_help,
          json_help,
          option(
            "limit",
            "Maximum number of labels to fetch (default 30)",
            short='L',
            value="int",
          ),
          option(
            "order",
            "Order of labels returned: {asc|desc} (default \"asc\")",
            value="string",
          ),
          option(
            "search",
            "Search label names and descriptions",
            short='S',
            value="string",
          ),
          option(
            "sort",
            "Sort fetched labels: {created|name} (default \"created\")",
            value="string",
          ),
          template_help,
          option("web", "List labels in the web browser", short='w'),
        ],
      )
    "preview prompter" => (" [prompt type] [flags]", [])
    "ruleset check" =>
      (
        " [<branch>] [flags]",
        [
          option("default", "Check rules on default branch"),
          option(
            "web",
            "Open the branch rules page in a web browser",
            short='w',
          ),
        ],
      )
    "ruleset list" =>
      (
        " [flags]",
        [
          option(
            "limit",
            "Maximum number of rulesets to list (default 30)",
            short='L',
            value="int",
          ),
          option(
            "org",
            "List organization-wide rulesets for the provided organization",
            short='o',
            value="string",
          ),
          option(
            "parents",
            "Whether to include rulesets configured at higher levels that also apply (default true)",
            short='p',
          ),
          option(
            "web",
            "Open the list of rulesets in the web browser",
            short='w',
          ),
        ],
      )
    "ruleset view" =>
      (
        " [<ruleset-id>] [flags]",
        [
          option(
            "org",
            "Organization name if the provided ID is an organization-level ruleset",
            short='o',
            value="string",
          ),
          option(
            "parents",
            "Whether to include rulesets configured at higher levels that also apply (default true)",
            short='p',
          ),
          option("web", "Open the ruleset in the browser", short='w'),
        ],
      )
    "search code" =>
      (
        " <query> [flags]",
        [
          option("extension", "Filter on file extension", value="string"),
          option("filename", "Filter on filename", value="string"),
          jq_help,
          json_help,
          option("language", "Filter results by language", value="string"),
          option(
            "limit",
            "Maximum number of code results to fetch (default 30)",
            short='L',
            value="int",
          ),
          option(
            "match",
            "Restrict search to file contents or file path: {file|path}",
            value="strings",
          ),
          option("owner", "Filter on owner", value="strings"),
          search_repo_option,
          option("size", "Filter on size range, in kilobytes", value="string"),
          template_help,
          web_help,
        ],
      )
    "search commits" =>
      (
        " [<query>] [flags]",
        [
          option("author", "Filter by author", value="string"),
          option("author-date", "Filter based on authored date", value="date"),
          option("author-email", "Filter on author email", value="string"),
          option("author-name", "Filter on author name", value="string"),
          option("committer", "Filter by committer", value="string"),
          option(
            "committer-date",
            "Filter based on committed date",
            value="date",
          ),
          option("committer-email", "Filter on committer email", value="string"),
          option("committer-name", "Filter on committer name", value="string"),
          option("hash", "Filter by commit hash", value="string"),
          jq_help,
          json_help,
          option(
            "limit",
            "Maximum number of commits to fetch (default 30)",
            short='L',
            value="int",
          ),
          option("merge", "Filter on merge commits"),
          option(
            "order",
            "Order of commits returned, ignored unless '--sort' flag is specified: {asc|desc} (default \"desc\")",
            value="string",
          ),
          option("owner", "Filter on repository owner", value="strings"),
          option("parent", "Filter by parent hash", value="string"),
          search_repo_option,
          option(
            "sort",
            "Sort fetched commits: {author-date|committer-date} (default \"best-match\")",
            value="string",
          ),
          template_help,
          option("tree", "Filter by tree hash", value="string"),
          option(
            "visibility",
            "Filter based on repository visibility: {public|private|internal}",
            value="strings",
          ),
          web_help,
        ],
      )
    "search issues" =>
      (
        " [<query>] [flags]",
        [
          app_help,
          option(
            "archived", "Filter based on the repository archived state {true|false}",
          ),
          option("assignee", "Filter by assignee", value="string"),
          option(
            "author",
            "Filter by author (use --app to filter by a GitHub App)",
            value="string",
          ),
          option("closed", "Filter on closed at date", value="date"),
          option("commenter", "Filter based on comments by user", value="user"),
          option("comments", "Filter on number of comments", value="number"),
          option("created", "Filter based on created at date", value="date"),
          option("include-prs", "Include pull requests in results"),
          option(
            "interactions",
            "Filter on number of reactions and comments",
            value="number",
          ),
          option(
            "involves",
            "Filter based on involvement of user",
            value="user",
          ),
          jq_help,
          json_help,
          option("label", "Filter on label", value="strings"),
          option(
            "language",
            "Filter based on the coding language",
            value="string",
          ),
          option(
            "limit",
            "Maximum number of results to fetch (default 30)",
            short='L',
            value="int",
          ),
          option("locked", "Filter on locked conversation status"),
          option(
            "match",
            "Restrict search to specific field of issue: {title|body|comments}",
            value="strings",
          ),
          option("mentions", "Filter based on user mentions", value="user"),
          option("milestone", "Filter by milestone title", value="title"),
          option("no-assignee", "Filter on missing assignee"),
          option("no-label", "Filter on missing label"),
          option("no-milestone", "Filter on missing milestone"),
          option("no-project", "Filter on missing project"),
          option(
            "order",
            "Order of results returned, ignored unless '--sort' flag is specified: {asc|desc} (default \"desc\")",
            value="string",
          ),
          option("owner", "Filter on repository owner", value="strings"),
          option(
            "project",
            "Filter on project board owner/number",
            value="owner/number",
          ),
          option("reactions", "Filter on number of reactions", value="number"),
          search_repo_option,
          option(
            "search-type",
            "Type of issue search to perform: {lexical|semantic|hybrid} (default \"lexical\")",
            value="string",
          ),
          option(
            "sort",
            "Sort fetched results: {comments|created|interactions|reactions|reactions-+1|reactions--1|reactions-heart|reactions-smile|reactions-tada|reactions-thinking_face|updated} (default \"best-match\")",
            value="string",
          ),
          option(
            "state",
            "Filter based on state: {open|closed}",
            value="string",
          ),
          option(
            "team-mentions",
            "Filter based on team mentions",
            value="string",
          ),
          template_help,
          option("updated", "Filter on last updated at date", value="date"),
          option(
            "visibility",
            "Filter based on repository visibility: {public|private|internal}",
            value="strings",
          ),
          web_help,
        ],
      )
    "search prs" =>
      (
        " [<query>] [flags]",
        [
          app_help,
          option(
            "archived", "Filter based on the repository archived state {true|false}",
          ),
          option("assignee", "Filter by assignee", value="string"),
          option(
            "author",
            "Filter by author (use --app to filter by a GitHub App)",
            value="string",
          ),
          option(
            "base",
            "Filter on base branch name",
            short='B',
            value="string",
          ),
          option(
            "checks",
            "Filter based on status of the checks: {pending|success|failure}",
            value="string",
          ),
          option("closed", "Filter on closed at date", value="date"),
          option("commenter", "Filter based on comments by user", value="user"),
          option("comments", "Filter on number of comments", value="number"),
          option("created", "Filter based on created at date", value="date"),
          option("draft", "Filter based on draft state"),
          option(
            "head",
            "Filter on head branch name",
            short='H',
            value="string",
          ),
          option(
            "interactions",
            "Filter on number of reactions and comments",
            value="number",
          ),
          option(
            "involves",
            "Filter based on involvement of user",
            value="user",
          ),
          jq_help,
          json_help,
          option("label", "Filter on label", value="strings"),
          option(
            "language",
            "Filter based on the coding language",
            value="string",
          ),
          option(
            "limit",
            "Maximum number of results to fetch (default 30)",
            short='L',
            value="int",
          ),
          option("locked", "Filter on locked conversation status"),
          option(
            "match",
            "Restrict search to specific field of issue: {title|body|comments}",
            value="strings",
          ),
          option("mentions", "Filter based on user mentions", value="user"),
          option("merged", "Filter based on merged state"),
          option("merged-at", "Filter on merged at date", value="date"),
          option("milestone", "Filter by milestone title", value="title"),
          option("no-assignee", "Filter on missing assignee"),
          option("no-label", "Filter on missing label"),
          option("no-milestone", "Filter on missing milestone"),
          option("no-project", "Filter on missing project"),
          option(
            "order",
            "Order of results returned, ignored unless '--sort' flag is specified: {asc|desc} (default \"desc\")",
            value="string",
          ),
          option("owner", "Filter on repository owner", value="strings"),
          option(
            "project",
            "Filter on project board owner/number",
            value="owner/number",
          ),
          option("reactions", "Filter on number of reactions", value="number"),
          search_repo_option,
          option(
            "review",
            "Filter based on review status: {none|required|approved|changes_requested}",
            value="string",
          ),
          option(
            "review-requested",
            "Filter on user or team requested to review",
            value="user",
          ),
          option("reviewed-by", "Filter on user who reviewed", value="user"),
          option(
            "sort",
            "Sort fetched results: {comments|reactions|reactions-+1|reactions--1|reactions-smile|reactions-thinking_face|reactions-heart|reactions-tada|interactions|created|updated} (default \"best-match\")",
            value="string",
          ),
          option(
            "state",
            "Filter based on state: {open|closed}",
            value="string",
          ),
          option(
            "team-mentions",
            "Filter based on team mentions",
            value="string",
          ),
          template_help,
          option("updated", "Filter on last updated at date", value="date"),
          option(
            "visibility",
            "Filter based on repository visibility: {public|private|internal}",
            value="strings",
          ),
          web_help,
        ],
      )
    "search repos" =>
      (
        " [<query>] [flags]",
        [
          option(
            "archived", "Filter based on the repository archived state {true|false}",
          ),
          option("created", "Filter based on created at date", value="date"),
          option(
            "followers",
            "Filter based on number of followers",
            value="number",
          ),
          option("forks", "Filter on number of forks", value="number"),
          option(
            "good-first-issues",
            "Filter on number of issues with the 'good first issue' label",
            value="number",
          ),
          option(
            "help-wanted-issues",
            "Filter on number of issues with the 'help wanted' label",
            value="number",
          ),
          option(
            "include-forks",
            "Include forks in fetched repositories: {false|true|only}",
            value="string",
          ),
          jq_help,
          json_help,
          option(
            "language",
            "Filter based on the coding language",
            value="string",
          ),
          option("license", "Filter based on license type", value="strings"),
          option(
            "limit",
            "Maximum number of repositories to fetch (default 30)",
            short='L',
            value="int",
          ),
          option(
            "match",
            "Restrict search to specific field of repository: {name|description|readme}",
            value="strings",
          ),
          option("number-topics", "Filter on number of topics", value="number"),
          option(
            "order",
            "Order of repositories returned, ignored unless '--sort' flag is specified: {asc|desc} (default \"desc\")",
            value="string",
          ),
          option("owner", "Filter on owner", value="strings"),
          option("size", "Filter on a size range, in kilobytes", value="string"),
          option(
            "sort",
            "Sort fetched repositories: {forks|help-wanted-issues|stars|updated} (default \"best-match\")",
            value="string",
          ),
          option("stars", "Filter on number of stars", value="number"),
          template_help,
          option("topic", "Filter on topic", value="strings"),
          option("updated", "Filter on last updated at date", value="date"),
          option(
            "visibility",
            "Filter based on visibility: {public|private|internal}",
            value="strings",
          ),
          web_help,
        ],
      )
    "secret delete" =>
      (
        " <secret-name> [flags]",
        [
          option(
            "app",
            "Delete a secret for a specific application: {actions|agents|codespaces|dependabot}",
            short='a',
            value="string",
          ),
          option(
            "env",
            "Delete a secret for an environment",
            short='e',
            value="string",
          ),
          option(
            "org",
            "Delete a secret for an organization",
            short='o',
            value="string",
          ),
          option("user", "Delete a secret for your user", short='u'),
        ],
      )
    "secret list" =>
      (
        " [flags]",
        [
          option(
            "app",
            "List secrets for a specific application: {actions|agents|codespaces|dependabot}",
            short='a',
            value="string",
          ),
          option(
            "env",
            "List secrets for an environment",
            short='e',
            value="string",
          ),
          jq_help,
          json_help,
          option(
            "org",
            "List secrets for an organization",
            short='o',
            value="string",
          ),
          template_help,
          option("user", "List a secret for your user", short='u'),
        ],
      )
    "secret set" =>
      (
        " <secret-name> [flags]",
        [
          option(
            "app",
            "Set the application for a secret: {actions|agents|codespaces|dependabot}",
            short='a',
            value="string",
          ),
          option(
            "body",
            "The value for the secret (reads from standard input if not specified)",
            short='b',
            value="string",
          ),
          option(
            "env",
            "Set deployment environment secret",
            short='e',
            value="environment",
          ),
          option(
            "env-file",
            "Load secret names and values from a dotenv-formatted file",
            short='f',
            value="file",
          ),
          option(
            "no-repos-selected", "No repositories can access the organization secret",
          ),
          option(
            "no-store", "Print the encrypted, base64-encoded value instead of storing it on GitHub",
          ),
          option(
            "org",
            "Set organization secret",
            short='o',
            value="organization",
          ),
          option(
            "repos",
            "List of repositories that can access an organization or user secret",
            short='r',
            value="repositories",
          ),
          option("user", "Set a secret for your user", short='u'),
          option(
            "visibility",
            "Set visibility for an organization secret: {all|private|selected} (default \"private\")",
            short='v',
            value="string",
          ),
        ],
      )
    "ssh-key add" =>
      (
        " [<key-file>] [flags]",
        [
          option("title", "Title for the new key", short='t', value="string"),
          option(
            "type",
            "Type of the ssh key: {authentication|signing} (default \"authentication\")",
            value="string",
          ),
        ],
      )
    "ssh-key delete" => (" <id> [flags]", [skip_confirmation_option])
    "ssh-key list" => (" [flags]", [])
    "variable delete" =>
      (
        " <variable-name> [flags]",
        [
          option(
            "env",
            "Delete a variable for an environment",
            short='e',
            value="string",
          ),
          option(
            "org",
            "Delete a variable for an organization",
            short='o',
            value="string",
          ),
        ],
      )
    "variable get" =>
      (
        " <variable-name> [flags]",
        [
          option(
            "env",
            "Get a variable for an environment",
            short='e',
            value="string",
          ),
          jq_help,
          json_help,
          option(
            "org",
            "Get a variable for an organization",
            short='o',
            value="string",
          ),
          template_help,
        ],
      )
    "variable list" =>
      (
        " [flags]",
        [
          option(
            "env",
            "List variables for an environment",
            short='e',
            value="string",
          ),
          jq_help,
          json_help,
          option(
            "org",
            "List variables for an organization",
            short='o',
            value="string",
          ),
          template_help,
        ],
      )
    "variable set" =>
      (
        " <variable-name> [flags]",
        [
          option(
            "body",
            "The value for the variable (reads from standard input if not specified)",
            short='b',
            value="string",
          ),
          option(
            "env",
            "Set deployment environment variable",
            short='e',
            value="environment",
          ),
          option(
            "env-file",
            "Load variable names and values from a dotenv-formatted file",
            short='f',
            value="file",
          ),
          option(
            "org",
            "Set organization variable",
            short='o',
            value="organization",
          ),
          option(
            "repos",
            "List of repositories that can access an organization variable",
            short='r',
            value="repositories",
          ),
          option(
            "visibility",
            "Set visibility for an organization variable: {all|private|selected} (default \"private\")",
            short='v',
            value="string",
          ),
        ],
      )
    "codespace ports forward" =>
      (
        " <remote-port>:<local-port>... [flags]",
        [option("all-interfaces", "Listen on all network interfaces")],
      )
    "codespace ports visibility" =>
      (" <port>:{public|private|org}... [flags]", [])
    "repo autolink create" =>
      (
        " <keyPrefix> <urlTemplate> [flags]",
        [option("numeric", "Mark autolink as numeric", short='n')],
      )
    "repo autolink delete" => (" <id> [flags]", [yes_help])
    "repo autolink list" =>
      (
        " [flags]",
        [
          jq_help,
          json_help,
          template_help,
          option(
            "web",
            "List autolink references in the web browser",
            short='w',
          ),
        ],
      )
    "repo autolink view" =>
      (" <id> [flags]", [jq_help, json_help, template_help])
    "repo deploy-key add" =>
      (
        " <key-file> [flags]",
        [
          option("allow-write", "Allow write access for the key", short='w'),
          option("title", "Title of the new key", short='t', value="string"),
        ],
      )
    "repo deploy-key delete" => (" <key-id> [flags]", [])
    "repo deploy-key list" => (" [flags]", [jq_help, json_help, template_help])
    "repo gitignore list" => (" [flags]", [])
    "repo gitignore view" => (" <template> [flags]", [])
    "repo license list" => (" [flags]", [])
    "repo license view" =>
      (
        " {<license-key> | <spdx-id>} [flags]",
        [
          option(
            "web",
            "Open https://choosealicense.com/ in the browser",
            short='w',
          ),
        ],
      )
    _ => return None
  }
  Some((path + suffix, opts))
}
