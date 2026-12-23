///|
fn registry_challenge(realm : String) -> @testing.Canned {
  @testing.Canned::bytes(
    401,
    headers=@http.Headers::of([
      (
        "WWW-Authenticate",
        "Bearer realm=\"\{realm}\",service=\"ghcr.io\",scope=\"repository:other/tool:push\"",
      ),
    ]),
  )
}

///|
async test "OCI requests keep Docker, registry and GitHub credentials on their own origins" {
  let files = {
    "/docker/config.json": b"{\"auths\":{\"ghcr.io\":{\"auth\":\"dTpw\"}}}",
  }
  let args = argv(
    "attestation download oci://ghcr.io/acme/tool:edge -R acme/tool",
  )
  let env = { "GH_TOKEN": "api-only", "DOCKER_CONFIG": "/docker" }
  let manifest = b"{ \"schemaVersion\": 2 }\n"
  let digest = @sigstore.ArtifactDigest::of_bytes(manifest).to_string()
  let got = invoke(args, env~, files~, replies=[
    registry_challenge("https://ghcr.io/token"),
    ok({ "token": "registry-only" }),
    @testing.Canned::bytes(200, body=manifest),
    ok({ "attestations": [{ "bundle": { "mediaType": "example" } }] }),
  ])
  assert_eq(got.code, 0, msg=got.stderr)
  let requests = got.requests.map(x => x.request)
  assert_eq(requests[0].url, "https://ghcr.io/v2/acme/tool/manifests/edge")
  assert_eq(requests[0].headers.get("Authorization"), None)
  assert_eq(requests[1].headers.get("Authorization"), Some("Basic dTpw"))
  assert_true(
    @http.percent_decode(requests[1].url).contains(
      "scope=repository:acme/tool:pull",
    ),
  )
  assert_false(requests[1].url.contains("push"))
  assert_eq(
    requests[2].headers.get("Authorization"),
    Some("Bearer registry-only"),
  )
  assert_eq(
    requests[3].url,
    "https://api.github.com/repos/acme/tool/attestations/" +
    digest +
    "?per_page=30",
  )
  assert_eq(requests[3].headers.get("Authorization"), Some("Bearer api-only"))
  for
    realm in [
      "https://ghcr.io.evil.test/token", "https://ghcr.io@evil.test/token", "http://ghcr.io/token",
    ] {
    let denied = invoke(args, env~, files~, replies=[registry_challenge(realm)])
    assert_eq(denied.code, 1)
    assert_eq(denied.requests.length(), 1)
    assert_false(denied.stderr.contains("dTpw"))
  }
}

///|
async test "OCI referrers require a matching subject, manifest digest and layer digest" {
  let args = argv(
    "attestation verify oci://ghcr.io/acme/tool -R acme/tool --bundle-from-oci --custom-trusted-root roots",
  )
  let files = {
    "roots": @utf8.encode(
      @json.parse(@sigstore.github_trusted_root_json()).stringify(),
    ),
  }
  let image = b"{}"
  let subject = @sigstore.ArtifactDigest::of_bytes(image).to_string()
  let blob = b"{\"wrong\":\"format\"}"
  let layer = @sigstore.ArtifactDigest::of_bytes(blob).to_string()
  let manifest = @utf8.encode(
    "{\"subject\":{\"digest\":\"\{subject}\"},\"layers\":[{\"digest\":\"\{layer}\"}]}",
  )
  let hash = @sigstore.ArtifactDigest::of_bytes(manifest).to_string()
  let index = ok({
    "manifests": [
      { "artifactType": "unrelated", "digest": "ignored" },
      {
        "artifactType": "application/vnd.dev.sigstore.bundle.v0.3+json",
        "digest": Json::string(hash),
      },
    ],
  })
  for
    (body, message) in [
      (blob, "no verified attestation"),
      (b"tampered", "digest mismatch"),
    ] {
    let got = invoke(args, files~, replies=[
      @testing.Canned::bytes(200, body=image),
      @testing.Canned::bytes(404),
      index,
      @testing.Canned::bytes(200, body=manifest),
      @testing.Canned::bytes(
        302,
        headers=@http.Headers::of([
          ("Location", "https://pkg-containers.githubusercontent.com/bundle"),
        ]),
      ),
      @testing.Canned::bytes(200, body~),
    ])
    assert_eq(got.code, 1)
    assert_true(got.stderr.contains(message), msg=got.stderr)
    assert_eq(got.requests.length(), 6)
    assert_true(got.requests[1].request.url.has_suffix("/referrers/" + subject))
    assert_true(
      got.requests[2].request.url.has_suffix(
        "/manifests/" + subject.replace_all(old=":", new="-"),
      ),
    )
    for request in got.requests {
      assert_false(request.request.headers.contains("Authorization"))
    }
  }
  let mismatch = invoke(args, files~, replies=[
    @testing.Canned::bytes(200, body=b"other image"),
    index,
    @testing.Canned::bytes(200, body=manifest),
  ])
  assert_eq(mismatch.code, 1)
  assert_true(mismatch.stderr.contains("invalid OCI attestation manifest"))
  assert_eq(mismatch.requests.length(), 3)
  let pinned = invoke(
    [
      "attestation",
      "verify",
      "oci://ghcr.io/acme/tool@" + subject,
      "-R",
      "acme/tool",
      "--bundle-from-oci",
    ],
    replies=[@testing.Canned::bytes(200, body=b"changed")],
  )
  assert_true(pinned.stderr.contains("digest mismatch"))
  assert_eq(pinned.requests.length(), 1)
}
