///|
async fn Context::pull_diff(self : Context, n : Int32) -> Unit {
  let args = self.args
  let repo = self.repository()
  let excludes = args.csv("exclude")
  guard excludes.all(@glob.is_valid_pattern) else {
    raise Failure("invalid exclusion pattern")
  }
  let color = args.value("color").unwrap_or("auto")
  guard color is ("auto" | "always" | "never") else {
    raise Failure("invalid color setting")
  }
  if args.flag("name-only") {
    let files = @ops.collect(
      self.client,
      @http.Request::get("repos/\{repo.slug()}/pulls/\{n}/files"),
      @int.MAX_VALUE,
    )
    for file in files {
      let name = @ops.text(file, "filename")
      if !@glob.match_any_pattern(excludes, name) {
        self.app.io.print(clean(name) + "\n")
      }
    }
    return
  }
  let bytes = @ops.diff(self.client, repo, n, patch=args.flag("patch"))
  let text = @utf8.decode(bytes)
  let result = StringBuilder()
  let mut skip = false
  for line in text.split("\n") {
    if line.has_prefix("diff --git ") {
      let name = line.rev_after(" b/").unwrap_or(line)
      skip = !excludes.is_empty() &&
        @glob.match_any_pattern(excludes, name.to_owned())
    }
    if skip {
      continue
    }
    let line = if args.flag("allow-escape-sequences") {
      line.to_owned()
    } else {
      line.to_owned().replace_all(old="\u001b", new="")
    }
    let style = if color != "always" {
      ""
    } else if line.has_prefix("+") {
      "32"
    } else if line.has_prefix("-") {
      "31"
    } else if line.has_prefix("@@") {
      "36"
    } else {
      ""
    }
    if !style.is_empty() {
      result.write_string("\u001b[" + style + "m" + line + "\u001b[0m")
    } else {
      result.write_string(line)
    }
    result.write_string("\n")
  }
  let output = result.to_string()
  self.app.io.print(output.strip_suffix("\n").unwrap_or(output[:]).to_owned())
}
