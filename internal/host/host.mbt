///|
pub(all) struct Host {
  terminal : async (Int32) -> Bool
  remote : async (Remote, Array[String]) -> Int32
  read_chunk : async () -> Bytes?
  create_private : async (String, Bytes) -> Unit
  ssh_config : async (Array[String]) -> String
  env : (String) -> String?
  read_line : async () -> String?
  execute : async (String, Array[String]) -> Int32
  install : async (String, Map[String, Bytes], Bool) -> Unit
  realpath : async (String) -> String
  entries : async (String) -> Array[(String, Entry)]
  remove : async (String) -> Unit
  link : async (String, String) -> Unit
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
pub(all) enum Remote {
  Shell
  Copy
  TerminalLog
}

///|
pub async fn Host::print(self : Host, text : String) -> Unit {
  (self.stdout)(@utf8.encode(text))
}

///|
pub async fn Host::current_branch(self : Host) -> String {
  (self.git)(["symbolic-ref", "--quiet", "--short", "HEAD"])
}

///|
#derive(Eq)
pub(all) enum Entry {
  File
  Folder
  Link
}
