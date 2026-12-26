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
pub async fn read_config(name : String) -> String? {
  guard @host.config_dir(@env.get_env_var) is Some(dir) else { return None }
  let path = dir + "/" + name
  if !@fs.exists(path) {
    return None
  }
  Some(@fs.read_text(path) catch { _ => raise Failure("cannot read " + name) })
}

///|
pub async fn write_config(name : String, text : String) -> Unit {
  guard @host.config_dir(@env.get_env_var) is Some(dir) else {
    raise Failure("set GH_CONFIG_DIR")
  }
  @fs.mkdir(dir, recursive=true, permission=0o700, allow_existing=true)
  replace_file(dir + "/" + name, @utf8.encode(text))
}

///|
async fn replace_file(path : String, bytes : Bytes) -> Unit {
  write_stream(path, true, write => write(bytes))
}

///|
/// Stage beside the destination. A failed download must never truncate a
/// previous file, even when the caller has explicitly enabled replacement.
pub async fn write_stream(
  path : String,
  clobber : Bool,
  produce : async (async (Bytes) -> Unit) -> Unit,
) -> Unit {
  let suffix = @base64.encode(
    @env.rand(12).unwrap_or_error(Failure("no random source")),
    url_safe=true,
  )
  let tmp = path + "." + suffix + ".tmp"
  let file = @fs.open(
    tmp,
    mode=WriteOnly,
    permission=0o600,
    create_mode=CreateNew,
  ) catch {
    _ => raise Failure("cannot write file")
  }
  errdefer @async.protect_from_cancel(() => @fs.remove(tmp, allow_missing=true))
  {
    defer file.close()
    produce(chunk => {
      file.write(chunk) catch {
        _ => raise Failure("cannot write file")
      }
    })
  }
  @fs.rename(tmp, path, replace=clobber) catch {
    _ => raise Failure("cannot write " + path)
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
/// Stage the entire skill or extension on the destination filesystem.
pub async fn install(
  dest : String,
  files : Map[String, Bytes],
  replace : Bool,
  kind : @host.InstallKind,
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
    guard name
      .split("/")
      .all(p => !(p is ("" | "." | "..")) && !p.contains_any(chars="\\:")) &&
      name.split("/").collect() is [.. parents, file] else {
      raise Failure("invalid install path")
    }
    let mut dir = stage
    for parent in parents {
      dir = dir + "/" + parent.to_owned()
      create_directory(dir)
    }
    let executable = kind is Extension(bin, ..) && name == bin
    @fs.write_binary(
      dir + "/" + file.to_owned(),
      data,
      permission=if executable { 0o755 } else { 0o644 },
      create_mode=CreateNew,
    )
  }
  if kind is Extension(bin, sign=true) {
    @host_process.sign_extension(stage + "/" + bin)
  }
  if @fs.exists(dest) {
    guard replace &&
      @fs.kind(dest, follow_symlink=false) is Directory &&
      !@fs.exists(dest + "/.git") &&
      (match kind {
        Skill => @fs.kind(dest + "/SKILL.md", follow_symlink=false) is Regular
        Extension(bin, ..) =>
          @fs.kind(dest + "/manifest.yml", follow_symlink=false) is Regular &&
          @fs.kind(dest + "/" + bin, follow_symlink=false) is Regular
      }) else {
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
      Linux => {
        let path = "/proc/self/fd/\{fd}"
        match @fs.kind(path) {
          Console => true
          CharDevice => {
            let device = @fs.realpath(path)
            device.has_prefix("/dev/pts/") ||
            device.has_prefix("/dev/tty") ||
            device == "/dev/console"
          }
          _ => false
        }
      }
      _ => @env.get_env_var("WT_SESSION") is Some(_)
    }
  } catch {
    _ => false
  }
}
