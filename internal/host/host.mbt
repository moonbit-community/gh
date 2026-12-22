///|
pub(all) struct Host {
  env : (String) -> String?
  read : async (String) -> Bytes
  write : async (String, Bytes, Bool) -> Unit
  directory : async (String) -> Unit
  git : async (Array[String]) -> String
  open_url : async (String) -> Unit
  stdout : async (Bytes) -> Unit
  stderr : async (String) -> Unit
}

///|
pub async fn Host::print(self : Host, text : String) -> Unit {
  (self.stdout)(@utf8.encode(text))
}

///|
pub async fn Host::current_branch(self : Host) -> String {
  (self.git)(["symbolic-ref", "--quiet", "--short", "HEAD"])
}
