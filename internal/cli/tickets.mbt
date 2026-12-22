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
  let commands = [
    @arg.Command(
      "status",
      about="Show your work in this repository",
      options=output_options,
    ),
    @arg.Command(
      "list",
      about="List \{item}s",
      flags=draft,
      options=[
        ..output_options,
        limit_option,
        @arg.OptionArg(
          "state",
          short='s',
          about=if pr {
            "open, closed, merged, all"
          } else {
            "open, closed, all"
          },
        ),
        @arg.OptionArg("search", short='S'),
        @arg.OptionArg("author", short='A'),
        ..metadata,
        ..if pr {
          branch
        } else {
          []
        },
      ],
    ),
    @arg.Command(
      "view",
      about="View \{article}",
      positionals=selector,
      options=output_options,
      flags=[web_flag, @arg.FlagArg("comments", short='c')],
    ),
    @arg.Command(
      "create",
      about="Create \{article}",
      flags=[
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
      about="Edit \{article}",
      positionals=selector,
      options=edit,
    ),
    @arg.Command(
      "comment",
      about="Add a comment",
      positionals=selector,
      options=body_options,
    ),
    @arg.Command(
      "close",
      about="Close \{article}",
      positionals=selector,
      options=[
        @arg.OptionArg("comment", short='c'),
        ..if pr {
          []
        } else {
          [@arg.OptionArg("reason", short='r')]
        },
      ],
    ),
    @arg.Command("reopen", about="Reopen \{article}", positionals=selector, options=[
      @arg.OptionArg("comment", short='c'),
    ]),
    @arg.Command("lock", about="Lock a conversation", positionals=selector, options=[
      @arg.OptionArg("reason", short='r'),
    ]),
    @arg.Command("unlock", about="Unlock a conversation", positionals=selector),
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
        options=[@arg.OptionArg("branch", short='b')],
        flags=[@arg.FlagArg("detach", conflicts_with=["branch"])],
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
      @arg.Command("diff", about="Show changes", positionals=selector, flags=[
        web_flag,
        @arg.FlagArg("patch", conflicts_with=["name-only"]),
        @arg.FlagArg("name-only"),
      ]),
    )
    commands.push(
      @arg.Command(
        "merge",
        about="Merge a pull request",
        positionals=selector,
        options=[
          @arg.OptionArg("match-head-commit"),
          @arg.OptionArg("subject", short='t'),
          ..body_options,
        ],
        flags=[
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
      @arg.Command("pin", about="Pin an issue", positionals=selector),
    )
    commands.push(
      @arg.Command(
        "develop",
        about="Create or list linked branches",
        positionals=selector,
        options=[
          @arg.OptionArg("base", short='b'),
          @arg.OptionArg("name", short='n'),
        ],
        flags=[@arg.FlagArg("list", short='l')],
      ),
    )
    commands.push(
      @arg.Command("unpin", about="Unpin an issue", positionals=selector),
    )
    commands.push(
      @arg.Command("delete", about="Delete an issue", positionals=selector, flags=[
        @arg.FlagArg("yes", required=true),
      ]),
    )
    commands.push(
      @arg.Command(
        "transfer",
        about="Transfer an issue",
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
