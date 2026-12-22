///|
priv struct ResultCapture {
  code : Int32
  stdout : Bytes
  stderr : String
  requests : Array[@testing.Recorded]
}

///|
fn ResultCapture::text(self : ResultCapture) -> String raise {
  @utf8.decode(self.stdout)
}

///|
fn ResultCapture::body(self : ResultCapture, index : Int32) -> Json raise {
  @json.parse(
    @utf8.decode(
      self.requests[index].body.unwrap_or_error(Failure("missing body")),
    ),
  )
}

///|
async fn invoke(
  args : Array[String],
  replies~ : Array[@testing.Canned] = [],
  env~ : Map[String, String] = {
    "GH_TOKEN": "fixture-token",
    "GH_REPO": "acme/widgets",
  },
  input~ : Bytes = b"",
  files? : Map[String, Bytes],
  cache~ : Map[String, String] = Map([]),
  config? : Map[String, String],
  browser? : Array[String],
  git? : Array[Array[String]],
) -> ResultCapture {
  let backend = @testing.BackendStub::new()
  for reply in replies {
    ignore(backend.expect(_ => true, reply))
  }
  let out = @buffer.Buffer()
  let err = StringBuilder()
  let app : @application.Application = {
    backend,
    io: {
      env: key => env.get(key),
      open_url: url => {
        if browser is Some(links) {
          links.push(url)
        } else {
          fail("unexpected browser request")
        }
      },
      write: (path, content, _) => {
        if files is Some(output) {
          output[path] = content
        } else {
          fail("unexpected file write")
        }
      },
      directory: _ => if files is None { fail("unexpected directory creation") },
      read: file => {
        if file == "-" {
          input
        } else if files is Some(store) && store.get(file) is Some(data) {
          data
        } else {
          fail("missing file")
        }
      },
      shell: (_, _) => fail("unexpected shell"),
      clipboard: _ => fail("unexpected clipboard"),
      edit: (_, _) => fail("unexpected editor"),
      exists: path => files is Some(output) && output.contains(path),
      git: args => {
        if git is Some(calls) {
          calls.push(args)
          ""
        } else {
          match args {
            ["symbolic-ref", ..] => "fix/docs"
            ["check-ref-format", ..] => ""
            ["log", ..] => "Fix docs\u0000Fix links\n\u0000"
            ["remote", "get-url", "origin"] => "git@github.com:org/local.git"
            _ => fail("unexpected git call")
          }
        }
      },
      stdout: b => out.write_bytesview(b),
      stderr: s => err.write_string(s),
    },
    cache: {
      get: k => cache.get(k),
      put: (k, v) => cache[k] = v,
      clear: () => cache.clear(),
    },
    config: {
      read: k => config.bind(items => items.get(k)),
      replace: (k, v) => {
        if config is Some(items) {
          items[k] = v
        } else {
          fail("unexpected config update")
        }
      },
      lookup: (_, _) => None,
      update: (_, _, _) => fail("unexpected credential update"),
    },
  }
  let code = app.run(args)
  backend.verify()
  {
    code,
    stdout: out.to_bytes(),
    stderr: err.to_string(),
    requests: backend.sent(),
  }
}

///|
fn ok(data : Json) -> @testing.Canned {
  @testing.Canned::bytes(200, body=@utf8.encode(data.stringify()))
}

///|
fn page(data : Json, url : String) -> @testing.Canned {
  @testing.Canned::bytes(
    200,
    body=@utf8.encode(data.stringify()),
    headers=@http.Headers::of([("Link", "<\{url}>; rel=\"next\"")]),
  )
}
