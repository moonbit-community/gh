///|
priv struct Registry {
  client : Client
  host : String
  repository : String
  credentials : async (String) -> String?
  mut authorization : String?
}

///|
const MANIFEST_TYPES = "application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json"

///|
fn Client::image_reference(
  self : Client,
  image : String,
  credentials : async (String) -> String?,
) -> (Registry, String) raise {
  let mut path = image[:]
  let mut host = "registry-1.docker.io"
  if path.find("/") is Some(i) &&
    (
      path[:i].contains(".") ||
      path[:i] == "localhost" ||
      path[:i].contains(":")
    ) {
    let registry = if path[:i].split_once(":") is Some((name, port)) {
      let n = @string.parse_int(port)
      guard n > 0 && n <= 65535 else {
        raise Failure("invalid OCI registry port")
      }
      hostname(name.to_owned()) + ":" + n.to_string()
    } else {
      hostname(path[:i].to_owned())
    }
    if !(registry is ("docker.io" | "index.docker.io")) {
      host = registry
    }
    path = path[i + 1:]
  }
  let mut reference = "latest"
  if path.find("@") is Some(i) {
    reference = path[i + 1:].to_owned()
    ignore(@sigstore.ArtifactDigest::parse(reference))
    path = path[:i]
  }
  if path.find(":") is Some(i) {
    let tag = path[i + 1:]
    guard tag.length() <= 128 && tag =~ re"^[a-zA-Z0-9_][a-zA-Z0-9_.\-]*$" else {
      raise Failure("invalid OCI image tag")
    }
    if reference == "latest" {
      reference = tag.to_owned()
    }
    path = path[:i]
  }
  guard path.length() <= 255 &&
    path.split("/").all(part => part =~ re"^[a-z0-9]+((\.|__?|-+)[a-z0-9]+)*$") else {
    raise Failure("invalid OCI image repository")
  }
  let repository = if host == "registry-1.docker.io" && !path.contains("/") {
    "library/" + path.to_owned()
  } else {
    path.to_owned()
  }
  (
    { client: self, host, repository, credentials, authorization: None, },
    reference,
  )
}

///|
/// The registry cannot choose a different credential origin or widen the
/// requested scope. GitHub API credentials never participate in this flow.
async fn Registry::authorize(self : Registry, challenge : String) -> Unit {
  if challenge.has_prefix("Basic ") &&
    (self.credentials)(self.host) is Some(auth) {
    self.authorization = Some("Basic " + auth)
    return
  }
  guard challenge.strip_prefix("Bearer ") is Some(fields) else {
    raise Failure("OCI registry requires authentication")
  }
  let params = Map([])
  for field in fields.split(",") {
    if field.trim().split("=").collect() is [name, ['"', .. value, '"']] {
      params[name.to_owned()] = value.to_owned()
    }
  }
  guard params.get("realm") is Some(realm) &&
    (
      realm.has_prefix("https://" + self.host + "/") ||
      (
        self.host == "registry-1.docker.io" &&
        realm == "https://auth.docker.io/token"
      )
    ) &&
    !realm.contains_any(chars="?#\\\r\n ") else {
    raise Failure("refusing unexpected OCI token service")
  }
  let request = @http.Request::get(realm)
    .header("Accept", "application/json")
    .query("scope", "repository:" + self.repository + ":pull")
  let request = if params.get("service") is Some(service) {
    request.query("service", service)
  } else {
    request
  }
  let request = if (self.credentials)(self.host) is Some(auth) {
    request.header("Authorization", "Basic " + auth)
  } else {
    request
  }
  let reply = self.client.exchange(request, authenticated=false)
  guard reply.status == 200 &&
    reply.json()
    is ({ "token": String(token), .. } | { "access_token": String(token), .. }) &&
    !token.is_empty() &&
    token.iter().all(c => c.is_ascii_graphic()) else {
    raise Failure("OCI registry authorization failed")
  }
  self.authorization = Some("Bearer " + token)
}

///|
async fn Registry::get(self : Registry, kind : String, name : String) -> Reply {
  let blob = kind == "blobs"
  let request = @http.Request::get(
    "https://\{self.host}/v2/\{self.repository}/\{kind}/\{name}",
  ).header(
    "Accept",
    if blob {
      "application/octet-stream"
    } else {
      MANIFEST_TYPES
    },
  )
  let mut reply = self.client.exchange(
    if self.authorization is Some(token) {
      request.header("Authorization", token)
    } else {
      request
    },
    authenticated=false,
  )
  if reply.status == 401 && self.authorization is None {
    self.authorize(reply.headers.get("WWW-Authenticate").unwrap_or(""))
    reply = self.client.exchange(
      request.header("Authorization", self.authorization.unwrap()),
      authenticated=false,
    )
  }
  if blob && reply.status is (301 | 302 | 303 | 307 | 308) {
    reply = self.client.public_download(
      reply.headers.get("Location").unwrap_or(""),
      binary=true,
    )
  }
  if reply.status == 404 {
    return reply
  }
  guard reply.status == 200 else {
    raise Failure("OCI registry request failed (HTTP \{reply.status})")
  }
  if kind != "referrers" {
    let hash = @sigstore.ArtifactDigest::of_bytes(reply.bytes).to_string()
    if (name.has_prefix("sha256:") && hash != name) ||
      (
        reply.headers.get("Docker-Content-Digest") is Some(expected) &&
        hash != expected
      ) {
      raise Failure("OCI \{kind} digest mismatch")
    }
  }
  reply
}

///|
async fn Registry::bundles(self : Registry, subject : String) -> Array[Json] {
  let mut index = self.get("referrers", subject)
  if index.status == 404 {
    index = self.get("manifests", subject.replace_all(old=":", new="-"))
    if index.status == 404 {
      return []
    }
  }
  guard index.json() is { "manifests": Array(entries), .. } else {
    raise Failure("invalid OCI referrers index")
  }
  let bundles = []
  let mut total = 0
  for entry in entries {
    guard entry
      is { "artifactType": String(media), "digest": String(reference), .. } &&
      media.has_prefix("application/vnd.dev.sigstore.bundle") else {
      continue
    }
    guard bundles.length() < 1000 else {
      raise Failure("too many OCI attestations")
    }
    ignore(@sigstore.ArtifactDigest::parse(reference))
    let manifest = self.get("manifests", reference)
    guard manifest.status == 200 &&
      manifest.json()
      is {
        "subject": { "digest": String(image), .. },
        "layers": [{ "digest": String(layer), .. }, ..],
        ..
      } &&
      image == subject else {
      raise Failure("invalid OCI attestation manifest")
    }
    ignore(@sigstore.ArtifactDigest::parse(layer))
    let blob = self.get("blobs", layer)
    guard blob.status == 200 else {
      raise Failure("missing OCI attestation layer")
    }
    let bytes = if blob.bytes is [0x1f, 0x8b, ..] {
      @gzip.gunzip(blob.bytes, limit=MAX_RESPONSE - total)
    } else {
      blob.bytes
    }
    total += bytes.length()
    guard total <= MAX_RESPONSE else {
      raise Failure("OCI attestation layers too large")
    }
    bundles.push(@json.parse(@utf8.decode(bytes), preserve_number_repr=true))
  }
  bundles
}

///|
pub async fn Client::oci_artifact(
  self : Client,
  image : String,
  bundles~ : Bool,
  credentials~ : async (String) -> String?,
) -> (@sigstore.ArtifactDigest, Array[Json]) {
  let (registry, reference) = self.image_reference(image, credentials)
  let manifest = registry.get("manifests", reference)
  guard manifest.status == 200 else { raise Failure("OCI image not found") }
  let digest = @sigstore.ArtifactDigest::of_bytes(manifest.bytes)
  (digest, if bundles { registry.bundles(digest.to_string()) } else { [] })
}
