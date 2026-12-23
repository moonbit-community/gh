///|
priv struct RemoteCommand {
  flags : Array[String]
  operands : Array[String]
  identity : String?
  config : String?
}

///|
fn remote_command(args : @cli.Arguments) -> RemoteCommand raise {
  let copy = args.action == "cp"
  let raw = args.values("args")
  if copy && raw.length() < 2 {
    raise Diagnostic("cp requires source and destination arguments")
  }
  let unary = if copy { "cFiJloPS" } else { "bcDeFIiLlmOopRSWw" }
  let flags = if copy && args.flag("recursive") { ["-r"] } else { [] }
  let mut identity = None
  let mut config = None
  let mut i = 0
  while i < raw.length() && raw[i].has_prefix("-") {
    let arg = raw[i]
    flags.push(arg)
    i += 1
    if arg.length() == 2 && unary.contains(arg[1:]) {
      guard i < raw.length() else {
        if arg == "-i" {
          raise Diagnostic("selecting ssh keys: missing value to -i argument")
        }
        raise Diagnostic("flag: \{arg} requires an argument")
      }
      if arg == "-i" && identity is None {
        identity = Some(raw[i])
      }
      if arg == "-F" {
        config = Some(raw[i])
      }
      flags.push(raw[i])
      i += 1
    }
  }
  let operands = raw[i:].to_owned()
  if copy {
    @cli.check_copy(operands)
  }
  { flags, operands, identity, config, }
}

///|
fn scp_path(arg : String, dest : String, expand : Bool) -> String {
  if arg.strip_prefix("remote:") is Some(rest) {
    let value = rest.to_owned()
    let path = if expand {
      value
    } else {
      "'" + value.replace_all(old="'", new="'\\''") + "'"
    }
    return dest + ":" + path
  }
  if arg =~ re"^[^/]*:" &&
    !(@async.platform is Windows && arg =~ re"^[A-Za-z]:[\\/]") {
    return "./" + arg
  }
  arg
}

///|
fn ssh_home(io : @host.Host) -> String raise {
  match ((io.env)("HOME"), (io.env)("USERPROFILE")) {
    (Some(home), _) | (_, Some(home)) if !home.is_empty() => home
    _ => raise Failure("could not find SSH home directory")
  }
}

///|
async fn Context::identity(
  self : Context,
  command : RemoteCommand,
) -> (String, String) {
  let io = self.app.io
  let home = ssh_home(io)
  let folder = home + "/.ssh"
  let auto = folder + "/codespaces.auto"
  async fn exists(path : String) -> Bool {
    (io.exists)(path) && (io.exists)(path + ".pub")
  }
  let mut path = command.identity.unwrap_or(auto)
  if command.identity is None && !exists(auto) {
    let options = match command.config {
      Some(file) => ["-F", file]
      None => []
    }
    options.push(self.args.value("profile").unwrap_or("localhost"))
    let config = (io.ssh_config)(options)
    for line in config.split("\n") {
      guard line.trim().strip_prefix("identityfile ") is Some(value) else {
        continue
      }
      let key = if value.strip_prefix("~/") is Some(rest) {
        home + "/" + rest.to_owned()
      } else {
        value.to_owned()
      }
      if exists(key) {
        path = key
        break
      }
    }
  }
  if path == auto && !exists(auto) {
    guard !(io.exists)(auto) && !(io.exists)(auto + ".pub") else {
      raise Failure("incomplete codespaces.auto SSH key pair")
    }
    let (private_key, public_key) = @cs.automatic_key()
    (io.directory)(folder)
    (io.create_private)(auto, private_key)
    errdefer @async.protect_from_cancel(() => (io.remove)(auto))
    (io.create_private)(auto + ".pub", public_key)
  }
  let key = @utf8.decode((io.read)(path + ".pub")).trim().to_owned()
  guard !key.is_empty() && !key.contains_any(chars="\r\n") else {
    raise Failure("invalid SSH public key")
  }
  (path, key)
}

///|
fn Context::validate_ssh(self : Context) -> Unit raise {
  let args = self.args
  if args.flag("stdio") {
    guard args.value("codespace") is Some(_) else {
      raise Diagnostic("`--stdio` requires explicit `--codespace`")
    }
    if args.flag("config") {
      raise Diagnostic("cannot use `--stdio` with `--config`")
    }
  }
  if args.flag("stdio") || args.flag("config") {
    let mode = if args.flag("stdio") { "stdio" } else { "config" }
    for key in ["profile", "server-port"] {
      if args.value(key) is Some(v) &&
        v != "" &&
        !(key == "server-port" && v == "0") {
        raise Diagnostic("cannot use `--\{mode}` with `--\{key}`")
      }
    }
  }
  if args.value("profile") is Some(p) &&
    (p.has_prefix("-") || p.contains_any(chars="\r\n")) {
    raise Failure("invalid SSH profile")
  }
}

///|
async fn Context::ssh_config(
  self : Context,
  space : Json,
  user : String,
) -> Unit {
  let name = @ops.text(space, "name")
  let branch = @ops.text(@ops.field(space, "git_status"), "ref").replace_all(
    old="/",
    new="-",
  )
  let key = ssh_home(self.app.io) + "/.ssh/codespaces.auto"
  guard name =~ re"^[A-Za-z0-9\-]+$" &&
    !branch.contains_any(chars="\r\n\t *?!") &&
    !key.contains_any(chars="\r\n\"%") else {
    raise Failure("invalid OpenSSH configuration")
  }
  let quoted = "'" + key.replace_all(old="'", new="'\\''") + "'"
  self.app.io.print(
    [
      "Host cs.\{name}.\{branch}",
      "\tUser \{user}",
      "\tProxyCommand moonx cli/gh cs ssh -c \{name} --stdio -- -i \{quoted}",
      "\tUserKnownHostsFile=/dev/null",
      "\tStrictHostKeyChecking no",
      "\tLogLevel quiet",
      "\tControlMaster auto",
      "\tIdentityFile \"\{key}\"",
      "",
      "",
    ].join("\n"),
  )
}

///|
async fn Context::run_ssh(
  self : Context,
  session : @cs.Session,
  rpc : @cs.Rpc,
  command : RemoteCommand,
) -> Unit {
  let args = self.args
  let io = self.app.io
  let logs = args.action == "logs"
  let copy = args.action == "cp"
  let (key, public_key) = if logs || args.flag("config") {
    ("", "")
  } else {
    self.identity(command)
  }
  let (port, user) = rpc.ssh(public_key)
  if args.flag("config") {
    return self.ssh_config(session.space, user)
  }
  @async.with_task_group(group => {
    if !logs {
      group.spawn_bg(() => rpc.heartbeat(), no_wait=true)
    }
    if args.flag("stdio") {
      return session.proxy(port, io.read_chunk, io.stdout)
    }
    let bind_port = local_port(args.value("server-port").unwrap_or("0"))
    session.listen(port, bind_port~, internal=true, assigned => {
      let destination = args.value("profile").unwrap_or(user + "@localhost")
      let flags = if !logs && command.identity is None {
        ["-i", key]
      } else {
        []
      }
      flags.append(command.flags)
      let connection = [
        if copy {
          "-P"
        } else {
          "-p"
        },
        assigned.to_string(),
        "-o",
        "NoHostAuthenticationForLocalhost=yes",
        "-o",
        "PasswordAuthentication=no",
        "-C",
      ]
      if args.value("server-port") is Some(_) {
        (io.stderr)(
          "Connection Details: ssh \{destination} [" +
          connection.join(" ") +
          "]\n",
        )
      }
      flags.append(connection)
      if copy {
        for arg in command.operands {
          flags.push(scp_path(arg, destination, args.flag("expand")))
        }
      } else {
        flags.push(destination)
        if logs {
          let tool = if args.flag("follow") { "tail -f" } else { "cat" }
          flags.push(
            tool + " /workspaces/.codespaces/.persistedshare/creation.log",
          )
        } else {
          flags.append(command.operands)
        }
      }
      let mode : @host.Remote = if copy {
        Copy
      } else if logs && (io.terminal)(1) {
        TerminalLog
      } else {
        Shell
      }
      let code = (io.remote)(mode, flags)
      if code != 0 {
        let reason = if logs { "error retrieving logs" } else { "shell closed" }
        raise Diagnostic("\{reason}: exit status \{code}")
      }
    })
  })
}
