///|
/// Codespaces selection uses fixed, credential-free query parameters. Only
/// include the request URL for these calls, never arbitrary API requests.
pub fn Client::codespace_error(
  self : Client,
  path : String,
  reply : Reply,
) -> String raise {
  let url = self.resolve(path)
  let detail = self.error_detail(reply)
  let message = "HTTP \{reply.status}: \{detail} (\{self.redact(url)})"
  let granted = reply.headers.get("X-OAuth-Scopes").unwrap_or("")
  let accepted = reply.headers.get("X-Accepted-OAuth-Scopes").unwrap_or("")
  fn has_scope(scopes : String) -> Bool {
    scopes.split(",").any(s => s.trim() == "codespace")
  }
  if reply.status >= 400 &&
    reply.status < 500 &&
    reply.status != 422 &&
    !granted.is_empty() &&
    has_scope(accepted) &&
    !has_scope(granted) {
    return message +
      "\nThis API operation needs the \"codespace\" scope. To request it, run:  gh auth refresh -h \{self.host} -s codespace"
  }
  message
}

///|
pub struct Endpoint {
  url : String
  token : String
  keys : Array[String]
}

///|
pub async fn Client::relay_endpoint(self : Client, space : Json) -> Endpoint {
  let (base, management) = self.management(space)
  guard space
    is {
      "connection": {
        "tunnelProperties": { "connectAccessToken": String(token), .. },
        ..
      },
      ..
    } &&
    !token.is_empty() &&
    token.iter().all(c => c.is_ascii_graphic()) else {
    raise Failure("missing Dev Tunnels connect token")
  }
  let info = self
    .manage(@http.Request::get(base).query("includePorts", "true"), management)
    .json()
  guard info is { "endpoints": Array(endpoints), .. } else {
    raise Failure("no relay endpoint for codespace")
  }
  let mut endpoint = None
  for item in endpoints {
    guard item
      is { "connectionMode": "TunnelRelay", "clientRelayUri": String(url), .. } else {
      continue
    }
    guard endpoint is None else { raise Failure("multiple Dev Tunnels hosts") }
    // Only the service data origin receives a connect token. Web forwarding
    // domains can point at arbitrary user applications.
    guard url =~ re"^wss://[a-z0-9\-]+\.rel\.tunnels\.api\.visualstudio\.com(:443)?/" &&
      url.iter().all(c => c.is_ascii_graphic()) &&
      !url.contains_any(chars="#\\") else {
      raise Failure("invalid Dev Tunnels relay origin")
    }
    let keys = []
    if item is { "hostPublicKeys": Array(pins), .. } {
      for pin in pins {
        guard pin is String(key) else {
          raise Failure("invalid relay host key")
        }
        keys.push(key)
      }
    }
    endpoint = Some(Endpoint::{ url, token, keys, })
  }
  endpoint.unwrap_or_error(Failure("no relay endpoint for codespace"))
}

///|
pub async fn Client::forward_port(
  self : Client,
  space : Json,
  port : Int32,
  internal~ : Bool,
) -> Unit {
  guard port > 0 && port <= 65535 else {
    raise Failure("invalid forwarded port")
  }
  let (base, token) = self.management(space)
  let url = base + "/ports/" + port.to_string()
  let existing = self.manage(
    @http.Request::get(url).query("includePorts", "true"),
    token,
    allow=404,
  )
  let protocol = if existing.status == 404 {
    "http"
  } else if existing.json() is { "protocol": String(p), .. } {
    p
  } else {
    raise Failure("invalid tunnel port protocol")
  }
  let label = if internal { "InternalPort" } else { "UserForwardedPort" }
  ignore(
    self.manage(
      @http.Request::put(url)
      .query("includePorts", "true")
      .header("If-None-Match", "*")
      .body_json({
        "portNumber": @json.to_json(port),
        "protocol": Json::string(protocol),
        "labels": [Json::string(label)],
      }),
      token,
      allow=409,
    ),
  )
}
