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
  tunnel? : @relay.Tunnel,
  configured~ : String = "",
  terminal~ : Bool = false,
  target~ : String = "linux-amd64",
  on_menu? : async (String, Array[String]) -> @host.Selection,
  on_secret? : async (String) -> String?,
  installs? : Array[@host.InstallKind],
  on_edit? : async (String, String) -> String,
  on_open? : async (String) -> Unit,
  on_error? : async (String) -> Unit,
  on_execute? : async (String, Array[String]) -> Int32,
  files? : Map[String, Bytes],
  cache~ : Map[String, String] = Map([]),
  config? : Map[String, String],
  browser? : Array[String],
  programs? : Array[Array[String]],
  git? : Array[Array[String]],
  on_git? : async (Array[String]) -> String,
) -> ResultCapture {
  let backend = @testing.BackendStub::new()
  for reply in replies {
    ignore(backend.expect(_ => true, reply))
  }
  let out = @buffer.Buffer()
  let mut unread = !input.is_empty()
  let lines = (@utf8.decode(input) catch { _ => "" }).split("\n").collect()
  if lines.last() == Some("") {
    ignore(lines.pop())
  }
  let answers = lines.iter()
  let err = StringBuilder()
  let app : @application.Application = {
    backend,
    connect: (_, run) => {
      run(tunnel.unwrap_or_error(Failure("unexpected relay connection")))
    },
    io: {
      terminal: _ => terminal,
      remote: (mode, args) => {
        let bin = if mode is Copy { "scp" } else { "ssh" }
        if on_execute is Some(f) {
          return f(bin, args)
        }
        guard programs is Some(calls) else { fail("unexpected remote command") }
        calls.push([bin, ..args])
        0
      },
      read_chunk: () => {
        if unread {
          unread = false
          Some(input)
        } else {
          None
        }
      },
      create_private: (path, data) => {
        guard files is Some(store) && !store.contains(path) else {
          fail("unexpected key creation")
        }
        store[path] = data
      },
      ssh_config: _ => configured,
      env: key => env.get(key),
      open_url: url => {
        if on_open is Some(f) {
          return f(url)
        }
        if browser is Some(links) {
          links.push(url)
        } else {
          fail("unexpected browser request")
        }
      },
      write_stream: (path, clobber, produce) => {
        guard files is Some(store) && (clobber || !store.contains(path)) else {
          raise Failure("cannot write file")
        }
        let buffer = @buffer.Buffer()
        produce(chunk => buffer.write_bytesview(chunk))
        store[path] = buffer.to_bytes()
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
      menu: on_menu.unwrap_or((_, _) => Unavailable),
      read_secret: on_secret.unwrap_or(_ => fail("unexpected secret prompt")),
      read_line: () => {
        answers.next().map(line => line.trim_end(chars="\r").to_owned())
      },
      execute: (bin, args) => {
        guard programs is Some(calls) else { fail("unexpected program") }
        calls.push([bin, ..args])
        0
      },
      extension_target: () => target,
      install: (dir, items, force, kind) => {
        if installs is Some(calls) {
          calls.push(kind)
        }
        guard files is Some(store) else { fail("unexpected install") }
        for key, data in items {
          if !force && store.contains(dir + "/" + key) {
            fail("already installed")
          }
          store[dir + "/" + key] = data
        }
      },
      realpath: path => path,
      entries: path => {
        let entries : Map[String, @host.Entry] = Map([])
        if files is Some(files) {
          for key, _ in files {
            if key.strip_prefix(path + "/") is Some(rest) {
              if rest.split_once("/") is Some((folder, _)) {
                entries[folder.to_owned()] = Folder
              } else {
                entries[rest.to_owned()] = File
              }
            }
          }
        }
        entries.iter().collect()
      },
      remove: path => {
        guard files is Some(store) else { fail("unexpected removal") }
        for key in store.keys().collect() {
          if key == path || key.has_prefix(path + "/") {
            store.remove(key)
          }
        }
      },
      link: (_, _) => fail("unexpected link"),
      shell: (_, _) => fail("unexpected shell"),
      clipboard: _ => fail("unexpected clipboard"),
      edit: (command, body) => {
        guard on_edit is Some(f) else { fail("unexpected editor") }
        f(command, body)
      },
      exists: path => {
        files is Some(output) &&
        (
          output.contains(path) ||
          output.keys().any(key => key.has_prefix(path + "/"))
        )
      },
      git: args => {
        if on_git is Some(run) {
          return run(args)
        }
        if git is Some(calls) {
          calls.push(args)
          ""
        } else {
          match args {
            ["symbolic-ref", ..] => "fix/docs"
            ["check-ref-format", ..] => ""
            ["log", ..] => "Fix docs\u0000Fix links\n\u0000"
            ["config", "--local", "--get-regexp", _] =>
              "remote.origin.gh-resolved base"
            ["remote", "get-url", "origin"] => "git@github.com:org/local.git"
            _ => fail("unexpected git call")
          }
        }
      },
      stdout: b => out.write_bytesview(b),
      stderr: s => {
        err.write_string(s)
        if on_error is Some(f) {
          f(s)
        }
      },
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

///|
fn argv(line : String) -> Array[String] {
  line.split(" ").map(s => s.to_owned()).collect()
}

///|
fn graph(data : Json) -> @testing.Canned {
  ok({ "data": data })
}
