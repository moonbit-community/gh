///|
pub(all) struct Store {
  read : async (String) -> String?
  replace : async (String, String) -> Unit
  lookup : async (String, String) -> String?
  update : async (String, String, String?) -> Unit
}

///|
type Section = Map[String, @yaml.Yaml]

///|
async fn Store::load(self : Store, name : String) -> Section {
  guard (self.read)(name) is Some(text) && !text.trim().is_empty() else {
    return Map([])
  }
  let documents = @yaml.Yaml::load_from_string(text) catch {
    _ => raise Failure("cannot parse " + name)
  }
  guard documents is [Map(data)] else {
    raise Failure("expected a mapping in " + name)
  }
  data
}

///|
async fn Store::write(self : Store, name : String, data : Section) -> Unit {
  let document = @yaml.Yaml::Map(data)
  let text = document.dump()
  guard @yaml.Yaml::load_from_string(text) == [document] else {
    raise Failure("cannot preserve " + name)
  }
  (self.replace)(name, text)
}

///|
fn section(data : Section, name : String) -> Section raise {
  match data.get(name) {
    Some(Map(map)) => map
    None | Some(Null) => Map([])
    _ => raise Failure("invalid configuration section")
  }
}

///|
fn string_value(data : Section, name : String) -> String? {
  if data.get(name) is Some(String(s)) && !s.is_empty() {
    Some(s)
  } else {
    None
  }
}

///|
pub async fn Store::git_protocol(self : Store, host : String?) -> String {
  if host is Some(host) &&
    string_value(section(self.load("hosts.yml"), host), "git_protocol")
    is Some(value) {
    return value
  }
  string_value(self.load("config.yml"), "git_protocol").unwrap_or("https")
}

///|
pub async fn Store::set_git_protocol(
  self : Store,
  host : String?,
  value : String,
) -> Unit {
  if !(value is ("https" | "ssh")) {
    raise Failure("expected https or ssh")
  }
  if host is Some(host) {
    let hosts = self.load("hosts.yml")
    let data = section(hosts, host)
    data["git_protocol"] = String(value)
    hosts[host] = Map(data)
    self.write("hosts.yml", hosts)
  } else {
    let data = self.load("config.yml")
    data["git_protocol"] = String(value)
    self.write("config.yml", data)
  }
}

///|
pub async fn Store::aliases(self : Store) -> Map[String, String] {
  let config = self.load("config.yml")
  let result : Map[String, String] = Map([])
  for name, item in section(config, "aliases") {
    if item is String(expansion) {
      result[name] = expansion
    }
  }
  result
}

///|
pub async fn Store::change_alias(
  self : Store,
  key : String,
  expansion : String?,
  clobber~ : Bool,
) -> Unit {
  self.edit_aliases(Map([(key, expansion)]), clobber~)
}

///|
pub async fn Store::import_aliases(
  self : Store,
  text : String,
  clobber~ : Bool,
) -> Unit {
  let documents = @yaml.Yaml::load_from_string(text) catch {
    _ => raise Failure("invalid YAML")
  }
  guard documents is [Map(items)] else {
    raise Failure("expected a map of aliases")
  }
  let edits = Map([])
  for key, value in items {
    guard value is String(str) else {
      raise Failure("expected an alias expansion")
    }
    edits[key] = Some(str)
  }
  self.edit_aliases(edits, clobber~)
}

///|
async fn Store::edit_aliases(
  self : Store,
  edits : Map[String, String?],
  clobber~ : Bool,
) -> Unit {
  let data = self.load("config.yml")
  let aliases = section(data, "aliases")
  for key, expansion in edits {
    guard key =~ re"^[a-zA-Z0-9][a-zA-Z0-9_.\-]*$" else {
      raise Failure("invalid alias name")
    }
    match expansion {
      Some(s) => {
        if aliases.contains(key) && !clobber {
          raise Failure("alias already exists, use --clobber to overwrite")
        }
        guard !s.has_prefix("!") && @shellwords.split(s) is Ok([_, ..]) else {
          raise Failure("expected a gh command")
        }
        aliases[key] = String(s)
      }
      None => {
        guard aliases.contains(key) else { raise Failure("alias not found") }
        aliases.remove(key)
      }
    }
  }
  data["aliases"] = Map(aliases)
  self.write("config.yml", data)
}
