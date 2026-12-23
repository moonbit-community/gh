///|
/// Digests of the numbered TUF roots verified by gh 2.102.0. The transport
/// never supplies its own trust anchor.
pub const PUBLIC = "https://tuf-repo-cdn.sigstore.dev"

///|
pub const GITHUB = "https://tuf-repo.github.com"

///|
#derive(ToJson, FromJson)
priv struct State {
  roots : Array[String]
  timestamp : String
  snapshot : String
  targets : String
  target : String
  fetched : Int64
  expires : Int64
}

///|
async fn fetch(client : @github.Client, url : String) -> String {
  let response = client.metadata(url)
  guard response.status == 200 else {
    raise Failure("TUF fetch failed (HTTP \{response.status})")
  }
  @utf8.decode(response.bytes)
}

///|
fn advance(root : Envelope, raw : String) -> Envelope raise {
  let next = envelope(@utf8.encode(raw), "root")
  guard next.version == root.version + 1 else {
    raise Failure("invalid TUF root version")
  }
  next.verify(root, "root")
  next.verify(next, "root")
  next
}

///|
fn child(parent : Envelope, role : String) -> @wire.Value raise {
  field(field(parent.signed, "meta"), role + ".json")
}

///|
fn checked_role(
  raw : String,
  root : Envelope,
  role : String,
  now : Int64,
  previous : String?,
  descriptor? : @wire.Value,
) -> Envelope raise {
  let data = @utf8.encode(raw)
  let metadata = envelope(data, role)
  if descriptor is Some(info) {
    check_file(data, info)
    guard number(info, "version") == metadata.version else {
      raise Failure("TUF version mismatch")
    }
  }
  if previous is Some(old) {
    let prior = envelope(@utf8.encode(old), role)
    guard metadata.version >= prior.version &&
      (
        metadata.version != prior.version ||
        @wire.canonical(metadata.signed) == @wire.canonical(prior.signed)
      ) else {
      raise Failure("TUF " + role + " rollback")
    }
    if role == "snapshot" && field(prior.signed, "meta") is Dict(records) {
      for (name, record) in records {
        guard number(field(field(metadata.signed, "meta"), name), "version") >=
          number(record, "version") else {
          raise Failure("TUF snapshot rollback")
        }
      }
    }
  }
  metadata.verify(root, role)
  metadata.check_expiry(now)
  metadata
}

///|
pub async fn trusted_root(
  client : @github.Client,
  cache : @github.Cache,
  url : String,
  anchor? : Bytes,
  refresh~ : Bool = false,
) -> String {
  let (name, pin) = match (anchor, url) {
    (Some(raw), _) => ("", digest(raw))
    (None, PUBLIC) =>
      (
        "16.root.json", "27aea7e372aa7864065174f0661784fcf8b0e28b1dbfebeada31a0f1fb19167f",
      )
    (None, GITHUB) =>
      (
        "10.root.json", "1666ed970b154e652993f7c6573ae77dba35a3e4b59a0853703af5746e6880f6",
      )
    _ => raise Failure("missing TUF root file")
  }
  let key = "tuf-" + digest(@utf8.encode(url + "/" + pin))
  let now = @env.now().reinterpret_as_int64() / 1000L
  let prior : State? = if (cache.get)(key) is Some(raw) {
    Some(@json.from_json(@json.parse(raw)))
  } else {
    None
  }
  let roots = if prior is Some(old) {
    old.roots
  } else if anchor is Some(data) {
    [@utf8.decode(data)]
  } else {
    [fetch(client, url + "/" + name)]
  }
  guard roots.get(0) is Some(initial) && digest(@utf8.encode(initial)) == pin else {
    raise Failure("TUF root digest mismatch")
  }
  let mut root = envelope(@utf8.encode(initial), "root")
  for i in 1..<roots.length() {
    root = advance(root, roots[i])
  }
  let cached = if !refresh &&
    prior is Some(old) &&
    now >= old.fetched &&
    now < old.expires &&
    now - old.fetched < 86400L {
    Some(old)
  } else {
    None
  }
  if cached is None {
    for i = 0; ; i = i + 1 {
      let result = client.metadata(url + "/\{root.version+1}.root.json")
      if result.status == 404 {
        break
      }
      guard result.status == 200 && i < 32 else {
        raise Failure("TUF root rotation failed")
      }
      let raw = @utf8.decode(result.bytes)
      root = advance(root, raw)
      roots.push(raw)
    }
  }
  root.check_expiry(now)
  let consistent = root.signed.field("consistent_snapshot")
    is Some(Boolean(true))
  fn filename(role : String, info : @wire.Value) -> String raise {
    let prefix = if consistent { "\{number(info,"version")}." } else { "" }
    url + "/" + prefix + role + ".json"
  }
  let timestamp = if cached is Some(old) {
    old.timestamp
  } else {
    fetch(client, url + "/timestamp.json")
  }
  let stamp = checked_role(
    timestamp,
    root,
    "timestamp",
    now,
    prior.map(s => s.timestamp),
  )
  let info = child(stamp, "snapshot")
  let snapshot = if cached is Some(old) {
    old.snapshot
  } else {
    fetch(client, filename("snapshot", info))
  }
  let snap = checked_role(
    snapshot,
    root,
    "snapshot",
    now,
    prior.map(s => s.snapshot),
    descriptor=info,
  )
  let info = child(snap, "targets")
  let targets = if cached is Some(old) {
    old.targets
  } else {
    fetch(client, filename("targets", info))
  }
  let index = checked_role(
    targets,
    root,
    "targets",
    now,
    prior.map(s => s.targets),
    descriptor=info,
  )
  let file = field(field(index.signed, "targets"), "trusted_root.json")
  guard field(file, "hashes").field("sha256") is Some(Text(hash)) &&
    hash.length() == 64 &&
    hash =~ re"^[a-f0-9]+$" &&
    number(file, "length") <= 1024 * 1024 else {
    raise Failure("invalid TUF target descriptor")
  }
  let prefix = if consistent { hash + "." } else { "" }
  let target = if cached is Some(old) {
    old.target
  } else {
    fetch(client, url + "/targets/" + prefix + "trusted_root.json")
  }
  check_file(@utf8.encode(target), file)
  ignore(@sigstore.TrustedRoot::parse(target))
  if cached is None {
    let expires = root.expires
      .min(stamp.expires)
      .min(snap.expires)
      .min(index.expires)
    let state : State = {
      roots,
      timestamp,
      snapshot,
      targets,
      target,
      fetched: now,
      expires,
    }
    (cache.put)(key, @json.to_json(state).stringify())
  }
  target
}
