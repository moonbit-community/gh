///|
fn read_zip(bytes : Bytes) -> @zip.Archive raise {
  @zip.read_all(
    bytes,
    limits=@zip.ReadLimits(
      max_entries=10000,
      max_entry_uncompressed_bytes=64 * 1024 * 1024,
      max_total_uncompressed_bytes=128 * 1024 * 1024,
    ),
  ) catch {
    _ => raise Failure("invalid or oversized ZIP archive")
  }
}

///|
async fn Context::artifacts(self : Context) -> Unit {
  let args = self.args
  let filters = patterns(args)
  let names = args.values("name")
  let dir = args.value("dir").unwrap_or(".")
  let base = @ops.actions_path(self.repository())
  let prefix = if args.value("id") is Some(id) {
    guard id =~ re"^[1-9][0-9]*$" else { raise Failure("invalid run ID") }
    "\{base}/runs/\{id}"
  } else {
    if filters.is_empty() && names.is_empty() {
      raise Failure("provide a run ID, name or pattern")
    }
    base
  }
  let rows = @ops.collect(
    self.client,
    @http.Request::get(prefix + "/artifacts"),
    @int.MAX_VALUE,
    envelope="artifacts",
  )
  let selected : Map[String, String] = Map([])
  for row in rows {
    let name = @ops.text(row, "name")
    if row is { "expired": true, .. } || selected.contains(name) {
      continue
    }
    if (!names.is_empty() || !filters.is_empty()) &&
      !names.contains(name) &&
      !@glob.match_any_pattern(filters, name) {
      continue
    }
    let id = @ops.text(row, "id")
    guard id =~ re"^[0-9]+$" else { raise Failure("invalid artifact ID") }
    selected[safe_name(name)] = id
  }
  guard !selected.is_empty() else { raise Failure("no matching artifacts") }
  (self.app.io.directory)(dir)
  for name, id in selected {
    let dest = if selected.length() > 1 { dir + "/" + name } else { dir }
    let archive = read_zip(self.client.download("\{base}/artifacts/\{id}/zip"))
    (self.app.io.directory)(dest)
    for entry in archive.entries() {
      let parts = entry.name().trim_end(chars="/").split("/").collect()
      guard parts is [.. parents, file] else {
        raise Failure("invalid archive path")
      }
      let mut path = dest
      for parent in parents {
        path = path + "/" + safe_name(parent.to_owned())
        (self.app.io.directory)(path)
      }
      path = path + "/" + safe_name(file.to_owned())
      if entry.name().has_suffix("/") {
        (self.app.io.directory)(path)
      } else {
        (self.app.io.write)(path, entry.data().to_owned(), false)
      }
    }
  }
}

///|
async fn Context::logs(self : Context, id : String, attempt : String) -> Unit {
  let path = "\{@ops.actions_path(self.repository())}/runs/\{id}\{attempt}"
  let logs = read_zip(self.client.download(path + "/logs"))
  let failures = []
  if self.args.flag("log-failed") {
    let jobs = @ops.collect(
      self.client,
      @http.Request::get(path + "/jobs"),
      @int.MAX_VALUE,
      envelope="jobs",
    )
    for job in jobs {
      if job is { "conclusion": "failure", "name": String(name), .. } {
        failures.push(name)
      }
    }
  }
  for entry in logs.entries() {
    let name = entry.name()
    if name.contains("/") || !name.has_suffix(".txt") {
      continue
    }
    if self.args.flag("log-failed") && !failures.any(job => name.contains(job)) {
      continue
    }
    let text = @utf8.decode(entry.data()).replace_all(old="\u001b", new="")
    self.app.io.print(text)
  }
}
