///|
pub fn qualifiers(kind : String) -> Array[String] {
  match kind {
    "issues" | "prs" =>
      [
        "app",
        "reactions",
        "team-mentions",
        "assignee",
        "author",
        "closed",
        "commenter",
        "comments",
        "created",
        "interactions",
        "involves",
        "label",
        "language",
        "match",
        "mentions",
        "milestone",
        "owner",
        "project",
        "state",
        "updated",
        "visibility",
        ..if kind == "prs" {
          [
            "checks", "base", "head", "review", "review-requested", "reviewed-by",
            "merged-at",
          ]
        } else {
          ["search-type"]
        },
      ]
    "repos" =>
      [
        "followers", "good-first-issues", "help-wanted-issues", "include-forks",
        "number-topics", "created", "forks", "language", "license", "match", "owner",
        "size", "stars", "topic", "updated", "visibility",
      ]
    "commits" =>
      [
        "visibility", "author", "author-date", "author-email", "author-name", "committer",
        "committer-date", "committer-email", "committer-name", "hash", "owner", "parent",
        "tree",
      ]
    _ => ["extension", "filename", "language", "match", "owner", "size"]
  }
}

///|
fn search_command(cmd : String) -> @arg.Command {
  let commands = []
  for kind in ["repos", "issues", "prs", "code", "commits"] {
    let filters = qualifiers(kind).map(key => @arg.OptionArg(key, action=Append))
    let ticket_filters = [
      for
        name in [
          "archived", "locked", "no-assignee", "no-label", "no-milestone", "no-project",
        ] => @arg.FlagArg(name)
    ]
    let flags = match kind {
      "commits" => [@arg.FlagArg("merge")]
      "issues" => [..ticket_filters, @arg.FlagArg("include-prs")]
      "prs" => [..ticket_filters, @arg.FlagArg("draft"), @arg.FlagArg("merged")]
      "repos" => [@arg.FlagArg("archived"), @arg.FlagArg("fork")]
      _ => []
    }
    commands.push(
      @arg.Command(
        kind,
        about="Search " + kind,
        positionals=[
          @arg.PositionArg("query", num_args=@arg.ValueRange(lower=0)),
        ],
        options=[
          ..output_options,
          limit_option,
          ..filters,
          @arg.OptionArg("sort"),
          @arg.OptionArg("order"),
        ],
        flags=[web_flag, ..flags],
      ),
    )
  }
  @arg.Command(
    cmd,
    about="Search GitHub",
    arg_required_else_help=true,
    subcommands=commands,
  )
}
