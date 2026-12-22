///|
fn port_number(s : StringView) -> Int32 raise {
  let port = @cli.positive(s.to_owned(), "port")
  guard port <= 65535 else { raise Failure("invalid port") }
  port
}

///|
async fn Context::space_connection(self : Context, name : String) -> Unit {
  let args = self.args
  let changes = []
  for pair in args.values("ports") {
    guard pair.split_once(":") is Some((from, to)) else {
      raise Failure("expected a port pair")
    }
    let port = port_number(from)
    if args.nested == "forward" {
      ignore(port_number(to))
    } else if !(to is ("private" | "public" | "org")) {
      raise Failure("expected private, public or org")
    }
    changes.push((port, to.to_owned()))
  }
  guard args.action == "ports" && args.nested != "forward" else {
    raise Failure(
      "codespace " +
      args.action +
      " requires a Dev Tunnels relay connection, unavailable in this Wasm build",
    )
  }
  let space = self.client.request(
    @http.Request::get("user/codespaces/" + name)
    .query("internal", "true")
    .query("refresh", "true"),
  )
  if args.nested == "visibility" {
    for change in changes {
      ignore(self.client.tunnel_ports(space, change~))
    }
    return
  }
  guard self.client.tunnel_ports(space) is { "value": Array(ports), .. } else {
    raise Failure("missing forwarded ports")
  }
  let rows : Array[Json] = []
  for p in ports {
    if p is { "labels": Array(labels), .. } &&
      labels.any(label => {
        label is String(s) && s.equal_ignore_ascii_case("InternalPort")
      }) {
      continue
    }
    let port = port_number(@ops.text(p, "portNumber"))
    let mut visibility = "private"
    if p is { "accessControl": { "entries": Array(entries), .. }, .. } {
      for entry in entries {
        if entry is { "isDeny": true, .. } {
          continue
        }
        if entry is { "type": "Anonymous", .. } {
          visibility = "public"
          break
        }
        if entry is { "provider": "github", .. } {
          visibility = "org"
        }
      }
    }
    rows.push({
      "sourcePort": @json.to_json(port),
      "visibility": Json::string(visibility),
      "browseUrl": Json::string("https://\{name}-\{port}.app.github.dev"),
      "label": Json::string(@ops.text(p, "description")),
    })
  }
  self.show(Json::array(rows), r => {
    columns(
      [
        for k in ["label", "sourcePort", "visibility", "browseUrl"] => {
          @ops.text(r, k)
        }
      ],
    )
  })
}
