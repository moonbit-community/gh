///|
pub async fn git(args : Array[String]) -> String {
  let result = @subprocess.run(
    "git",
    args,
    stdout=Collect,
    stderr=Collect,
    extra_env={ "LC_ALL": "C" },
    accepted_exit_code=_ => true,
  ) catch {
    _ => raise Failure("git could not complete " + args[0])
  }
  if result.exit_code != 0 {
    let detail = if args is ["remote", "get-url", ..] {
      result.stderr_text()
    } else {
      "git could not complete " + args[0]
    }
    raise Failure("failed to run git: " + detail)
  }
  result.stdout_text().trim_end().to_owned()
}

///|
pub async fn open_url(url : String) -> Unit {
  let tool = match @async.platform {
    MacOS => "/usr/bin/open"
    Windows => "explorer.exe"
    _ => "xdg-open"
  }
  ignore(
    @subprocess.run(tool, [url], stdout=Discard, stderr=Discard, accepted_exit_code=code => {
      code == 0
    }) catch {
      _ => raise Failure("could not open browser")
    },
  )
}

///|
pub async fn shell(script : String, args : Array[String]) -> Int32 {
  let command = if script.contains("$") { script } else { script + " \"$@\"" }
  @subprocess.run("sh", ["-c", command, "gh", ..args], accepted_exit_code=_ => {
    true
  }).exit_code
}

///|
pub async fn clipboard(code : String) -> Unit {
  let tool = match @async.platform {
    MacOS => ["pbcopy"]
    Windows => ["clip.exe"]
    _ => ["xclip", "-selection", "clipboard"]
  }
  @async.with_task_group(group => {
    let child = @subprocess.spawn(
      group,
      tool[0],
      tool[1:].to_owned(),
      stdin=FeedFromParent,
    )
    child.stdin.write(@utf8.encode(code))
    child.stdin.close()
    guard child.wait() == 0 else { raise Failure("could not copy code") }
  })
}

///|
pub async fn edit(editor : String, content : String) -> String {
  guard @shellwords.split(editor) is Ok([bin, .. args]) else {
    raise Failure("invalid editor command")
  }
  let dir = @fs.tmpdir(prefix="gh-")
  defer @fs.remove(dir, recursive=true)
  let path = dir + "/body.md"
  @fs.write_text(path, content)
  guard @subprocess.run(bin, [..args, path]).exit_code == 0 else {
    raise Failure("editor exited unsuccessfully")
  }
  @fs.read_text(path).trim_end().to_owned()
}

///|
pub async fn execute(bin : String, args : Array[String]) -> Int32 {
  @subprocess.run(bin, args, accepted_exit_code=_ => true).exit_code catch {
    _ => raise Failure("could not start " + bin)
  }
}

///|
pub async fn ssh_config(args : Array[String]) -> String {
  let result = @subprocess.run(
    "ssh",
    ["-G", ..args],
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
  )
  guard result.exit_code == 0 else {
    raise Failure("could not load ssh configuration")
  }
  result.stdout_text()
}

///|
/// Keep interactive SSH attached to the controlling terminal. SCP diagnostics
/// go to stderr. Only creation logs displayed on a terminal need filtering.
pub async fn remote(mode : @host.Remote, args : Array[String]) -> Int32 {
  match mode {
    Shell => execute("ssh", args)
    Copy => @subprocess.run("scp", args, stdin=Empty, stdout=Stderr).exit_code
    TerminalLog => {
      let mut code = 1
      @async.with_task_group(group => {
        let proc = @subprocess.spawn(group, "ssh", args, stdout=Collect)
        while proc.stdout.read() is Some(bytes) {
          @stdio.stdout.write(
            Bytes::from_iter(
              bytes
              .iter()
              .filter(b => (b >= 32 && b != 127) || b == 9 || b == 10 || b == 13),
            ),
          )
        }
        code = proc.wait()
      })
      code
    }
  }
}

///|
/// Ad-hoc sign the staged arm64 executable using the same metadata policy
/// as GitHub CLI. The installed version is untouched if signing fails.
pub async fn sign_extension(path : String) -> Unit {
  ignore(
    @subprocess.run(
      "/usr/bin/codesign",
      [
        "--sign",
        "-",
        "--force",
        "--preserve-metadata=entitlements,requirements,flags,runtime",
        @fs.realpath(path),
      ],
      stdin=Empty,
      stdout=Discard,
      stderr=Discard,
      accepted_exit_code=code => code == 0,
    ) catch {
      _ => raise Failure("failed to codesign downloaded binary")
    },
  )
}
