///|
priv struct Loopback {
  port : UInt16
  transport : &@http.Backend
}

///|
/// Substitute the local test server after host selection and authentication.
/// The production client still requires HTTPS and validates every origin.
impl @http.Backend for Loopback with fn send(self, req, options) {
  let url = req.url.replace(
    old="https://api.github.com/",
    new="http://127.0.0.1:\{self.port}/",
  )
  self.transport.send({ ..req, url, }, options)
}

///|
async test "the Wasm transport sends the requested body and receives binary data and response headers" {
  let server = @server.Server(@socket.Addr::parse("127.0.0.1:0"))
  defer server.close()
  let transport = @mttp.backend()
  defer transport.close()
  let backend = Loopback::{ port: server.local_addr().port, transport, }
  let client = @github.Client("github.com", backend, token="fixture-token")
  @async.with_task_group(group => {
    group.spawn_bg(() => {
      let conn = server.accept()
      defer conn.close()
      let header = conn.read_request()
      assert_true(header.meth is Post)
      assert_eq(header.path, "/repos/o/r/issues?name=a%20b")
      assert_true(
        header.headers.get("Authorization") == Some("Bearer fixture-token"),
      )
      assert_eq(conn.read_all(), b"\xff\x00body")
      conn.send_response(201, "Created", extra_headers={
        "Content-Type": "application/octet-stream",
      })
      conn.write(b"\x00\xff\x1b")
      conn.end_response()
    })
    let reply = client.send(
      @http.Request::post("repos/o/r/issues")
      .query("name", "a b")
      .body_bytes(b"\xff\x00body"),
    )
    assert_eq(reply.status, 201)
    assert_eq(reply.bytes, b"\x00\xff\x1b")
    assert_true(
      reply.headers.get("content-type") == Some("application/octet-stream"),
    )
  })
}
