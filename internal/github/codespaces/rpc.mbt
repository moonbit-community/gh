///|
/// One HTTP/2 connection to CodespacesInternal. Only unary operations are used.
/// Request and response fields follow cli/cli internal/codespaces/rpc/*.proto.
pub struct Rpc {
  priv stream : @relay.Stream
  priv client : @client.H2Client
  priv mut pending : Bytes
}

///|
const RPC_PORT = 16634

///|
pub async fn Session::rpc(self : Session) -> Rpc {
  self.forward(RPC_PORT, internal=true)
  let stream = (self.tunnel.open)(RPC_PORT)
  let client = @client.H2Client::new()
  let rpc : Rpc = { stream, client, pending: b"", }
  (stream.write)(@http2.preface)
  rpc.send(client.preface())
  rpc.activity("connected")
  rpc
}

///|
async fn Rpc::send(self : Rpc, frames : Array[@http2.Frame]) -> Unit {
  for frame in frames {
    (self.stream.write)(frame.encode())
  }
}

///|
async fn Rpc::receive(self : Rpc) -> @http2.Frame {
  for ;; {
    if self.pending.length() >= 9 {
      let header = @http2.FrameHeader::decode(self.pending)
      guard header.length <= 16384 else { raise Failure("oversized RPC frame") }
      if self.pending.length() >= header.length + 9 {
        let (frame, _) = @http2.decode(self.pending)
        self.pending = self.pending[header.length + 9:].to_owned()
        break frame
      }
    }
    guard (self.stream.read)() is Some(chunk) else {
      raise Failure("Codespaces RPC connection closed")
    }
    self.pending = self.pending + chunk
  }
}

///|
async fn Rpc::call(
  self : Rpc,
  service : String,
  operation : String,
  data : Bytes,
) -> Bytes {
  @async.with_timeout(30000, error=Failure("Codespaces RPC timed out"), () => {
    let name = "/Codespaces.Grpc.\{service}Service.v1.\{service}/\{operation}"
    let (id, frames) = self.client.unary(
      name,
      data,
      metadata=[{ name: b"authorization", value: b"Bearer token", }],
      timeout_millis=30000,
    )
    guard id != 0 else { raise Failure("Codespaces RPC unavailable") }
    defer self.client.release(id)
    self.send(frames)
    while !self.client.is_done(id) {
      self.send(self.client.feed(self.receive()))
    }
    let response = self.client.reply(id)
    guard response.grpc_status == 0 && response.messages is [body] else {
      raise Failure(
        "Codespaces \{operation} failed (gRPC \{response.grpc_status})",
      )
    }
    body
  })
}

///|
async fn Rpc::activity(self : Rpc, event : String) -> Unit {
  let msg = @proto.PbWriter::new()
  msg.string_(1, "gh")
  msg.string_(2, event)
  ignore(
    self.call(
      "CodespaceHost",
      "NotifyCodespaceOfClientActivity",
      msg.to_bytes(),
    ),
  ) catch {
    _ => ()
  }
}

///|
pub async fn Rpc::heartbeat(self : Rpc) -> Unit {
  for ;; {
    @async.sleep(60000)
    self.activity("keepAlive")
  }
}

///|
fn result(data : Bytes, action : String) -> Map[Int32, String] raise {
  let r = @proto.PbReader::new(data)
  let fields = Map([])
  let mut success = false
  while !r.eof() {
    match r.read_tag() {
      (1, Varint) => success = r.read_bool()
      (n, LengthDelim) if n >= 2 && n <= 4 => fields[n] = r.read_string()
      (_, kind) => r.skip(kind)
    }
  }
  guard success else { raise Failure("failed to " + action) }
  fields
}

///|
pub async fn Rpc::rebuild(self : Rpc, full : Bool) -> Unit {
  let msg = @proto.PbWriter::new()
  msg.bool_(1, !full)
  ignore(
    result(
      self.call("CodespaceHost", "RebuildContainerAsync", msg.to_bytes()),
      "rebuild codespace",
    ),
  )
}

///|
fn service_port(fields : Map[Int32, String], key : Int32) -> Int32 raise {
  let port = @string.parse_int(fields.get(key).unwrap_or("0")) catch { _ => 0 }
  guard port > 0 && port <= 65535 else {
    raise Failure("invalid codespace service port")
  }
  port
}

///|
pub async fn Rpc::ssh(self : Rpc, key : String) -> (Int32, String) {
  let msg = @proto.PbWriter::new()
  if !key.is_empty() {
    msg.string_(1, key)
  }
  let fields = result(
    self.call("SshServerHost", "StartRemoteServerAsync", msg.to_bytes()),
    "start SSH server",
  )
  guard fields.get(3) is Some(user) &&
    user =~ re"^[a-zA-Z0-9_][a-zA-Z0-9_.\-]*$" else {
    raise Failure("invalid SSH username")
  }
  (service_port(fields, 2), user)
}

///|
pub async fn Rpc::jupyter(self : Rpc) -> (Int32, (Int32) -> String) {
  let fields = result(
    self.call("JupyterServerHost", "GetRunningServer", b""),
    "start JupyterLab",
  )
  let port = service_port(fields, 3)
  guard fields.get(4) is Some(url) &&
    url =~ (
      (re"^https?://(localhost|127\.0\.0\.1|\[::1\]):" as base) +
      (re"[0-9]+" as number) +
      (re"(/.*)?$" as path)
    ) &&
    number == port.to_string() &&
    !url.contains_any(chars="\r\n\t\\ ") else {
    raise Failure("invalid JupyterLab server URL")
  }
  (port, bind_port => "\{base}\{bind_port}\{path}")
}
