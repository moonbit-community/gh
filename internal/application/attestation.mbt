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
  let bundles : Array[(Json, String, String)] = []
  if args.value("bundle") is Some(path) {
    let content = @utf8.decode((io.read)(path))
    if path.has_suffix(".json") {
      bundles.push((@json.parse(content), "", ""))
    } else {
      for raw in content.split("\n") {
        if !raw.trim().is_empty() {
          bundles.push((@json.parse(raw), "", ""))
        }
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
      bundles.push(
        (
          @ops.attestation_bundle(self.client, item),
          @ops.text(item, "bundle_url"),
          @ops.text(item, "initiator"),
        ),
      )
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
    let text = bundles.map(b => b.0.stringify() + "\n").join("")
    (io.write)(name, @utf8.encode(text), false)
    return io.print(
      "Wrote attestations to file \{name}.\nAny previous content has been overwritten\n\nThe trusted metadata is now available at \{name}\n",
    )
  }
  guard args.value("format") is (None | Some("json")) else {
    raise Failure("expected --format json")
  }
  let roots = []
  let logs : Map[String, String] = Map([])
  fn add_root(raw : StringView) -> Unit raise {
    roots.push(@sigstore.TrustedRoot::parse(raw))
    if @json.parse(raw) is { "tlogs": Array(items), .. } {
      for item in items {
        if item
          is {
            "baseUrl": String(url),
            "logId": { "keyId": String(key), .. },
            ..
          } {
          logs[key] = url
        }
      }
    }
  }
  if args.value("custom-trusted-root") is Some(path) {
    for line in @utf8.decode((io.read)(path)).split("\n") {
      if !line.trim().is_empty() {
        add_root(line)
      }
    }
  } else {
    add_root(@sigstore.github_trusted_root_json())
    if !args.flag("no-public-good") {
      add_root(@sigstore.public_good_trusted_root_json())
    }
  }
  guard !roots.is_empty() else { raise Failure("empty trusted root") }
  let trust = @sigstore.TrustedRoot::combine(roots)
  let signers = [
    "cert-identity", "cert-identity-regex", "signer-repo", "signer-workflow",
  ].filter(key => args.value(key) is Some(_))
  guard signers.length() <= 1 else {
    raise Diagnostic(
      "if any flags in the group [cert-identity cert-identity-regex signer-repo signer-workflow] are set none of the others can be; [" +
      signers.join(" ") +
      "] were all set",
    )
  }
  let verified = []
  let predicate = args
    .value("predicate-type")
    .unwrap_or("https://slsa.dev/provenance/v1")
  let mut mismatched = 0
  let mut rejection = None
  for (bundle, url, initiator) in bundles {
    // Classify unrelated predicates for diagnostics only. An unverified
    // statement can never satisfy a policy.
    if (bundle_statement(bundle) catch { _ => Json::null() })
      is { "predicateType": String(got), .. } &&
      got != predicate {
      mismatched += 1
      continue
    }
    let cert = signing_certificate(bundle) catch { _ => continue }
    let result = verify_artifact(
      args, bundle, source, digest, trust, predicate, cert,
    ) catch {
      Diagnostic(reason) => {
        rejection = Some(reason)
        continue
      }
      _ => {
        if cert.issuer is ("sigstore.dev" | "GitHub, Inc.") {
          rejection = Some("\nError: verifying with issuer \"\{cert.issuer}\"")
        }
        continue
      }
    }
    let local_zone = if result.times.any(t => t.source is Log(..)) {
      let tz = (io.env)("TZ").unwrap_or("")
      let path = if tz.is_empty() {
        "/etc/localtime"
      } else if tz =~ re"^[a-zA-Z0-9_+\-/]+$" && !tz.has_prefix("/") {
        "/usr/share/zoneinfo/" + tz
      } else {
        ""
      }
      if path.is_empty() {
        None
      } else {
        Some(@zone.Tz::parse((io.read)(path))) catch {
          _ => None
        }
      }
    } else {
      None
    }
    verified.push(
      (
        {
          "attestation": {
            "bundle": bundle,
            "bundle_url": Json::string(url),
            "initiator": Json::string(initiator),
          },
          "verificationResult": verification_output(
            args, source, cert, result, logs, local_zone,
          ),
        } : Json),
    )
  }
  if mismatched == bundles.length() {
    raise Diagnostic(
      "\nError: no attestations found with predicate type: " + predicate,
    )
  }
  guard !verified.is_empty() else {
    if rejection is Some(reason) {
      raise Diagnostic(reason)
    }
    raise Failure("no verified attestation matched the requested policy")
  }
  if args.value("format") == Some("json") {
    self.app.json(Json::array(verified), output_filter(args))
  } else if (io.terminal)(2) {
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
  predicate : String,
  cert : SigningCertificate,
) -> @sigstore.VerifiedBundle raise {
  let issuer = args
    .value("cert-oidc-issuer")
    .map(s => @sigstore.Issuer::parse(s))
    .unwrap_or(@sigstore.Issuer::github_actions())
  let mut policy = if args.value("cert-identity") is Some(identity) {
    @sigstore.Policy::subject_name(
      @sigstore.SubjectName::parse(identity),
      issuer~,
    )
  } else if args.value("signer-repo") is Some(_) ||
    args.value("cert-identity-regex") is Some(_) {
    // A reusable workflow may have a different signer from its source.
    // Pin the candidate SAN for Sigstore and check the requested signer
    // against verified claims below.
    let candidate = cert.uri.unwrap_or_error(Failure("missing signer URI"))
    @sigstore.Policy::subject_name(
      @sigstore.SubjectName::parse(candidate),
      issuer~,
    )
  } else {
    let workflow = if args.value("signer-workflow") is Some(w) {
      w
    } else {
      guard bundle_statement(bundle)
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
  policy = policy.predicate_type(@sigstore.PredicateType::parse(predicate))
  let signed = @sigstore.Bundle::parse(bundle.stringify())
  let now = @sigstore.Instant::from_unix_seconds(
    @env.now().reinterpret_as_int64() / 1000L,
  )
  let result = match @sigstore.verify(signed, digest, roots, policy, now~) {
    Verified(result) if result.statement is Some(_) => result
    Rejected(
      Invalid(
        Policy(
          [ClaimMismatch(claim=SourceRef, expected~, actual=Some(actual)), ..],
        ),
      ),
    ) =>
      raise Diagnostic(
        "\nError: expected SourceRepositoryRef to be \{expected}, got \{actual}",
      )
    Rejected(err) => raise Failure(err.message())
    _ => raise Failure("missing verified statement")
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
  if args.value("cert-identity-regex") is Some(pattern) {
    let regex = @regexp.compile(pattern)
    guard c.subject_names.any(s => regex.match_(s) is Some(_)) else {
      raise Failure("certificate identity mismatch")
    }
  }
  if ["cert-identity", "cert-identity-regex", "signer-workflow"].all(key => {
      args.value(key) is None
    }) {
    let prefix = signer_prefix(args, source).to_lower()
    guard c.subject_names.any(name => name.to_lower().has_prefix(prefix)) else {
      raise Failure("signer mismatch")
    }
  }
  result
}

///|
fn bundle_statement(bundle : Json) -> Json raise {
  let payload = @ops.text(@ops.field(bundle, "dsseEnvelope"), "payload")
  @json.parse(@utf8.decode(@base64.decode(payload)))
}
