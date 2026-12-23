///|
/// Only use unsigned metadata to select a candidate. The signer policy and
/// ref check below operate on the payload returned by the verifier.
fn release_candidate(bundle : Json, tag : String) -> String? raise {
  guard bundle is { "dsseEnvelope": { "payload": String(raw), .. }, .. } else {
    raise Failure("missing release statement")
  }
  let json = @json.parse(@utf8.decode(@base64.decode(raw)))
  guard json
    is { "predicate": { "tag": String(name), .. }, "subject": Array(items), .. } &&
    tag == name else {
    return None
  }
  for item in items {
    if item is { "digest": { "sha256": String(hash), .. }, .. } {
      return Some("sha256:" + hash)
    }
  }
  raise Failure("the verifier requires a signed SHA-256 subject")
}

///|
pub struct VerifiedRelease {
  bundle : Json
  result : @sigstore.VerifiedBundle
  reference : String
  subjects : Array[Json]
}

///|
pub async fn verify_release(
  client : @github.Client,
  repo : @github.Repository,
  tag : String,
  asset : @sigstore.ArtifactDigest?,
  cache : @github.Cache,
) -> VerifiedRelease {
  guard repo.host == "github.com" else {
    raise Failure("release verification requires the GitHub.com trust domain")
  }
  let path = "repos/\{repo.slug()}"
  let reference = client.request(
    @http.Request::get(path + "/git/ref/tags/" + @http.percent_encode(tag)),
  )
  guard reference is { "object": { "sha": String(sha), .. }, .. } &&
    sha =~ re"^([a-f0-9]{40}|[a-f0-9]{64})$" else {
    raise Failure("invalid tag reference")
  }
  let algorithm = if sha.length() == 40 { "sha1" } else { "sha256" }
  let req = @http.Request::get("\{path}/attestations/\{algorithm}:\{sha}").query(
    "predicate_type", "release",
  )
  let items = collect(client, req, 100, envelope="attestations")
  let mut selected = None
  for item in items {
    let bundle = attestation_bundle(client, item)
    if release_candidate(bundle, tag) is Some(candidate) {
      guard selected is None else {
        raise Failure("duplicate release attestations")
      }
      selected = Some((bundle, candidate, field(item, "repository_id")))
    }
  }
  guard selected is Some((bundle, candidate, id)) else {
    raise Failure("no signed release attestation found for " + tag)
  }
  let digest = match asset {
    Some(digest) => digest
    None => @sigstore.ArtifactDigest::parse(candidate)
  }
  let policy = @sigstore.Policy::github_release(
    @sigstore.GitHubRepository::parse(repo.slug()),
    tag=@sigstore.ReleaseTag::parse(tag),
  )
  let policy = if id is Number(_) {
    policy.repository_id(@sigstore.GitHubId::parse(id.stringify()))
  } else {
    policy
  }
  let signed = @sigstore.Bundle::parse(bundle.stringify()) catch {
    _ => raise Failure("invalid release attestation bundle")
  }
  let now = @sigstore.Instant::from_unix_seconds(
    @env.now().reinterpret_as_int64() / 1000L,
  )
  let verified = match
    @sigstore.verify(
      signed,
      digest,
      @sigstore.TrustedRoot::parse(
        @trust.trusted_root(client, cache, @trust.GITHUB),
      ),
      policy,
      now~,
    ) {
    Verified(facts) => facts
    Rejected(reason) =>
      raise Failure("release verification failed: " + reason.message())
  }
  guard verified.statement is Some(statement) else {
    raise Failure("missing verified statement")
  }
  let payload = @json.parse(@utf8.decode(statement.payload))
  guard payload is { "subject": Array(subjects), .. } &&
    subjects.any(s => field(field(s, "digest"), algorithm) == Json::string(sha)) else {
    raise Failure("release tag digest does not match signed statement")
  }
  { bundle, result: verified, reference: algorithm + ":" + sha, subjects, }
}

///|
pub async fn attestation_bundle(client : @github.Client, item : Json) -> Json {
  match item {
    { "bundle": Object(obj), .. } => Json::object(obj)
    { "bundle_url": String(url), .. } => {
      let reply = client.public_download(url)
      client.check(reply)
      let raw = @snappy.decompress_raw(reply.bytes, max_output=10 * 1024 * 1024) catch {
        _ => raise Failure("invalid compressed release bundle")
      }
      @json.parse(@utf8.decode(raw))
    }
    _ => raise Failure("missing attestation bundle")
  }
}
