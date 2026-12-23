///|
async fn Context::connection_info(self : Context, name : String) -> Json {
  let request = @http.Request::get("user/codespaces/" + name)
    .query("internal", "true")
    .query("refresh", "true")
  let reply = self.client.send(request)
  if reply.failed() {
    raise Diagnostic(
      "getting full codespace details: " +
      self.client.codespace_error(request.url, reply),
    )
  }
  reply.json()
}

///|
fn local_port(text : String) -> Int32 raise {
  if text == "0" {
    0
  } else {
    port_number(text[:])
  }
}

///|
fn port_pairs(args : @cli.Arguments) -> Array[(Int32, Int32)] raise {
  let result = []
  for pair in args.values("ports") {
    guard pair.split_once(":") is Some((from, to)) else {
      raise Diagnostic(
        "get port pairs: port pair: " +
        Json::string(pair).stringify() +
        " is not valid",
      )
    }
    for (kind, value) in [("remote", from), ("local", to)] {
      if !(value =~ re"^[0-9]+$") {
        let literal = Json::string(value.to_owned()).stringify()
        raise Diagnostic(
          "get port pairs: convert \{kind} port to int: strconv.Atoi: parsing \{literal}: invalid syntax",
        )
      }
    }
    result.push((port_number(from), local_port(to.to_owned())))
  }
  result
}

///|
async fn Context::ready_space(
  self : Context,
  name : String,
  initial : Json,
) -> Json {
  let mut row = initial
  let mut starting = false
  let deadline = @async.now() + 300000L
  for ;; {
    if row is { "pending_operation": true, .. } {
      raise Diagnostic(
        "codespace is disabled while it has a pending operation: " +
        @ops.text(row, "pending_operation_disabled_reason"),
      )
    }
    let state = @ops.text(row, "state")
    if state == "Available" &&
      row
      is {
        "connection": {
          "tunnelProperties": { "connectAccessToken": String(_), .. },
          ..
        },
        ..
      } {
      break row
    }
    guard !state.is_empty() && @async.now() < deadline else {
      raise Failure("timed out while waiting for the codespace to start")
    }
    if state == "Shutdown" && !starting {
      ignore(
        self.client.request(
          @http.Request::post("user/codespaces/" + name + "/start"),
        ),
      )
      starting = true
    } else {
      @async.sleep(2000)
    }
    row = self.connection_info(name)
  }
}

///|
async fn Context::space_connection(
  self : Context,
  name : String,
  action : ConnectionAction,
) -> Unit {
  let args = self.args
  guard name =~ re"^[a-zA-Z0-9][a-zA-Z0-9\-]*$" else {
    raise Failure("invalid codespace name")
  }
  let initial = self.connection_info(name)
  if action is Rebuild && @ops.text(initial, "state") == "Rebuilding" {
    return self.app.io.print("\{name} is already rebuilding\n")
  }
  let space = self.ready_space(name, initial)
  let endpoint = self.client.relay_endpoint(space)
  (self.app.connect)(endpoint, tunnel => {
    let session : @cs.Session = { client: self.client, space, tunnel, }
    match action {
      Forward(pairs) => {
        let all = args.flag("all-interfaces")
        @async.with_task_group(group => {
          for (remote, bind_port) in pairs {
            group.spawn_bg(() => {
              session.listen(remote, bind_port~, all~, internal=false, assigned => {
                let host = if all { "0.0.0.0" } else { "127.0.0.1" }
                (self.app.io.stderr)(
                  "Forwarding ports: remote \{remote} <=> local \{host}:\{assigned}\n",
                )
              })
            })
          }
        })
      }
      Rebuild => {
        session.rpc().rebuild(args.flag("full"))
        self.app.io.print("\{name} is rebuilding\n")
      }
      Jupyter => {
        let (port, url) = session.rpc().jupyter()
        session.listen(port, internal=false, assigned => {
          let target = url(assigned)
          (self.app.io.open_url)(target)
          self.app.io.print(target + "\n")
        })
      }
      Remote(command) => self.run_ssh(session, session.rpc(), command)
    }
  })
}
