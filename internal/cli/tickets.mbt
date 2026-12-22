///|
fn ticket_options(pr : Bool) -> Array[OptionSpec] {
  let noun = if pr { "pull requests" } else { "issues" }
  let states = if pr { "open|closed|merged|all" } else { "open|closed|all" }
  [
    option("app", "Filter by GitHub App author", value="string"),
    option(
      "assignee",
      "Filter by assignee",
      short='a',
      value="string",
      repeat=true,
    ),
    option(
      "author",
      "Filter by author (use --app to filter by a GitHub App)",
      short='A',
      value="string",
    ),
    ..if pr {
      [
        option("base", "Filter by base branch", short='B', value="string"),
        option("draft", "Filter by draft state", short='d'),
        option(
          "head",
          "Filter by head branch (\"<owner>:<branch>\" syntax not supported)",
          short='H',
          value="string",
        ),
      ]
    } else {
      []
    },
    option(
      "jq",
      "Filter JSON output using a jq expression",
      short='q',
      value="expression",
    ),
    option("json", "Output JSON with the specified fields", value="fields"),
    option("label", "Filter by label", short='l', value="strings", repeat=true),
    option(
      "limit",
      "Maximum number of " +
      (if pr { "items" } else { "issues" }) +
      " to fetch (default 30)",
      short='L',
      value="int",
    ),
    ..if pr {
      []
    } else {
      [
        option("mention", "Filter by mention", value="string"),
        option(
          "milestone",
          "Filter by milestone number or title",
          short='m',
          value="string",
        ),
      ]
    },
    option("search", "Search " + noun + " with query", short='S', value="query"),
    option(
      "state",
      "Filter by state: {" + states + "} (default \"open\")",
      short='s',
      value="string",
    ),
    option(
      "template",
      "Format JSON output using a Go template; see \"gh help formatting\"",
      short='t',
      value="string",
    ),
    ..if pr {
      []
    } else {
      [option("type", "Filter by issue type name", value="name")]
    },
    option("web", "List " + noun + " in the web browser", short='w'),
  ]
}

///|
fn ticket_command(name : String) -> @arg.Command {
  let pr = name == "pr"
  let item = if pr { "pull request" } else { "issue" }
  let selector = [
    @arg.PositionArg(
      "number",
      num_args=@arg.ValueRange(lower=if pr { 0 } else { 1 }, upper=1),
    ),
  ]
  let branch = [
    @arg.OptionArg("base", short='B'),
    @arg.OptionArg("head", short='H'),
  ]
  let draft = if pr { [@arg.FlagArg("draft", short='d')] } else { [] }
  let metadata = [
    @arg.OptionArg("label", short='l', action=Append),
    @arg.OptionArg("assignee", short='a', action=Append),
  ]
  let content = [@arg.OptionArg("title", short='t'), ..body_options]
  let edit = content.copy()
  if pr {
    edit.push(@arg.OptionArg("base", short='B'))
  }
  for key in ["assignee", "label", "reviewer"] {
    if !pr && key == "reviewer" {
      continue
    }
    edit.push(@arg.OptionArg("add-" + key, action=Append))
    edit.push(@arg.OptionArg("remove-" + key, action=Append))
  }
  let article = if pr { "a pull request" } else { "an issue" }
  let (flags, options) = arguments(ticket_options(pr), json=true)
  let commands = [
    @arg.Command(
      "status",
      about=if pr {
        "Show your work in this repository"
      } else {
        issue_commands["status"]
      },
      options=output_options,
      flags=[
        ..if pr {
          [@arg.FlagArg("conflict-status", short='c')]
        } else {
          []
        },
      ],
    ),
    ..list_commands(
      about=if pr { "List pull requests" } else { issue_commands["list"] },
      flags~,
      options~,
    ),
    @arg.Command(
      "view",
      about=if pr { "View \{article}" } else { issue_commands["view"] },
      positionals=selector,
      options=output_options,
      flags=[web_flag, @arg.FlagArg("comments", short='c')],
    ),
    @arg.Command(
      "create",
      about=if pr { "Create \{article}" } else { issue_commands["create"] },
      flags=[
        @arg.FlagArg("editor", short='e'),
        ..draft,
        web_flag,
        ..if pr {
          [
            @arg.FlagArg("fill", short='f'),
            @arg.FlagArg("fill-first"),
            @arg.FlagArg("fill-verbose"),
            @arg.FlagArg("dry-run"),
            @arg.FlagArg("no-maintainer-edit"),
          ]
        } else {
          []
        },
      ],
      options=[
        @arg.OptionArg("attach", action=Append),
        @arg.OptionArg("milestone", short='m'),
        @arg.OptionArg("project", short='p', action=Append),
        @arg.OptionArg("recover"),
        @arg.OptionArg("template", short='T'),
        ..if pr {
          []
        } else {
          [
            @arg.OptionArg("blocked-by", action=Append),
            @arg.OptionArg("blocking", action=Append),
            @arg.OptionArg("parent"),
            @arg.OptionArg("type"),
          ]
        },
        ..content,
        ..metadata,
        ..if pr {
          [..branch, @arg.OptionArg("reviewer", short='r', action=Append)]
        } else {
          []
        },
      ],
    ),
    @arg.Command(
      "edit",
      about=if pr { "Edit \{article}" } else { issue_commands["edit"] },
      positionals=selector,
      options=[
        @arg.OptionArg("add-project", action=Append),
        @arg.OptionArg("attach", action=Append),
        @arg.OptionArg("milestone", short='m'),
        @arg.OptionArg("remove-project", action=Append),
        ..if pr {
          []
        } else {
          [
            @arg.OptionArg("add-blocked-by", action=Append),
            @arg.OptionArg("add-blocking", action=Append),
            @arg.OptionArg("add-sub-issue", action=Append),
            @arg.OptionArg("parent"),
            @arg.OptionArg("remove-blocked-by", action=Append),
            @arg.OptionArg("remove-blocking", action=Append),
            @arg.OptionArg("remove-sub-issue", action=Append),
            @arg.OptionArg("type"),
          ]
        },
        ..edit,
      ],
      flags=[
        @arg.FlagArg("remove-milestone", conflicts_with=["milestone"]),
        ..if pr {
          []
        } else {
          [
            @arg.FlagArg("remove-parent", conflicts_with=["parent"]),
            @arg.FlagArg("remove-type", conflicts_with=["type"]),
          ]
        },
      ],
    ),
    @arg.Command(
      "comment",
      about=if pr { "Add a comment" } else { issue_commands["comment"] },
      positionals=selector,
      options=[@arg.OptionArg("attach", action=Append), ..body_options],
      flags=[
        @arg.FlagArg("create-if-none", requires=["edit-last"]),
        @arg.FlagArg("delete-last", conflicts_with=[
          "body", "body-file", "attach", "editor", "web",
        ]),
        @arg.FlagArg("edit-last", conflicts_with=["delete-last"]),
        @arg.FlagArg("editor", short='e'),
        web_flag,
        @arg.FlagArg("yes"),
      ],
    ),
    @arg.Command(
      "close",
      about=if pr { "Close \{article}" } else { issue_commands["close"] },
      positionals=selector,
      options=[
        ..if pr {
          []
        } else {
          [@arg.OptionArg("duplicate-of")]
        },
        @arg.OptionArg("comment", short='c'),
        ..if pr {
          []
        } else {
          [@arg.OptionArg("reason", short='r')]
        },
      ],
      flags=[..if pr { [@arg.FlagArg("delete-branch", short='d')] } else { [] }],
    ),
    @arg.Command(
      "reopen",
      about=if pr { "Reopen \{article}" } else { issue_commands["reopen"] },
      positionals=selector,
      options=[@arg.OptionArg("comment", short='c')],
    ),
    @arg.Command(
      "lock",
      about=if pr { "Lock a conversation" } else { issue_commands["lock"] },
      positionals=selector,
      options=[@arg.OptionArg("reason", short='r')],
    ),
    @arg.Command(
      "unlock",
      about=if pr { "Unlock a conversation" } else { issue_commands["unlock"] },
      positionals=selector,
    ),
  ]
  if pr {
    commands.push(
      @arg.Command(
        "update-branch",
        about="Update from the base branch",
        positionals=selector,
        flags=[@arg.FlagArg("rebase")],
      ),
    )
    commands.push(
      @arg.Command(
        "revert",
        about="Create a revert pull request",
        positionals=selector,
        options=content,
        flags=draft,
      ),
    )
    commands.push(
      @arg.Command(
        "checkout",
        about="Check out a pull request using Git",
        positionals=selector,
        options=[
          @arg.OptionArg("worktree"),
          @arg.OptionArg("branch", short='b'),
        ],
        flags=[
          @arg.FlagArg("force", short='f'),
          @arg.FlagArg("recurse-submodules"),
          @arg.FlagArg("detach", conflicts_with=["branch"]),
        ],
      ),
    )
    commands.push(
      @arg.Command(
        "ready",
        about="Mark a pull request ready for review",
        positionals=selector,
        flags=[@arg.FlagArg("undo")],
      ),
    )
    commands.push(
      @arg.Command(
        "checks",
        about="Report pull request checks",
        positionals=selector,
        flags=[
          web_flag,
          @arg.FlagArg("required"),
          @arg.FlagArg("watch"),
          @arg.FlagArg("fail-fast", requires=["watch"]),
        ],
        options=[
          ..output_options,
          @arg.OptionArg("interval", short='i', default_values=["10"]),
        ],
      ),
    )
    commands.push(
      @arg.Command(
        "diff",
        about="Show changes",
        positionals=selector,
        flags=[
          @arg.FlagArg("allow-escape-sequences"),
          web_flag,
          @arg.FlagArg("patch", conflicts_with=["name-only"]),
          @arg.FlagArg("name-only"),
        ],
        options=[
          @arg.OptionArg("color"),
          @arg.OptionArg("exclude", short='e', action=Append),
        ],
      ),
    )
    commands.push(
      @arg.Command(
        "merge",
        about="Merge a pull request",
        positionals=selector,
        options=[
          @arg.OptionArg("author-email", short='A'),
          @arg.OptionArg("match-head-commit"),
          @arg.OptionArg("subject", short='t'),
          ..body_options,
        ],
        flags=[
          @arg.FlagArg("admin"),
          @arg.FlagArg("merge", short='m'),
          @arg.FlagArg("squash", short='s'),
          @arg.FlagArg("rebase", short='r'),
          @arg.FlagArg("auto", conflicts_with=["disable-auto", "delete-branch"]),
          @arg.FlagArg("disable-auto", conflicts_with=[
            "delete-branch", "merge", "squash", "rebase", "match-head-commit", "subject",
            "body", "body-file",
          ]),
          @arg.FlagArg("delete-branch", short='d'),
        ],
        groups=[@arg.ArgGroup("strategy", args=["merge", "squash", "rebase"])],
      ),
    )
    commands.push(
      @arg.Command(
        "review",
        about="Submit a review",
        positionals=selector,
        options=body_options,
        flags=[
          @arg.FlagArg("approve", short='a'),
          @arg.FlagArg("comment", short='c'),
          @arg.FlagArg("request-changes", short='r'),
        ],
        groups=[
          @arg.ArgGroup(
            "event",
            args=["approve", "comment", "request-changes"],
            required=true,
          ),
        ],
      ),
    )
  } else {
    commands.push(
      @arg.Command("pin", about=issue_commands["pin"], positionals=selector),
    )
    commands.push(
      @arg.Command(
        "develop",
        about=issue_commands["develop"],
        positionals=selector,
        options=[
          @arg.OptionArg("branch-repo"),
          @arg.OptionArg("worktree"),
          @arg.OptionArg("base", short='b'),
          @arg.OptionArg("name", short='n'),
        ],
        flags=[
          @arg.FlagArg("checkout", short='c'),
          @arg.FlagArg("list", short='l', conflicts_with=[
            "worktree", "checkout", "base", "name", "branch-repo",
          ]),
        ],
      ),
    )
    commands.push(
      @arg.Command("unpin", about=issue_commands["unpin"], positionals=selector),
    )
    commands.push(
      @arg.Command(
        "delete",
        about=issue_commands["delete"],
        positionals=selector,
        flags=[@arg.FlagArg("yes", required=true)],
      ),
    )
    commands.push(
      @arg.Command(
        "transfer",
        about=issue_commands["transfer"],
        positionals=[
          ..selector,
          @arg.PositionArg("destination", num_args=@arg.ValueRange::single()),
        ],
      ),
    )
  }
  @arg.Command(
    name,
    about="Work with \{item}s",
    arg_required_else_help=true,
    subcommands=commands,
  )
}
