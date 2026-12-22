///|
async fn Context::attestations(self : Context, action : String) -> Unit {
  let args = self.args
  let io = self.app.io
  if action == "trusted-root" {
    guard args.value("tuf-url") is None && args.value("tuf-root") is None else {
      raise Failure("custom TUF repositories are unavailable in this build")
    }
    for
      root in [
        @sigstore.public_good_trusted_root_json(),
        @sigstore.github_trusted_root_json(),
      ] {
      ignore(@sigstore.TrustedRoot::parse(root))
      if !args.flag("verify-only") {
        io.print(@json.parse(root).stringify() + "\n")
      }
    }
    return
  }
  guard args.value("digest-alg").unwrap_or("sha256") == "sha256" else {
    raise Failure("the Sigstore verifier requires SHA-256")
  }
  let file = args.required("file")
  guard !file.has_prefix("oci://") && !args.flag("bundle-from-oci") else {
    raise Failure("OCI registry attestations require a registry client")
  }
  let digest = @sigstore.ArtifactDigest::of_bytes((io.read)(file))
  guard args.value("owner") is None || args.value("repo") is None else {
    raise Failure("specify only one of --owner or --repo")
  }
  let source = if args.value("repo") is Some(slug) {
    let repo = @github.Repository::parse(slug, default_host=self.client.host)
    guard repo.host == self.client.host else {
      raise Failure("repository host mismatch")
    }
    "repos/" + repo.slug()
  } else if args.value("owner") is Some(owner) && owner =~ re"^[a-zA-Z0-9\-]+$" {
    "orgs/" + owner
  } else {
    raise Failure("specify --owner or --repo")
  }
  let bundles = []
  if args.value("bundle") is Some(path) {
    for raw in @utf8.decode((io.read)(path)).split("\n") {
      if !raw.trim().is_empty() {
        bundles.push(@json.parse(raw))
      }
    }
  } else {
    let mut req = @http.Request::get(
      source + "/attestations/" + digest.to_string(),
    )
    if args.value("predicate-type") is Some(predicate) {
      req = req.query("predicate_type", predicate)
    }
    let items = @ops.collect(
      self.client,
      req,
      args.limit(),
      envelope="attestations",
    )
    for item in items {
      bundles.push(@ops.attestation_bundle(self.client, item))
    }
  }
  guard !bundles.is_empty() else { raise Failure("no attestations found") }
  if action == "download" {
    let name = digest
      .to_string()
      .replace_all(
        old=":",
        new=if @async.platform is Windows { "-" } else { ":" },
      ) +
      ".jsonl"
    let text = bundles.map(b => b.stringify() + "\n").join("")
    (io.write)(name, @utf8.encode(text), false)
    return (io.stderr)(
      "Downloaded \{bundles.length()} attestation(s) to \{name}\n",
    )
  }
  guard args.value("format") is (None | Some("json")) else {
    raise Failure("expected --format json")
  }
  let roots = if args.value("custom-trusted-root") is Some(path) {
    let roots = []
    for line in @utf8.decode((io.read)(path)).split("\n") {
      if !line.trim().is_empty() {
        roots.push(@sigstore.TrustedRoot::parse(line))
      }
    }
    guard !roots.is_empty() else { raise Failure("empty trusted root") }
    @sigstore.TrustedRoot::combine(roots)
  } else if args.flag("no-public-good") {
    @sigstore.TrustedRoot::github()
  } else {
    @sigstore.TrustedRoot::github_attestations()
  }
  let verified = []
  for bundle in bundles {
    let statement = verify_artifact(args, bundle, source, digest, roots) catch {
      _ => continue
    }
    verified.push(
      (
        {
          "attestation": { "bundle": bundle },
          "verificationResult": { "statement": statement },
        } : Json),
    )
  }
  guard !verified.is_empty() else {
    raise Failure("no verified attestation matched the requested policy")
  }
  if args.value("format") == Some("json") {
    self.app.json(Json::array(verified), output_filter(args))
  } else {
    (io.stderr)("✓ Verification succeeded!\n")
  }
}

///|
/// The statement may suggest a workflow to check, but the caller's source
/// policy, verified certificate and local artifact digest must all match.
fn verify_artifact(
  args : @cli.Arguments,
  bundle : Json,
  source : String,
  digest : @sigstore.ArtifactDigest,
  roots : @sigstore.TrustedRoot,
) -> Json raise {
  let issuer = args
    .value("cert-oidc-issuer")
    .map(s => @sigstore.Issuer::parse(s))
    .unwrap_or(@sigstore.Issuer::github_actions())
  let mut policy = if args.value("cert-identity") is Some(identity) {
    @sigstore.Policy::subject_name(
      @sigstore.SubjectName::parse(identity),
      issuer~,
    )
  } else {
    let workflow = if args.value("signer-workflow") is Some(w) {
      w
    } else {
      let payload = @ops.text(@ops.field(bundle, "dsseEnvelope"), "payload")
      guard @json.parse(@utf8.decode(@base64.decode(payload)))
        is {
          "predicate": {
            "buildDefinition": {
              "externalParameters": {
                "workflow": {
                  "repository": String(repo),
                  "path": String(path),
                  ..
                },
                ..
              },
              ..
            },
            ..
          },
          ..
        } else {
        raise Failure("provide --signer-workflow")
      }
      repo + "/" + path
    }
    let name = workflow
      .strip_prefix("https://github.com/")
      .unwrap_or(workflow[:])
    guard name.split_once("/.github/workflows/") is Some((repo, path)) else {
      raise Failure("invalid workflow")
    }
    let (file, branch) = match path.split_once("@") {
      Some((file, branch)) =>
        (file, Some(@sigstore.GitRef::parse(branch.to_owned())))
      None => (path, None)
    }
    @sigstore.Policy::signer_workflow(
      @sigstore.GitHubRepository::parse(repo.to_owned()),
      @sigstore.WorkflowPath::parse(".github/workflows/" + file.to_owned()),
      git_ref?=branch,
      issuer~,
    )
  }
  if source.strip_prefix("repos/") is Some(slug) {
    policy = policy.source_repository(
      @sigstore.GitHubRepository::parse(slug.to_owned()),
    )
  } else {
    policy = policy.source_owner(
      @sigstore.GitHubOwner::parse(source[5:].to_owned()),
    )
  }
  if args.flag("deny-self-hosted-runners") {
    policy = policy.hosted_runners_only()
  }
  if args.value("source-ref") is Some(branch) {
    policy = policy.source_ref(@sigstore.GitRef::parse(branch))
  }
  policy = policy.predicate_type(
    @sigstore.PredicateType::parse(
      args.value("predicate-type").unwrap_or("https://slsa.dev/provenance/v1"),
    ),
  )
  let signed = @sigstore.Bundle::parse(bundle.stringify())
  let now = @sigstore.Instant::from_unix_seconds(
    @env.now().reinterpret_as_int64() / 1000L,
  )
  guard @sigstore.verify(signed, digest, roots, policy, now~)
    is Verified(result) &&
    result.statement is Some(statement) else {
    raise Failure("signature or policy mismatch")
  }
  let c = result.claims
  for
    (key, value) in [
      ("signer-digest", c.build_signer_digest),
      ("source-digest", c.source_repository_digest),
    ] {
    if args.value(key) is Some(want) && value != Some(want) {
      raise Failure("digest mismatch")
    }
  }
  if args.value("signer-repo") is Some(repo) {
    guard c.subject_names.any(s => {
      s.has_prefix("https://github.com/" + repo + "/.github/workflows/")
    }) else {
      raise Failure("signer mismatch")
    }
  }
  if args.value("signer-workflow") is Some(_) &&
    args.value("cert-identity") is Some(_) {
    raise Failure("conflicting signer restrictions")
  }
  if args.value("cert-identity-regex") is Some(pattern) {
    let regex = @regexp.compile(pattern)
    guard c.subject_names.any(s => regex.match_(s) is Some(_)) else {
      raise Failure("certificate identity mismatch")
    }
  }
  @json.parse(@utf8.decode(statement.payload))
}
