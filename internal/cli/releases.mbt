///|
fn asset_commands() -> Array[@arg.Command] {
  let tag = @arg.PositionArg("tag", num_args=@arg.ValueRange::single())
  [
    @arg.Command(
      "download",
      about="Download release assets",
      positionals=[@arg.PositionArg("tag")],
      options=[
        @arg.OptionArg("dir", short='D'),
        @arg.OptionArg("pattern", short='p', action=Append),
        @arg.OptionArg("output", short='O', conflicts_with=["dir"]),
        @arg.OptionArg("archive", short='A', conflicts_with=["pattern"]),
      ],
      flags=[
        @arg.FlagArg("skip-existing", conflicts_with=["clobber"]),
        @arg.FlagArg("clobber"),
        @arg.FlagArg("allow-escape-sequences"),
      ],
    ),
    @arg.Command(
      "upload",
      about="Upload release assets",
      positionals=[
        tag,
        @arg.PositionArg("files", num_args=@arg.ValueRange(lower=1)),
      ],
      flags=[@arg.FlagArg("clobber")],
    ),
    @arg.Command(
      "delete-asset",
      about="Remove an asset",
      positionals=[
        tag,
        @arg.PositionArg("asset", num_args=@arg.ValueRange::single()),
      ],
      flags=[@arg.FlagArg("yes", short='y', required=true)],
    ),
  ]
}

///|
fn release_command(cmd : String) -> @arg.Command {
  let tag = [@arg.PositionArg("tag", num_args=@arg.ValueRange::single())]
  let verify = [
    @arg.OptionArg("format"),
    @arg.OptionArg("jq", short='q', requires=["format"]),
    @arg.OptionArg("template", short='t', requires=["format"], conflicts_with=[
      "jq",
    ]),
  ]
  let options = [
    @arg.OptionArg("title", short='t'),
    @arg.OptionArg("target"),
    @arg.OptionArg("notes", short='n', conflicts_with=["notes-file"]),
    @arg.OptionArg("notes-file", short='F'),
  ]
  let flags = [
    @arg.FlagArg("draft", short='d'),
    @arg.FlagArg("prerelease", short='p'),
  ]
  @arg.Command(
    cmd,
    about="Manage GitHub releases",
    arg_required_else_help=true,
    subcommands=[
      ..asset_commands(),
      @arg.Command(
        "verify",
        about="Verify a signed GitHub release",
        options=verify,
        positionals=[@arg.PositionArg("tag")],
      ),
      @arg.Command(
        "verify-asset",
        about="Verify a local file against a signed release",
        options=verify,
        positionals=[
          @arg.PositionArg("paths", num_args=@arg.ValueRange(lower=1, upper=2)),
        ],
      ),
      ..list_commands(
        about="List releases",
        options=[
          @arg.OptionArg("order", short='O'),
          ..output_options,
          limit_option,
        ],
        flags=[
          @arg.FlagArg("exclude-drafts"),
          @arg.FlagArg("exclude-pre-releases"),
        ],
      ),
      @arg.Command(
        "view",
        about="View a release or the latest release",
        options=output_options,
        flags=[web_flag],
        positionals=[@arg.PositionArg("tag")],
      ),
      @arg.Command(
        "create",
        about="Create a release",
        positionals=tag,
        options=[
          @arg.OptionArg("discussion-category"),
          @arg.OptionArg("notes-start-tag"),
          ..options,
        ],
        flags=[
          @arg.FlagArg("fail-on-no-commits"),
          @arg.FlagArg("latest"),
          @arg.FlagArg("notes-from-tag", conflicts_with=[
            "notes", "notes-file", "generate-notes", "notes-start-tag",
          ]),
          ..flags,
          @arg.FlagArg("generate-notes"),
          @arg.FlagArg("verify-tag"),
        ],
      ),
      @arg.Command(
        "edit",
        about="Edit a release",
        positionals=tag,
        options=[
          @arg.OptionArg("discussion-category"),
          @arg.OptionArg("new-tag", long="tag"),
          ..options,
        ],
        flags=[@arg.FlagArg("latest"), @arg.FlagArg("verify-tag"), ..flags],
      ),
      @arg.Command("delete", about="Delete a release", positionals=tag, flags=[
        @arg.FlagArg("cleanup-tag"),
        @arg.FlagArg("yes", short='y', required=true),
      ]),
    ],
  )
}
