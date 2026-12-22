///|
pub fn qualifiers(kind : String) -> Array[String] {
  match kind {
    "issues" | "prs" =>
      [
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
            "base", "head", "review", "review-requested", "reviewed-by", "merged-at",
          ]
        } else {
          []
        },
      ]
    "repos" =>
      [
        "created", "forks", "language", "license", "match", "owner", "size", "stars",
        "topic", "updated", "visibility",
      ]
    "commits" =>
      [
        "author", "author-date", "author-email", "author-name", "committer", "committer-date",
        "committer-email", "committer-name", "hash", "owner", "parent", "tree",
      ]
    _ => ["extension", "filename", "language", "match", "owner", "size"]
  }
}

///|
fn search_command(cmd : String) -> @arg.Command {
  let commands = []
  for kind in ["repos", "issues", "prs", "code", "commits"] {
    let filters = qualifiers(kind).map(key => @arg.OptionArg(key, action=Append))
    let flags = match kind {
      "issues" => [@arg.FlagArg("include-prs")]
      "prs" => [@arg.FlagArg("draft"), @arg.FlagArg("merged")]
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
        flags~,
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
