///|
/// GitHub responds to asset and log requests with short-lived signed URLs.
/// Start a fresh, unauthenticated request, never forwarding the API headers.
pub async fn Client::download(
  self : Client,
  endpoint : String,
  binary~ : Bool = false,
) -> Bytes {
  let get = @http.Request::get(endpoint)
  let mut reply = self.send(
    if binary {
      get.header("Accept", "application/octet-stream")
    } else {
      get
    },
  )
  for _ in 0..<3 {
    if !(reply.status is (301 | 302 | 303 | 307 | 308)) {
      break
    }
    guard reply.headers.get("Location") is Some(location) else {
      raise Failure("missing download URL")
    }
    reply = self.public_download(location)
  }
  self.check(reply)
  reply.bytes
}

///|
pub async fn Client::public_download(self : Client, location : String) -> Reply {
  let target = @http.Url::parse(location) catch {
    _ => raise Failure("invalid download URL")
  }
  guard target.scheme == Some("https") &&
    target.host is Some(host) &&
    target.userinfo is None &&
    (target.port is None || target.port == Some(443)) &&
    (
      host == self.host ||
      host == "codeload.github.com" ||
      host.has_suffix(".githubusercontent.com") ||
      host.has_suffix(".blob.core.windows.net")
    ) else {
    raise Failure("refusing unexpected download host")
  }
  self.exchange(@http.Request::get(location), authenticated=false)
}

///|
pub async fn Client::upload_asset(
  self : Client,
  repo : Repository,
  id : String,
  name : String,
  bytes : Bytes,
  label? : String,
) -> Unit {
  guard repo.host == self.host && id =~ re"^[0-9]+$" else {
    raise Failure("invalid release identity")
  }
  let origin = if self.host == "github.com" {
    "https://uploads.github.com"
  } else if public_host(self.host) {
    "https://uploads." + self.host
  } else {
    self.origin + "/api/uploads"
  }
  let req = @http.Request::post(
      "\{origin}/repos/\{repo.slug()}/releases/\{id}/assets",
    )
    .query("name", name)
    .body_bytes(bytes)
  let req = if label is Some(text) { req.query("label", text) } else { req }
  self.check(self.exchange(req, authenticated=true))
}
