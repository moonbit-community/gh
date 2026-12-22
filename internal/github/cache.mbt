///|
pub(all) struct Cache {
  get : async (String) -> String?
  put : async (String, String) -> Unit
  clear : async () -> Unit
}

///|
fn cached_reply(raw : String, lifetime : UInt64) -> Reply? raise {
  guard @json.parse(raw)
    is { "at": String(at), "headers": fields, "body": String(content), .. } else {
    return None
  }
  let now = @env.now()
  let saved = @string.parse_uint64(at)
  if saved > now || now - saved >= lifetime {
    return None
  }
  let pairs : Array[(String, String)] = @json.from_json(fields)
  let headers = @http.Headers::of(pairs)
  headers.validate()
  Some({ status: 200, headers, bytes: @base64.decode(content), })
}

///|
/// Cache only explicit, successful, bodyless GETs. The digest separates
/// accounts and representations. No request data is written to disk.
pub async fn Client::cached_get(
  self : Client,
  req : @http.Request,
  cache : Cache,
  lifetime : UInt64,
) -> Reply {
  guard req.meth.to_string() == "GET" && req.body is Empty else {
    raise Failure("cannot cache this request")
  }
  let parts : Json = [
    Json::string(self.resolve(req.url)),
    @json.to_json(self.token),
    @json.to_json(req.headers.iter().collect()),
  ]
  let key = @base64.encode(
    @sha2.hash(@utf8.encode(parts.stringify())),
    url_safe=true,
    padding=false,
  )
  if (cache.get)(key) is Some(raw) {
    let hit = cached_reply(raw, lifetime) catch { _ => None }
    if hit is Some(reply) {
      return reply
    }
  }
  let reply = self.send(req)
  if reply.status == 200 &&
    !reply.headers
    .get("Cache-Control")
    .unwrap_or("")
    .to_lower()
    .contains("no-store") &&
    !reply.headers.contains("Set-Cookie") {
    let headers = reply.headers
      .iter()
      .filter(pair => {
        pair.0.to_lower()
        is ("link"
        | "content-type"
        | "etag"
        | "last-modified"
        | "date"
        | "cache-control")
      })
      .collect()
    let entry : Json = {
      "at": Json::string(@env.now().to_string()),
      "headers": @json.to_json(headers),
      "body": Json::string(@base64.encode(reply.bytes)),
    }
    (cache.put)(key, entry.stringify())
  }
  reply
}
