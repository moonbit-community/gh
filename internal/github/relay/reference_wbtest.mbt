///|
/// Only the isolated reference process sees these loopback URLs. The shipped
/// client always validates GitHub's service origin and requires WSS.
async fn reference_session(
  binary : String,
  args : Array[String],
) -> (String, Array[Bytes]) {
  let dir = @fs.realpath(@fs.tmpdir(prefix="gh-relay"))
  defer @fs.remove(dir, recursive=true)
  let server = @http.Server(@socket.Addr::parse("127.0.0.1:0"))
  defer server.close()
  let addr = "127.0.0.1:\{server.local_addr().port}"
  let api = "http://" + addr
  let calls = []
  // Capture the argv of the reference CLI's children, without reading the
  // developer's SSH configuration or opening an actual browser.
  if @fs.exists("/bin/echo") {
    for name in ["ssh", "scp", "browser"] {
      @fs.symlink(target="/bin/echo", dir + "/" + name)
    }
    @fs.write_text(dir + "/id.pub", "ssh-ed25519 test\n")
  }
  let (key, host) = test_key()
  @async.with_timeout(20000, () => {
    let mut output = ""
    @async.with_task_group(group => {
      group.spawn_bg(
        () => {
          server.run_forever(
            (req, conn) => {
              let path = req.path.before("?").unwrap_or(req.path[:])
              if path == "/relay" {
                assert_eq(
                  req.headers.get("sec-websocket-protocol"),
                  Some("tunnel-relay-client"),
                )
                assert_eq(
                  req.headers.get("authorization"),
                  Some("Tunnel connect-token"),
                )
                let ws = @ws.from_http_server(req, conn)
                defer ws.close()
                let wire = websocket_transport(ws)
                accept_client(wire, key, host)
                serve_channels(wire, calls)
                return
              }
              ignore(conn.read_all())
              let response : Json = match path {
                "/user/codespaces/demo" =>
                  {
                    "name": "demo",
                    "state": "Available",
                    "git_status": { "ref": "fix/foo" },
                    "connection": {
                      "tunnelProperties": {
                        "clusterId": "127",
                        "serviceUri": Json::string(api),
                        "domain": "github",
                        "tunnelId": "space",
                        "connectAccessToken": "connect-token",
                        "managePortsAccessToken": "manage-token",
                      },
                    },
                  }
                "/tunnels/space" =>
                  {
                    "tunnelId": "space",
                    "clusterId": "127",
                    "endpoints": [
                      {
                        "connectionMode": "TunnelRelay",
                        "hostId": "host",
                        "clientRelayUri": Json::string(
                          "ws://" + addr + "/relay",
                        ),
                        "hostPublicKeys": [Json::string(@base64.encode(host))],
                      },
                    ],
                  }
                _ => { "protocol": "http", "portNumber": 16634 }
              }
              conn.send_response(200, "OK", extra_headers={
                "Content-Type": "application/json",
              })
              conn.write(@utf8.encode(response.stringify()))
              conn.end_response()
            },
            allow_failure=true,
          )
        },
        no_wait=true,
      )
      let child_env = {
        "HOME": dir,
        "GH_CONFIG_DIR": dir,
        "GH_TOKEN": "fixture",
        "GH_PROMPT_DISABLED": "1",
        "GH_NO_UPDATE_NOTIFIER": "1",
        "GITHUB_API_URL": api,
        "PATH": dir,
        "GH_BROWSER": dir + "/browser",
      }
      let cmd = if args is ["ports", ..] {
        ["cs", "ports", "forward", "-c", "demo", "8080:0"]
      } else {
        ["cs", args[0], "-c", "demo", ..args[1:]]
      }
      if args[0] is ("ports" | "jupyter") {
        let child = @process.spawn(
          group,
          binary,
          cmd,
          cwd=dir,
          inherit_env=false,
          extra_env=child_env,
          stdin=Empty,
          stdout=Collect,
          stderr=Collect,
        )
        let pipe = if args[0] == "ports" { child.stderr } else { child.stdout }
        let line = @utf8.decode(pipe.read_until(b"\n").unwrap_or(b""))
        guard line =~ (re"(127\.0\.0\.1|localhost):" + (re"[0-9]+" as port)) else {
          fail("expected a loopback port in " + line)
        }
        let conn = @socket.Tcp::connect(
          @socket.Addr::parse("127.0.0.1:" + port.to_owned()),
        )
        defer conn.close()
        conn.write(b"a\x00\xffb")
        assert_eq(conn.read_exactly(4), b"a\x00\xffb")
        child.cancel()
        output = line
        return
      }
      let result = @process.run(
        binary,
        cmd,
        cwd=dir,
        inherit_env=false,
        extra_env=child_env,
        stdin=Empty,
        stdout=Collect,
        stderr=Collect,
      )
      assert_eq(result.exit_code, 0, msg=result.stderr_text())
      output = if args[0] == "cp" {
        result.stderr_text()
      } else {
        result.stdout_text()
      }
    })
    (output, calls)
  })
}

///|
async test "official gh negotiates the same encrypted relay, RPC methods and incremental flag" {
  guard @env.get_env_var("GH_REFERENCE") is Some(binary) else { return }
  for full in [false, true] {
    let args = if full { ["rebuild", "--full"] } else { ["rebuild"] }
    let (output, calls) = reference_session(binary, args)
    assert_eq(output, "demo is rebuilding\n")
    assert_eq(calls, [if full { b"\x08\x00" } else { b"\x08\x01" }])
  }
  let (output, calls) = reference_session(binary, ["ssh", "--config"])
  assert_true(output.contains("Host cs.demo.fix-foo"))
  assert_true(output.contains("cs ssh -c demo --stdio -- -i"))
  assert_eq(calls, [b""])
}

///|
async test "official gh forwards binary traffic and passes only the intended arguments to ssh and scp" {
  guard @env.get_env_var("GH_REFERENCE") is Some(binary) &&
    @fs.exists("/bin/echo") else {
    return
  }
  let (ports, calls) = reference_session(binary, ["ports"])
  assert_true(
    ports.contains("Forwarding ports: remote 8080 <=> local 127.0.0.1:"),
  )
  assert_true(calls.is_empty())
  let (lab, calls) = reference_session(binary, ["jupyter"])
  assert_true(lab.contains("/lab?token=t8888"))
  assert_eq(calls, [b""])
  for follow in [false, true] {
    let (logs, calls) = reference_session(
      binary,
      if follow {
        ["logs", "-f"]
      } else {
        ["logs"]
      },
    )
    let tool = if follow { "tail -f" } else { "cat" }
    assert_true(
      logs.contains(
        "dev@localhost " +
        tool +
        " /workspaces/.codespaces/.persistedshare/creation.log",
      ),
    )
    assert_eq(calls, [b""])
  }
  let (ssh, calls) = reference_session(binary, [
    "ssh", "--", "-i", "id", "-t", "echo", "-n", "abc",
  ])
  assert_true(ssh.has_prefix("-i id -t -p "))
  assert_true(ssh.has_suffix("-C dev@localhost echo -n abc\n"))
  assert_eq(calls, [b"\x0a\x10ssh-ed25519 test"])
  let (copy, calls) = reference_session(binary, [
    "cp", "-r", "-p", "profile", "--", "-i", "id", "a:b", "remote:x'y*",
  ])
  assert_true(copy.has_prefix("-r -i id -P "))
  assert_true(copy.has_suffix("-C ./a:b profile:'x'\\''y*'\n"))
  assert_eq(calls, [b"\x0a\x10ssh-ed25519 test"])
}
