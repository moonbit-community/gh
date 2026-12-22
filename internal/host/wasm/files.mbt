///|
pub async fn read(path : String) -> Bytes {
  if path == "-" {
    @stdio.stdin.read_all()
  } else {
    @fs.read_binary(path) catch {
      _ => raise Failure("cannot read " + path)
    }
  }
}

///|
pub async fn create_directory(path : String) -> Unit {
  @fs.mkdir(path, allow_existing=true, recursive=true)
  guard @fs.kind(path, follow_symlink=false) is Directory else {
    raise Failure("expected a directory")
  }
}

///|
pub async fn write(path : String, bytes : Bytes, clobber : Bool) -> Unit {
  if clobber {
    replace_file(path, bytes)
  } else {
    @fs.write_binary(path, bytes, create_mode=CreateNew) catch {
      _ => raise Failure("cannot write " + path)
    }
  }
}

///|
fn config_dir() -> String? {
  match
    (@env.get_env_var("GH_CONFIG_DIR"), @env.get_env_var("XDG_CONFIG_HOME")) {
    (Some(dir), _) if !dir.is_empty() => Some(dir)
    (_, Some(dir)) if !dir.is_empty() => Some(dir + "/gh")
    _ => @env.get_env_var("HOME").map(home => home + "/.config/gh")
  }
}

///|
pub async fn read_config(name : String) -> String? {
  guard config_dir() is Some(dir) else { return None }
  let path = dir + "/" + name
  if !@fs.exists(path) {
    return None
  }
  Some(@fs.read_text(path) catch { _ => raise Failure("cannot read " + name) })
}

///|
pub async fn write_config(name : String, text : String) -> Unit {
  guard config_dir() is Some(dir) else { raise Failure("set GH_CONFIG_DIR") }
  @fs.mkdir(dir, recursive=true, permission=0o700, allow_existing=true)
  replace_file(dir + "/" + name, @utf8.encode(text))
}

///|
async fn replace_file(path : String, bytes : Bytes) -> Unit {
  let suffix = @base64.encode(
    @env.rand(12).unwrap_or_error(Failure("no random source")),
    url_safe=true,
  )
  let tmp = path + "." + suffix + ".tmp"
  @fs.write_binary(tmp, bytes, permission=0o600, create_mode=CreateNew) catch {
    _ => raise Failure("cannot write file")
  }
  @fs.rename(tmp, path, replace=true) catch {
    _ => {
      @fs.remove(tmp, allow_missing=true)
      raise Failure("cannot replace file")
    }
  }
}
