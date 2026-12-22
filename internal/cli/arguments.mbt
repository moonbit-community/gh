///|
fn ticket_url(
  args : @arg.Matches,
  command : Command,
) -> (String, String)? raise {
  guard args.values.get("number").bind(ns => ns.last()) is Some(text) &&
    text.strip_prefix("https://") is Some(path) else {
    return None
  }
  let path = path.before("#").unwrap_or(path)
  guard path.trim_end(chars="/").split("/").collect()
    is [host, owner, repo, kind, n] &&
    (
      (command is Pull && kind == "pull") ||
      (command is Issue && kind == "issues") ||
      (command is Discussion && kind == "discussions")
    ) else {
    raise Failure("invalid GitHub issue, discussion or PR URL")
  }
  ignore(positive(n.to_owned(), "number"))
  Some(("\{host}/\{owner}/\{repo}", n.to_owned()))
}

///|
pub struct Arguments {
  command : Command
  action : String
  nested : String
  repository : String?
  priv matches : @arg.Matches
}

///|
pub fn Arguments::value(self : Arguments, name : String) -> String? {
  self.matches.values.get(name).bind(values => values.last())
}

///|
pub fn Arguments::values(self : Arguments, name : String) -> Array[String] {
  self.matches.values.get(name).unwrap_or([])
}

///|
pub fn Arguments::flag_value(self : Arguments, name : String) -> Bool? {
  self.matches.flags.get(name)
}

///|
pub fn Arguments::flag(self : Arguments, name : String) -> Bool {
  self.flag_value(name) == Some(true)
}

///|
pub fn Arguments::required(self : Arguments, name : String) -> String raise {
  self.value(name).unwrap_or_error(Failure("missing " + name))
}

///|
pub fn positive(input : String, name : String) -> Int32 raise {
  let n = @string.parse_int(input) catch { _ => 0 }
  guard n > 0 else { raise Failure(name + " must be a positive integer") }
  n
}

///|
pub fn Arguments::limit(self : Arguments) -> Int32 raise {
  positive(self.value("limit").unwrap_or("30"), "limit")
}

///|
pub fn Arguments::csv(self : Arguments, name : String) -> Array[String] {
  self
  .values(name)
  .iter()
  .flat_map(s => s.split(","))
  .map(s => s.trim().to_owned())
  .collect()
}
