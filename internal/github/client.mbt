///|
pub struct Client {
  host : String
  priv origin : String
  priv token : String?
  priv backend : &@http.Backend
}

///|
pub fn Client::Client(
  host : String,
  backend : &@http.Backend,
  token? : String,
) -> Client raise {
  let host = hostname(host)
  let origin = if host == "github.com" {
    "https://api.github.com"
  } else if host.has_suffix(".ghe.com") {
    "https://api." + host
  } else {
    "https://" + host
  }
  { host, origin, token, backend, }
}

///|
pub fn public_host(host : String) -> Bool {
  host == "github.com" || host.has_suffix(".ghe.com")
}

///|
/// Resolve paths once. Never send credentials to a server named by a Link header.
fn Client::resolve(self : Client, endpoint : String) -> String raise {
  guard !endpoint.contains_any(chars="\r\n\t #") else {
    raise Failure("invalid API path")
  }
  if endpoint.contains("://") && !endpoint.has_prefix("/") {
    guard endpoint.has_prefix(self.origin + "/") else {
      raise Failure("refusing cross-origin API request")
    }
    return endpoint
  }
  let path = endpoint.trim_start(chars="/")
  if public_host(self.host) {
    "\{self.origin}/\{path}"
  } else if path == "graphql" || path.has_prefix("graphql?") {
    "\{self.origin}/api/\{path}"
  } else {
    "\{self.origin}/api/v3/\{path}"
  }
}

///|
pub struct Reply {
  status : Int32
  headers : @http.Headers
  bytes : Bytes
}

///|
pub fn Reply::failed(self : Reply) -> Bool {
  self.status < 200 || self.status >= 300
}

///|
pub fn Reply::next(self : Reply) -> String? {
  @client.parse_link_next(self.headers)
}

///|
pub fn Reply::json(self : Reply) -> Json raise {
  @json.parse(@utf8.decode(self.bytes), preserve_number_repr=true) catch {
    _ => raise Failure("expected a JSON response from GitHub")
  }
}

///|
pub fn Client::redact(self : Client, message : String) -> String {
  if self.token is Some(token) && !token.is_empty() {
    message.replace_all(old=token, new="[redacted]")
  } else {
    message
  }
}

///|
fn Client::error_detail(self : Client, reply : Reply) -> String {
  match (reply.json() catch { _ => Json::null() }) {
    { "message": String(msg), .. } => self.redact(msg)
    _ => @http.reason_phrase(reply.status)
  }
}

///|
/// Only pass resource paths with credential-free parameters here. Arbitrary
/// user API queries and signed download locations must never be echoed.
pub fn Client::http_error(
  self : Client,
  path : String,
  reply : Reply,
) -> String raise {
  let url = self.redact(self.resolve(path))
  "HTTP \{reply.status}: \{self.error_detail(reply)} (\{url})"
}

///|
pub fn Client::check(
  self : Client,
  reply : Reply,
  graphql~ : Bool = false,
) -> Unit raise {
  if reply.failed() {
    raise Failure("\{self.error_detail(reply)} (HTTP \{reply.status})")
  }
  if !graphql {
    return
  }
  let body = reply.json() catch { _ => Json::null() }
  if body is { "errors": [first, ..], .. } {
    match first {
      { "message": String(msg), .. } =>
        raise Failure("GraphQL: " + self.redact(msg))
      _ => raise Failure("GraphQL request failed")
    }
  }
}

///|
const MAX_RESPONSE : Int32 = 32 * 1024 * 1024

///|
/// One exchange, including error responses. No implicit redirects or retries.
pub async fn Client::send(self : Client, request : @http.Request) -> Reply {
  let url = self.resolve(request.url)
  self.exchange({ ..request, url, }, authenticated=true)
}

///|
async fn Client::exchange(
  self : Client,
  request : @http.Request,
  authenticated~ : Bool,
  max~ : Int32 = MAX_RESPONSE,
  write? : async (Bytes) -> Unit,
) -> Reply {
  let mut headers = request.headers
  if !headers.contains("Accept") {
    headers = headers.add("Accept", "application/vnd.github+json")
  }
  if !headers.contains("User-Agent") {
    headers = headers.add("User-Agent", "moonx-gh")
  }
  if authenticated &&
    self.token is Some(value) &&
    !headers.contains("Authorization") {
    headers = headers.add("Authorization", "Bearer " + value)
  }
  let wire = { ..request, headers, }
  // File downloads are bounded by idle time. Buffer API responses and
  // redirect/error bodies only up to the configured in-memory limit.
  let timeout = Some(30000)
  let response = self.backend.send(wire, {
    timeout_ms: timeout,
    body: if write is Some(_) ||
      headers.get("Accept") == Some("application/octet-stream") {
      Stream(idle_ms=timeout)
    } else {
      Exchange(max_bytes=max)
    },
  }) catch {
    _ => {
      let host = @http.Url::parse(request.url).host.unwrap_or(self.host)
      raise Failure("could not complete \{request.meth} request to \{host}")
    }
  }
  defer response.close()
  if write is Some(write) && response.status >= 200 && response.status < 300 {
    guard response.status == 200 else {
      raise Failure("expected a complete download")
    }
    if response.body is Stream(stream) {
      let source = stream.take() catch {
        _ => raise Failure("could not open download stream")
      }
      defer source.close()
      for ;; {
        let chunk = source.read_some() catch {
          _ => raise Failure("download interrupted")
        }
        guard chunk is Some(bytes) else { break }
        write(bytes)
      }
    } else if response.body.as_bytes() is Some(bytes) {
      write(bytes)
    } else {
      raise Failure("unsupported download body")
    }
    return { status: response.status, headers: response.headers, bytes: b"", }
  }
  let bytes = response.body.read_all(max~) catch {
    @http.TransportError(kind=Timeout(..), ..) =>
      raise Failure("response body read timed out")
    @http.TransportError(kind=TooLarge(limit~), ..) =>
      raise Failure("response exceeds \{limit} bytes")
    _ => raise Failure("could not read response body")
  }
  { status: response.status, headers: response.headers, bytes, }
}

///|
pub async fn Client::request(self : Client, request : @http.Request) -> Json {
  let reply = self.send(request)
  self.check(reply, graphql=request.url == "graphql")
  if reply.bytes.is_empty() {
    Json::null()
  } else {
    reply.json()
  }
}

///|
pub async fn Client::graphql(
  self : Client,
  query : String,
  variables : Json,
) -> Json {
  let result = self.request(
    @http.Request::post("graphql").body_json({
      "query": Json::string(query),
      "variables": variables,
    }),
  )
  guard result is { "data": data, .. } else {
    raise Failure("missing GraphQL data")
  }
  data
}

///|
/// The Copilot endpoint comes from the signed-in viewer. Constrain the
/// destination separately from normal REST requests and never follow redirects.
pub async fn Client::copilot(self : Client) -> Client {
  guard self.host == "github.com" else {
    raise Failure("agent tasks require GitHub.com")
  }
  let data = self.graphql(
    "query CopilotEndpoints { viewer { copilotEndpoints { api } } }",
    {},
  )
  guard data
    is { "viewer": { "copilotEndpoints": { "api": String(url), .. }, .. }, .. } &&
    url.trim_end(chars="/") =~ re"^https://api(\.(business|individual|enterprise))?\.githubcopilot\.com$" else {
    raise Failure("invalid Copilot API origin")
  }
  { ..self, origin: url.trim_end(chars="/").to_owned(), }
}
