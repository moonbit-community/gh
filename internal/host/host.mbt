///|
pub(all) struct Host {
  env : (String) -> String?
  shell : async (String, Array[String]) -> Int32
  clipboard : async (String) -> Unit
  edit : async (String, String) -> String
  exists : async (String) -> Bool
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
