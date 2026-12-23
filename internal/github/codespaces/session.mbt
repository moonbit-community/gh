///|
pub(all) struct Session {
  client : @github.Client
  space : Json
  tunnel : @relay.Tunnel
}

///|
async fn Session::forward(
  self : Session,
  port : Int32,
  internal~ : Bool,
) -> Unit {
  self.client.forward_port(self.space, port, internal~)
  (self.tunnel.refresh)(port)
}

///|
pub async fn Session::proxy(
  self : Session,
  port : Int32,
  read : async () -> Bytes?,
  write : async (Bytes) -> Unit,
) -> Unit {
  self.forward(port, internal=true)
  self.copy(port, read, write)
}

///|
async fn Session::copy(
  self : Session,
  port : Int32,
  read : async () -> Bytes?,
  write : async (Bytes) -> Unit,
) -> Unit {
  let stream = (self.tunnel.open)(port)
  // A local reset must release this channel even while other ports stay up.
  defer @async.protect_from_cancel(() => {
    ignore(@async.with_timeout_opt(1000, stream.close)) catch {
      _ => ()
    }
  })
  @async.with_task_group(group => {
    group.spawn_bg(
      () => {
        while read() is Some(chunk) {
          (stream.write)(chunk)
        }
        (stream.eof)()
      },
      no_wait=true,
    )
    while (stream.read)() is Some(chunk) {
      write(chunk)
    }
  })
}

///|
/// Bind before starting the local client. The listener and its copies are
/// scoped to that process, or to the CLI lifetime for long-running forwards.
pub async fn Session::listen(
  self : Session,
  port : Int32,
  bind_port~ : Int32 = 0,
  all~ : Bool = false,
  internal~ : Bool,
  ready : async (Int32) -> Unit,
) -> Unit {
  let host = if all { "0.0.0.0" } else { "127.0.0.1" }
  let server = @socket.TcpServer(@socket.Addr::parse("\{host}:\{bind_port}")) catch {
    _ => raise Failure("failed to listen on \{host}:\{bind_port}")
  }
  defer server.close()
  self.forward(port, internal~)
  @async.with_task_group(group => {
    group.spawn_bg(
      () => {
        server.run_forever(conn => {
          self.copy(port, () => conn.read(), bytes => conn.write(bytes))
        })
      },
      no_wait=internal,
    )
    ready(server.local_addr().port.to_int())
  })
}
