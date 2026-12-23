///|
/// Only accept the hosted Dev Tunnels origin, and use the scoped port
/// management token exclusively. No GitHub credentials or redirects.
fn Client::management(self : Client, space : Json) -> (String, String) raise {
  guard self.host == "github.com" &&
    space
    is {
      "connection": {
        "tunnelProperties": {
          "clusterId": String(cluster),
          "tunnelId": String(id),
          "serviceUri": String(service),
          "managePortsAccessToken": String(token),
          ..
        },
        ..
      },
      ..
    } &&
    service.trim_end(chars="/") ==
    "https://global.rel.tunnels.api.visualstudio.com" &&
    cluster =~ re"^[a-z0-9\-]+$" &&
    id =~ re"^[a-zA-Z0-9\-]+$" &&
    !token.is_empty() &&
    token.iter().all(c => c.is_ascii_graphic()) else {
    raise Failure("invalid Dev Tunnels connection information")
  }
  ("https://\{cluster}.rel.tunnels.api.visualstudio.com/tunnels/\{id}", token)
}

///|
pub async fn Client::tunnel_ports(
  self : Client,
  space : Json,
  change? : (Int32, String),
) -> Json {
  let (base, token) = self.management(space)
  let url = base + "/ports"
  let req = match change {
    None => @http.Request::get(url)
    Some((port, visibility)) => {
      guard port > 0 &&
        port <= 65535 &&
        space
        is {
          "runtime_constraints": {
            "allowed_port_privacy_settings": Array(settings),
            ..
          },
          ..
        } &&
        settings.contains(Json::string(visibility)) else {
        raise Failure("port visibility not permitted")
      }
      let entry : Json = match visibility {
        "public" =>
          { "type": "Anonymous", "subjects": [], "scopes": ["connect"] }
        "org" =>
          {
            "type": "Organizations",
            "subjects": ["1"],
            "provider": "github",
            "scopes": ["connect"],
          }
        "private" =>
          {
            "type": "Organizations",
            "subjects": ["1"],
            "scopes": [],
            "isDeny": true,
          }
        _ => raise Failure("invalid visibility")
      }
      @http.Request::put(url + "/" + port.to_string())
      .header("If-Match", "*")
      .body_json({ "accessControl": { "entries": [entry] } })
    }
  }
  let res = self.manage(req, token)
  if res.bytes.is_empty() {
    Json::null()
  } else {
    res.json()
  }
}

///|
async fn Client::manage(
  self : Client,
  req : @http.Request,
  token : String,
  allow? : Int32,
) -> Reply {
  let res = self.exchange(
    req
    .query("api-version", "2023-09-27-preview")
    .header("Accept", "application/json")
    .header("Authorization", "Tunnel " + token),
    authenticated=false,
  )
  guard (res.status >= 200 && res.status < 300) || Some(res.status) == allow else {
    raise Failure("Dev Tunnels returned HTTP \{res.status}")
  }
  res
}
