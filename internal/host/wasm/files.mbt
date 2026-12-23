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

///|
pub async fn entries(path : String) -> Array[(String, @host.Entry)] {
  if !@fs.exists(path) {
    return []
  }
  let names = @fs.readdir(path)
  names.sort_by(String::lexical_compare)
  let result = []
  for name in names {
    match @fs.kind(path + "/" + name, follow_symlink=false) {
      Regular => result.push((name, @host.File))
      Directory => result.push((name, @host.Folder))
      SymLink => result.push((name, @host.Link))
      _ => ()
    }
  }
  result
}

///|
pub async fn link(source : String, dest : String) -> Unit {
  @fs.symlink(target=@fs.realpath(source), dest)
}

///|
pub async fn read_line() -> String? {
  let line = @stdio.stdin.read_until(b"\n")
  line.map(bytes => @utf8.decode(bytes).trim_end(chars="\r\n").to_owned())
}

///|
/// Build the entire directory on the destination filesystem. An interrupted
/// download should never leave a half-written SKILL.md in an agent's path.
pub async fn install(
  dest : String,
  files : Map[String, Bytes],
  replace : Bool,
) -> Unit {
  let suffix = @base64.encode(
    @env.rand(12).unwrap_or_error(Failure("no random source")),
    url_safe=true,
  )
  let stage = dest + ".new-" + suffix
  let old = dest + ".old-" + suffix
  @fs.mkdir(stage, permission=0o700)
  errdefer @fs.remove(stage, recursive=true, allow_missing=true)
  for name, data in files {
    guard name.split("/").collect() is [.. parents, file] else {
      raise Failure("empty skill path")
    }
    let mut dir = stage
    for parent in parents {
      dir = dir + "/" + parent.to_owned()
      create_directory(dir)
    }
    @fs.write_binary(dir + "/" + file.to_owned(), data, create_mode=CreateNew)
  }
  if @fs.exists(dest) {
    guard replace &&
      @fs.kind(dest, follow_symlink=false) is Directory &&
      !@fs.exists(dest + "/.git") &&
      @fs.kind(dest + "/SKILL.md", follow_symlink=false) is Regular else {
      raise Failure("refusing to replace " + dest)
    }
    @fs.rename(dest, old, replace=false)
    {
      errdefer @async.protect_from_cancel(() => {
        @fs.rename(old, dest, replace=false)
      })
      @fs.rename(stage, dest, replace=false)
    }
    @fs.remove(old, recursive=true)
  } else {
    @fs.rename(stage, dest, replace=false)
  }
}

///|
/// Darwin's /dev/fd path describes the descriptor node. Duplicating it lets
/// moonrun inspect the underlying handle without reading stdin.
pub async fn terminal(fd : Int32) -> Bool {
  try {
    match @async.platform {
      MacOS => {
        let file = @fs.open(
          "/dev/fd/\{fd}",
          mode=if fd == 0 { ReadOnly } else { WriteOnly },
          create_mode=OpenExisting,
        )
        defer file.close()
        file.kind() is Console
      }
      Linux => @fs.kind("/proc/self/fd/\{fd}") is (Console | CharDevice)
      _ => @env.get_env_var("WT_SESSION") is Some(_)
    }
  } catch {
    _ => false
  }
}
