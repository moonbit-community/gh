///|
/// A local Dev Tunnels v1 peer. Exercise it with the Go implementation too:
/// an error shared by our encoder and decoder must not pass unnoticed.
async fn accept_client(
  wire : Transport,
  key : @ecdsa.PrivateKey,
  host : Bytes,
) -> Unit {
  let server = b"SSH-2.0-Loopback"
  (wire.write)(server + b"\r\n")
  let line = @buffer.Buffer()
  while line.length() < 255 {
    let b = wire.exact(1)[0]
    if b == b'\n' {
      break
    }
    if b != b'\r' {
      line.write_byte(b)
    }
  }
  let init = b"\x14" +
    random(16) +
    field(algorithms[0]) +
    field(b"ecdsa-sha2-nistp384") +
    algorithms[2:].iter().fold(init=b"", (acc, list) => acc + field(list)) +
    Bytes::make(13, b'\x00')
  wire.send(init)
  let remote = wire.receive()
  let request = reader(wire.receive())
  assert_eq(request.take(1), b"\x1e")
  let client = request.field()
  let scalar = @ecdh.generate(@moonseed.Replay::new(random(64)))
  let point = @ecdh.public(scalar)
  let secret = mpint(@ecdh.shared(scalar, client))
  let hash = @sha2.hash(
    field(line.to_bytes()) +
    field(server) +
    field(remote) +
    field(init) +
    field(host) +
    field(client) +
    field(point) +
    secret,
  )
  let signature = key.sign(hash)
  let signed = field(b"ecdsa-sha2-nistp384") +
    field(mpint(signature[:48].to_owned()) + mpint(signature[48:].to_owned()))
  wire.send(b"\x1f" + field(host) + field(point) + field(signed))
  wire.send(b"\x15")
  assert_eq(wire.receive(), b"\x15")
  wire.incoming = Some(protection(secret, hash, hash, 0))
  wire.outgoing = Some(protection(secret, hash, hash, 1))
  assert_eq(wire.receive(), b"\x05" + field(b"ssh-userauth"))
  wire.send(b"\x06" + field(b"ssh-userauth"))
  assert_eq(
    wire.receive(),
    b"\x32" + field(b"tunnel") + field(b"ssh-connection") + field(b"none"),
  )
  wire.send(b"\x34")
}

///|
fn test_key() -> (@ecdsa.PrivateKey, Bytes) raise {
  let key = @ecdsa.PrivateKey::generate(
    @moonseed.Replay::new(random(96)),
    curve=P384,
  )
  (
    key,
    field(b"ecdsa-sha2-nistp384") +
    field(b"nistp384") +
    field(key.public().bytes()),
  )
}

///|
async fn serve_channels(wire : Transport, calls : Array[Bytes]) -> Unit {
  let rpc = @grpc.H2Server::new()
  let service = "/Codespaces.Grpc.CodespaceHostService.v1.CodespaceHost/"
  rpc.register(service + "NotifyCodespaceOfClientActivity", _ => b"\x08\x01")
  rpc.register(service + "RebuildContainerAsync", req => {
    calls.push(req)
    b"\x08\x01"
  })
  rpc.register(
    "/Codespaces.Grpc.JupyterServerHostService.v1.JupyterServerHost/GetRunningServer",
    req => {
      calls.push(req)
      let reply = @proto.PbWriter::new()
      reply.bool_(1, true)
      reply.string_(3, "8888")
      reply.string_(4, "http://localhost:8888/lab?token=t8888")
      reply.to_bytes()
    },
  )
  rpc.register(
    "/Codespaces.Grpc.SshServerHostService.v1.SshServerHost/StartRemoteServerAsync",
    req => {
      calls.push(req)
      b"\x08\x01\x12\x042222\x1a\x03dev"
    },
  )
  let forwarded : Map[Int32, Int32] = Map([])
  let mut pending = b""
  let mut hello = false
  for ;; {
    let r = reader(wire.receive())
    match r.take(1)[0].to_int() {
      80 => {
        assert_eq(r.field(), b"RefreshPorts")
        for number in [16634, 8080, 2222, 8888] {
          wire.send(
            b"\x50" +
            field(b"tcpip-forward") +
            b"\x01" +
            field(b"127.0.0.1") +
            word(number),
          )
        }
        wire.send(b"\x51")
      }
      90 => {
        let kind = r.field()
        let id = r.int()
        ignore(r.take(8))
        if kind == b"forwarded-tcpip" {
          assert_eq(r.field(), b"127.0.0.1")
          forwarded[id] = r.int()
        } else {
          assert_eq(kind, b"session")
        }
        wire.send(
          b"\x5b" + word(id) + word(id + 10) + word(65536) + word(16384),
        )
      }
      94 => {
        let id = r.int() - 10
        let data = r.field()
        let prefix = b"\x5e" + word(id)
        wire.send(b"\x5d" + word(id) + word(data.length()))
        if forwarded[id] != 16634 {
          wire.send(prefix + field(data))
          continue
        }
        pending = pending + data
        if !hello {
          if pending.length() < @http2.preface.length() {
            continue
          }
          assert_true(@http2.has_preface(pending))
          pending = pending[@http2.preface.length():].to_owned()
          for frame in rpc.preface() {
            wire.send(prefix + field(frame.encode()))
          }
          hello = true
        }
        while pending.length() >= 9 {
          let size = @http2.FrameHeader::decode(pending).length + 9
          if pending.length() < size {
            break
          }
          let (frame, _) = @http2.decode(pending)
          pending = pending[size:].to_owned()
          for reply in rpc.feed(frame) {
            wire.send(prefix + field(reply.encode()))
          }
        }
      }
      96 => wire.send(b"\x60" + word(r.int() - 10))
      97 => wire.send(b"\x61" + word(r.int() - 10))
      _ => ()
    }
  }
}

///|
async test "pinned SSH over WebSocket multiplexes two binary streams with flow control and EOF" {
  let server = @http.Server(@socket.Addr::parse("127.0.0.1:0"))
  defer server.close()
  let (key, host) = test_key()
  @async.with_timeout(15000, () => {
    @async.with_task_group(group => {
      group.spawn_bg(
        () => {
          let conn = server.accept()
          defer conn.close()
          let ws = @ws.from_http_server(conn.read_request(), conn)
          defer ws.close()
          let wire = websocket_transport(ws)
          accept_client(wire, key, host)
          serve_channels(wire, [])
        },
        no_wait=true,
      )
      let ws = @ws.connect("ws://127.0.0.1:\{server.local_addr().port}/")
      defer ws.close()
      run(websocket_transport(ws), [@base64.encode(host)], t => {
        (t.refresh)(8080)
        @async.with_task_group(transfers => {
          for byte in [b'\x00', b'\xff'] {
            transfers.spawn_bg(() => {
              let stream = (t.open)(8080)
              let payload = Bytes::make(70000, byte)
              (stream.write)(payload)
              (stream.eof)()
              let data = @buffer.Buffer()
              while (stream.read)() is Some(part) {
                data.write_bytesview(part)
              }
              assert_true(data.to_bytes() == payload)
              (stream.close)()
            })
          }
        })
      })
    })
  })
}

///|
test "a host key must match the key advertised by the management endpoint" {
  let (key, host) = test_key()
  let hash = @sha2.hash(b"exchange")
  let signature = key.sign(hash)
  let signed = field(b"ecdsa-sha2-nistp384") +
    field(mpint(signature[:48].to_owned()) + mpint(signature[48:].to_owned()))
  verify_host(host, signed, hash, "ecdsa-sha2-nistp384", [@base64.encode(host)])
  assert_true(
    (Some(verify_host(host, signed, hash, "ecdsa-sha2-nistp384", ["different"])) catch {
      _ => None
    })
    is None,
  )
  assert_true(
    (Some(verify_host(host, signed, b"changed", "ecdsa-sha2-nistp384", [])) catch {
      _ => None
    })
    is None,
  )
}
