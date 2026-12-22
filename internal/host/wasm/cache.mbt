///|
fn cache_dir() -> String raise {
  let base = match
    (@env.get_env_var("GH_CACHE_DIR"), @env.get_env_var("XDG_CACHE_HOME")) {
    (Some(dir), _) if !dir.is_empty() => dir
    (_, Some(dir)) if !dir.is_empty() => dir + "/gh"
    _ =>
      @env.get_env_var("HOME").unwrap_or_error(Failure("set GH_CACHE_DIR")) +
      "/.cache/gh"
  }
  base + "/moonx-http"
}

///|
pub async fn read_cache(key : String) -> String? {
  try @fs.read_text(cache_dir() + "/" + key) catch {
    _ => None
  } noraise {
    s => Some(s)
  }
}

///|
pub async fn write_cache(key : String, text : String) -> Unit {
  let dir = cache_dir()
  @fs.mkdir(dir, recursive=true, permission=0o700, allow_existing=true)
  guard @fs.kind(dir, follow_symlink=false) is Directory else {
    raise Failure("invalid cache directory")
  }
  replace_file(dir + "/" + key, @utf8.encode(text))
}

///|
pub async fn clear_cache() -> Unit {
  let dir = cache_dir()
  if !@fs.exists(dir) {
    return
  }
  guard @fs.kind(dir, follow_symlink=false) is Directory else {
    raise Failure("invalid cache directory")
  }
  for key in @fs.readdir(dir) {
    if key =~ re"^[a-zA-Z0-9_\-]{43}$" {
      @fs.remove(dir + "/" + key, allow_missing=true)
    }
  }
}
