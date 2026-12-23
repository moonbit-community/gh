///|
let available : Json = {
  "name": "demo",
  "state": "Available",
  "git_status": { "ref": "fix/foo" },
  "connection": {
    "tunnelProperties": {
      "serviceUri": "https://global.rel.tunnels.api.visualstudio.com/",
      "clusterId": "use",
      "tunnelId": "space",
      "domain": "github",
      "managePortsAccessToken": "manage-token",
      "connectAccessToken": "connect-token",
    },
  },
}

///|
fn relay_info(
  url~ : String = "wss://use-data.rel.tunnels.api.visualstudio.com/relay",
) -> @testing.Canned {
  ok({
    "endpoints": [
      { "connectionMode": "TunnelRelay", "clientRelayUri": Json::string(url) },
    ],
  })
}

///|
fn space_replies(ports : Int32) -> Array[@testing.Canned] {
  let replies = [ok(available), relay_info()]
  for _ in 0..<ports {
    replies.push(@testing.Canned::bytes(404, body=b""))
    replies.push(ok({}))
  }
  replies
}

///|
/// Feed a real HTTP/2 server with the client's frames. Split responses across
/// reads so one SSH data message cannot be mistaken for one gRPC frame.
fn rpc_stream(server : @grpc.H2Server) -> @relay.Stream {
  let queue : @aqueue.Queue[Bytes] = @aqueue.Queue(kind=Unbounded)
  {
    write: bytes => {
      let frames = if bytes == @http2.preface {
        server.preface()
      } else {
        server.feed(@http2.decode(bytes).0)
      }
      for f in frames {
        let packet = f.encode()
        queue.put(packet[:3].to_owned())
        queue.put(packet[3:].to_owned())
      }
    },
    read: () => Some(queue.get()),
    eof: () => (),
    close: () => queue.close(),
  }
}

///|
fn fixture_tunnel(
  calls : Array[Bytes],
  url~ : String = "http://localhost:8888/lab?token=t8888",
  user~ : String = "dev",
  ports~ : Array[Int32] = [],
) -> @relay.Tunnel {
  let server = @grpc.H2Server::new()
  let codespace = "/Codespaces.Grpc.CodespaceHostService.v1.CodespaceHost/"
  server.register(codespace + "NotifyCodespaceOfClientActivity", _ => {
    b"\x08\x01"
  })
  server.register(codespace + "RebuildContainerAsync", req => {
    calls.push(req)
    b"\x08\x01"
  })
  server.register(
    "/Codespaces.Grpc.SshServerHostService.v1.SshServerHost/StartRemoteServerAsync",
    req => {
      calls.push(req)
      let response = @proto.PbWriter::new()
      response.bool_(1, true)
      response.string_(2, "2222")
      response.string_(3, user)
      response.to_bytes()
    },
  )
  server.register(
    "/Codespaces.Grpc.JupyterServerHostService.v1.JupyterServerHost/GetRunningServer",
    req => {
      calls.push(req)
      let response = @proto.PbWriter::new()
      response.bool_(1, true)
      response.string_(3, "8888")
      response.string_(4, url)
      response.to_bytes()
    },
  )
  {
    refresh: port => ports.push(port),
    open: port => {
      if port == 16634 {
        return rpc_stream(server)
      }
      let q : @aqueue.Queue[Bytes?] = @aqueue.Queue(kind=Unbounded)
      {
        write: data => q.put(Some(data)),
        read: () => q.get(),
        eof: () => q.put(None),
        close: () => q.close(),
      }
    },
  }
}

///|
async test "rebuild distinguishes incremental, full, already rebuilding and stopped" {
  for full in [false, true] {
    let calls = []
    let args = ["cs", "rebuild", "-c", "demo"]
    if full {
      args.push("--full")
    }
    let replies = [ok({ "state": "Shutdown" }), ok({}), ..space_replies(1)]
    let r = invoke(args, replies~, tunnel=fixture_tunnel(calls))
    assert_eq(r.code, 0, msg=r.stderr)
    assert_eq(r.text(), "demo is rebuilding\n")
    assert_eq(r.requests[1].request.meth.to_string(), "POST")
    assert_true(r.requests[1].request.url.has_suffix("/demo/start"))
    assert_eq(calls, [if full { b"\x08\x00" } else { b"\x08\x01" }])
    for req in r.requests[3:] {
      assert_eq(
        req.request.headers.get("Authorization"),
        Some("Tunnel manage-token"),
      )
    }
    assert_true(
      r.body(5) is { "labels": ["InternalPort"], "portNumber": 16634, .. },
    )
  }
  let r = invoke(argv("cs rebuild -c demo"), replies=[
    ok({ "state": "Rebuilding" }),
  ])
  assert_eq(r.text(), "demo is already rebuilding\n")
  assert_eq(r.code, 0)
}

///|
async test "ssh honors -i, forwards the command after destination and sends only the public key" {
  let calls = []
  let programs = []
  let files = { "id.pub": b"ssh-ed25519 test\n", "id": b"private" }
  let ports = []
  let r = invoke(
    argv("cs ssh -c demo -- -i id -t echo -n abc"),
    files~,
    programs~,
    env={ "GH_TOKEN": "fixture", "HOME": "/home" },
    replies=space_replies(2),
    tunnel=fixture_tunnel(calls, ports~),
  )
  assert_eq(r.code, 0, msg=r.stderr)
  assert_eq(ports, [16634, 2222])
  assert_true(
    programs
    is [
      [
        "ssh",
        "-i",
        "id",
        "-t",
        "-p",
        _,
        "-o",
        "NoHostAuthenticationForLocalhost=yes",
        "-o",
        "PasswordAuthentication=no",
        "-C",
        "dev@localhost",
        "echo",
        "-n",
        "abc",
      ],
    ],
  )
  assert_eq(calls, [b"\x0a\x10ssh-ed25519 test"])
  assert_true(
    r.body(5) is { "labels": ["InternalPort"], "portNumber": 2222, .. },
  )
}

///|
async test "cp honors profiles, recursion, remote quoting and explicit shell expansion" {
  for expand in [true, false] {
    let programs = []
    let args = argv("cs cp -c demo -r -p profile")
    if expand {
      args.push("-e")
    }
    args.append(["a:b", "remote:x'y*"])
    let r = invoke(
      args,
      programs~,
      files={ "/home/key": b"", "/home/key.pub": b"key" },
      env={ "GH_TOKEN": "fixture", "HOME": "/home" },
      configured="identityfile ~/key\n",
      replies=space_replies(2),
      tunnel=fixture_tunnel([]),
    )
    assert_eq(r.code, 0, msg=r.stderr)
    guard programs is [["scp", "-i", "/home/key", "-r", "-P", _, .. rest]] else {
      fail("scp invocation")
    }
    assert_true(rest is [.., "-C", "./a:b", _])
    assert_eq(
      rest[rest.length() - 1],
      if expand {
        "profile:x'y*"
      } else {
        "profile:'x'\\''y*'"
      },
    )
  }
}

///|
async test "logs selects cat or tail and propagates ssh failure" {
  for follow in [true, false] {
    let calls = []
    let programs = []
    let args = argv("cs logs -c demo")
    if follow {
      args.push("-f")
    }
    let r = invoke(
      args,
      programs~,
      tunnel=fixture_tunnel(calls),
      replies=space_replies(2),
    )
    assert_eq(r.code, 0, msg=r.stderr)
    assert_eq(calls, [b""])
    guard programs is [["ssh", "-p", _, .. rest]] else {
      fail("ssh invocation")
    }
    let cmd = if follow { "tail -f" } else { "cat" }
    assert_eq(
      rest[rest.length() - 1],
      cmd + " /workspaces/.codespaces/.persistedshare/creation.log",
    )
  }
  let r = invoke(
    argv("cs logs -c demo"),
    replies=space_replies(2),
    tunnel=fixture_tunnel([]),
    on_execute=(_, _) => 255,
  )
  assert_eq(r.code, 1)
  assert_eq(r.stderr, "error retrieving logs: exit status 255\n")
}

///|
async fn echo(port : String) -> Unit {
  let conn = @socket.Tcp::connect(@socket.Addr::parse("127.0.0.1:" + port))
  defer conn.close()
  conn.write(b"a\x00\xffb")
  assert_eq(conn.read_exactly(4), b"a\x00\xffb")
}

///|
async test "ports forward and Jupyter keep a real binary listener alive until cancellation" {
  for lab in [false, true] {
    let ports = []
    let mut checked = false
    @async.with_timeout(6000, () => {
      @async.with_task_group(group => {
        async fn probe(port : String) -> Unit {
          echo(port)
          echo(port)
          checked = true
          group.return_immediately()
        }
        let args = if lab {
          argv("cs jupyter -c demo")
        } else {
          argv("cs ports forward -c demo 8080:0")
        }
        ignore(
          invoke(
            args,
            replies=space_replies(if lab { 2 } else { 1 }),
            tunnel=fixture_tunnel([], ports~),
            on_open=url => {
              guard url =~ (
                re"^http://localhost:" +
                (re"[0-9]+" as port) +
                re"/lab\?token=t8888$"
              ) else {
                fail("invalid URL")
              }
              probe(port.to_owned())
            },
            on_error=line => {
              if line =~ (
                  re"^Forwarding ports: remote 8080 <=> local 127\.0\.0\.1:" +
                  (re"[0-9]+" as port)
                ) {
                probe(port.to_owned())
              }
            },
          ),
        )
      })
    })
    assert_true(checked)
    assert_eq(ports, if lab { [16634, 8888] } else { [8080] })
  }
}

///|
async test "codespace rejects arbitrary relay origins, SSH usernames and Jupyter destinations" {
  for
    url in [
      "ws://use-data.rel.tunnels.api.visualstudio.com/r", "wss://use-data.rel.tunnels.api.visualstudio.com.evil.test/r",
    ] {
    let r = invoke(argv("cs rebuild -c demo"), replies=[
      ok(available),
      relay_info(url~),
    ])
    assert_eq(r.code, 1)
    assert_false(r.stderr.contains("token"))
  }
  let r = invoke(
    argv("cs logs -c demo"),
    replies=space_replies(1),
    tunnel=fixture_tunnel([], user="-oProxyCommand"),
  )
  assert_eq(r.code, 1)
  let lab = invoke(
    argv("cs jupyter -c demo"),
    replies=space_replies(1),
    tunnel=fixture_tunnel(
      [],
      url="http://localhost:8888@other.example/lab?token=secret",
    ),
  )
  assert_eq(lab.code, 1)
  assert_false(lab.stderr.contains("secret"))
}

///|
async test "ssh stdio generates a reusable identity and passes binary bytes without diagnostic output" {
  let env = { "GH_TOKEN": "fixture", "HOME": "/home" }
  let files = Map([])
  let input = b"\x00ssh\xff\r\n"
  let path = "/home/.ssh/codespaces.auto"
  let calls = []
  for
    args in [
      argv("cs ssh -c demo --stdio"),
      argv("cs ssh -c demo --stdio -- -i " + path),
    ] {
    let r = invoke(
      args,
      env~,
      files~,
      input~,
      replies=space_replies(2),
      tunnel=fixture_tunnel(calls),
    )
    assert_eq(r.code, 0, msg=r.stderr)
    assert_eq(r.stdout, input)
    assert_eq(r.stderr, "")
  }
  assert_eq(calls.length(), 2)
  assert_eq(calls[0], calls[1])
  assert_true(
    @utf8.decode(files[path]).has_prefix(
      "-----BEGIN OPENSSH PRIVATE KEY-----\n",
    ),
  )
  let public_line = @utf8.decode(files[path + ".pub"]).trim().to_owned()
  let message = @proto.PbReader::new(calls[0])
  assert_eq(message.read_tag().0, 1)
  assert_eq(message.read_string(), public_line)
  assert_true(message.eof())
}

///|
async test "ssh config flattens branch names, skips unavailable codespaces and uses the MoonX proxy" {
  let r = invoke(
    argv("cs ssh --config"),
    env={ "GH_TOKEN": "fixture", "HOME": "/home" },
    replies=[
      ok({
        "codespaces": [available, { "name": "offline", "state": "Shutdown" }],
      }),
      ..space_replies(1),
    ],
    tunnel=fixture_tunnel([]),
  )
  assert_eq(r.code, 1)
  assert_eq(r.stderr, "skipping unavailable codespace offline: Shutdown\n")
  assert_true(r.text().contains("Host cs.demo.fix-foo\n\tUser dev\n"))
  assert_true(
    r.text().contains("ProxyCommand moonx cli/gh cs ssh -c demo --stdio -- -i "),
  )
  assert_false(r.text().contains("token"))
}

///|
async test "relay failure is reported without exposing tokens or starting a local child" {
  let tunnel = fixture_tunnel([])
  let programs = []
  let r = invoke(argv("cs logs -c demo"), replies=space_replies(1), programs~, tunnel={
    ..tunnel,
    open: _ => raise Failure("relay disconnected"),
  })
  assert_eq(r.code, 1)
  assert_true(programs.is_empty())
  assert_eq(r.stderr, "gh: relay disconnected\n")
}

///|
async test "codespace selection reports the failed URL and only suggests a missing OAuth scope" {
  let headers = @http.Headers::of([
    ("X-OAuth-Scopes", "repo, read:org"),
    ("X-Accepted-OAuth-Scopes", "codespace"),
  ])
  let hint = "\nThis API operation needs the \"codespace\" scope. To request it, run:  gh auth refresh -h github.com -s codespace\n"
  let detail = invoke(argv("cs logs -c demo"), replies=[
    @testing.Canned::bytes(404, headers~, body=b"{\"message\":\"Not Found\"}"),
  ])
  assert_eq(detail.code, 1)
  assert_eq(detail.text(), "")
  assert_eq(
    detail.stderr,
    "getting full codespace details: HTTP 404: Not Found (https://api.github.com/user/codespaces/demo?internal=true&refresh=true)" +
    hint,
  )
  for (line, limit) in [("cs ssh", 100), ("cs list", 30)] {
    let result = invoke(argv(line), replies=[
      @testing.Canned::bytes(403, headers~, body=b"{\"message\":\"Forbidden\"}"),
    ])
    assert_eq(result.code, 1)
    assert_eq(
      result.stderr,
      "error getting codespaces: HTTP 403: Forbidden (https://api.github.com/user/codespaces?per_page=\{limit})" +
      hint,
    )
  }
  for granted in ["", "repo, codespace"] {
    let result = invoke(argv("cs rebuild -c demo"), replies=[
      @testing.Canned::bytes(
        403,
        headers=headers.set("X-OAuth-Scopes", granted),
        body=b"{\"message\":\"denied fixture-token\"}",
      ),
    ])
    assert_eq(result.code, 1)
    assert_true(result.stderr.contains("denied [redacted]"))
    assert_false(result.stderr.contains("auth refresh"))
  }
}

///|
async test "the original and candidate reject disabled spaces before opening a tunnel" {
  let disabled : Json = {
    "name": "demo",
    "state": "Available",
    "pending_operation": true,
    "pending_operation_disabled_reason": "fixture",
  }
  let work = @fs.realpath(@fs.tmpdir(prefix="gh-disabled"))
  defer @fs.remove(work, recursive=true)
  let listener = @server.Server(@socket.Addr::parse("127.0.0.1:0"))
  defer listener.close()
  let url = "http://127.0.0.1:\{listener.local_addr().port}"
  @async.with_timeout(15000, () => {
    @async.with_task_group(group => {
      let requests = []
      group.spawn_bg(
        () => {
          listener.run_forever((req, conn) => {
            requests.push(req.path)
            conn.send_response(200, "OK", extra_headers={
              "Content-Type": "application/json",
            })
            conn.write(@utf8.encode(disabled.stringify()))
            conn.end_response()
          })
        },
        no_wait=true,
      )
      for
        line in [
          "cs rebuild -c demo", "cs logs -c demo", "cs jupyter -c demo", "cs ssh -c demo -- -i id",
          "cs cp -c demo -- -i id f remote:f", "cs ports forward -c demo 80:0",
        ] {
        let args = argv(line)
        let r = invoke(args, replies=[ok(disabled)])
        assert_eq(r.code, 1)
        assert_eq(
          r.stderr,
          "codespace is disabled while it has a pending operation: fixture\n",
        )
        if @env.get_env_var("GH_REFERENCE") is Some(binary) {
          let count = requests.length()
          let original = @process.run(
            binary,
            args,
            cwd=work,
            inherit_env=false,
            extra_env={
              "GITHUB_API_URL": url,
              "GH_TOKEN": "fixture",
              "GH_NO_UPDATE_NOTIFIER": "1",
              "GH_CONFIG_DIR": work,
              "HOME": work,
            },
            stdin=Empty,
            stdout=Collect,
            stderr=Collect,
          )
          assert_eq(original.exit_code, r.code, msg=line)
          assert_eq(original.stderr_text(), r.stderr, msg=line)
          assert_eq(original.stdout_text(), r.text(), msg=line)
          assert_eq(requests.length(), count + 1)
          assert_eq(
            "https://api.github.com" + requests[count],
            r.requests[0].request.url,
          )
        }
      }
    })
  })
}
