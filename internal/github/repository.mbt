///|
/// Identity used for a single command. No filesystem lookups occur here.
pub struct Repository {
  host : String
  owner : String
  name : String
}

///|
pub fn hostname(value : String) -> String raise {
  let host = value.to_lower()
  guard host.length() <= 253 &&
    host
    .split(".")
    .all(label => {
      !label.is_empty() &&
      label.length() <= 63 &&
      !label.has_prefix("-") &&
      !label.has_suffix("-") &&
      label
      .iter()
      .all(c => c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '-')
    }) else {
    raise Failure("invalid hostname")
  }
  host
}

///|
pub fn Repository::parse(
  value : String,
  default_host~ : String,
) -> Repository raise {
  let path = match value[:] {
    [.. "https://", .. path] | [.. "ssh://git@", .. path] => path
    [.. "git@", .. remote] => remote.replace(old=":", new="/")
    path => path
  }
  let path = path.trim_end(chars="/")
  let (host, owner, name) = match path.split("/").collect() {
    [owner, name] => (default_host, owner, name)
    [host, owner, name] => (host.to_owned(), owner, name)
    _ => raise Failure("expected [HOST/]OWNER/REPO")
  }
  let name = name.strip_suffix(".git").unwrap_or(name)
  for part in [owner, name] {
    guard !(part is ("" | "." | "..")) &&
      part
      .iter()
      .all(c => {
        c.is_ascii_alphabetic() || c.is_ascii_digit() || c is ('-' | '_' | '.')
      }) else {
      raise Failure("invalid repository name")
    }
  }
  { host: hostname(host), owner: owner.to_owned(), name: name.to_owned(), }
}

///|
pub fn Repository::slug(self : Repository) -> String {
  "\{self.owner}/\{self.name}"
}
