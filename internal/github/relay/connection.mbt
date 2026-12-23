///|
async fn run(
  wire : Transport,
  pins : Array[String],
  use_tunnel : async (Tunnel) -> Unit,
) -> Unit {
  let state = @async.with_timeout(
    30000,
    error=Failure("relay handshake timed out"),
    () => wire.login(pins),
  )
  let mux = Mux::new(wire)
  @async.with_task_group(group => {
    group.spawn_bg(() => mux.pump(state), no_wait=true)
    ignore(mux.open(0))
    use_tunnel({
      refresh: port => mux.refresh(port),
      open: port => mux.open(port),
    })
  })
}

///|
pub async fn connect(
  endpoint : @github.Endpoint,
  use_tunnel : async (Tunnel) -> Unit,
) -> Unit {
  let proxy = match
    (@env.get_env_var("HTTPS_PROXY"), @env.get_env_var("https_proxy")) {
    (Some(url), _) | (None, Some(url)) if url =~ re"^https?://[a-zA-Z0-9.\-]+(:[0-9]+)?/?$" =>
      Some(@http.Proxy(url.trim_end(chars="/")))
    _ => None
  }
  let ws = @async.with_timeout(30000, () => {
    @ws.connect(endpoint.url, proxy?, headers={
      "Authorization": "Tunnel " + endpoint.token,
      "Sec-WebSocket-Protocol": "tunnel-relay-client",
      "User-Agent": "moonx-gh",
    })
  }) catch {
    _ => raise Failure("could not connect to Dev Tunnels relay")
  }
  defer ws.close()
  run(websocket_transport(ws), endpoint.keys, use_tunnel)
}

///|
fn websocket_transport(ws : @ws.Conn) -> Transport {
  let mut current : @ws.Message? = None
  async fn read() -> Bytes {
    for ;; {
      if current is Some(message) {
        if message.read() is Some(bytes) {
          break bytes
        }
      }
      let message = ws.recv()
      guard message.kind is Binary else {
        raise Failure("invalid relay message")
      }
      current = Some(message)
    }
  }
  Transport::new(read, bytes => ws.send_binary(bytes))
}
