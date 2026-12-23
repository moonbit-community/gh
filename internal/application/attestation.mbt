///|
async fn Context::attestations(self : Context, action : String) -> Unit {
  let args = self.args
  let io = self.app.io
  if action == "trusted-root" {
    let mirrors = if args.value("tuf-url") is Some(url) &&
      args.value("tuf-root") is Some(file) {
      [(url.trim_end(chars="/").to_owned(), Some((io.read)(file)))]
    } else {
      [(@trust.PUBLIC, None), (@trust.GITHUB, None)]
    }
    for (url, anchor) in mirrors {
      let raw = @trust.trusted_root(
        self.client,
        self.app.cache,
        url,
        anchor?,
        refresh=true,
      )
      if args.flag("verify-only") {
        io.print("Local TUF repository for \{url} updated and verified\n")
      } else {
        io.print(@json.parse(raw).stringify() + "\n")
      }
    }
    return
  }
  let algorithm = args.value("digest-alg").unwrap_or("sha256")
  guard algorithm is ("sha256" | "sha512") else {
    raise Diagnostic(
      "invalid argument " +
      Json::string(algorithm).stringify() +
      " for \"-d, --digest-alg\" flag: valid values are {sha256|sha512}",
    )
  }
  if action == "verify" && args.value("limit") is Some(value) {
    let limit = @string.parse_int(value)
    guard limit >= 1 && limit <= 1000 else {
      raise Diagnostic("limit \{limit} not allowed, must be between 1 and 1000")
    }
  }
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
  let file = args.required("file")
  let from_registry = args.flag("bundle-from-oci")
  if from_registry && !file.has_prefix("oci://") {
    raise Diagnostic(
      "bundle-from-oci flag can only be used with OCI artifact paths",
    )
  }
  if from_registry && args.value("bundle") is Some(_) {
    raise Diagnostic(
      "bundle-from-oci flag cannot be used with bundle-path flag",
    )
  }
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
  let (digest, evidence, location) = if file.strip_prefix("oci://")
    is Some(image) {
    let (digest, evidence) = self.client.oci_artifact(
      image.to_owned(),
      bundles=from_registry,
      credentials=host => self.app.registry_auth(host),
    )
    (digest.to_string(), evidence, file)
  } else {
    let path = if file.has_prefix("file://") {
      let path = @http.percent_decode(@http.Url::parse(file).path)
      if @async.platform is Windows {
        path.trim_start(chars="/").to_owned().replace_all(old="/", new="\\")
      } else {
        path
      }
    } else {
      file
    }
    if algorithm == "sha512" && action == "verify" {
      raise Failure("the Sigstore verifier requires SHA-256")
    }
    let data = (io.read)(path)
    let hash = if algorithm == "sha512" {
      "sha512:" + @hex.encode(@sha2.hash(data, kind=Sha512))
    } else {
      @sigstore.ArtifactDigest::of_bytes(data).to_string()
    }
    (hash, [], "file://" + path)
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
  } else if from_registry {
    guard !evidence.is_empty() else {
      raise Diagnostic(
        "no attestations found in the OCI registry. Retry the command without the --bundle-from-oci flag to check GitHub for the attestation",
      )
    }
    for bundle in evidence {
      bundles.push((bundle, "", ""))
    }
  } else {
    let mut req = @http.Request::get(source + "/attestations/" + digest)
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
  if bundles.is_empty() && action == "download" {
    return io.print("No attestations found for \{clean(file)}\n")
  }
  guard !bundles.is_empty() else { raise Failure("no attestations found") }
  if action == "download" {
    let name = digest.replace_all(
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
  let digest = @sigstore.ArtifactDigest::parse(digest)
  let roots = []
  let logs : Map[String, String] = Map([])
  fn add_root(raw : StringView) -> Unit raise {
    roots.push(@sigstore.TrustedRoot::parse(raw))
    let root = @json.parse(raw)
    if args.flag("no-public-good") &&
      args.value("custom-trusted-root") is Some(_) &&
      contains_public_good(root) {
      raise Diagnostic(
        "error creating Sigstore verifier: error creating custom verifiers: detected public good instance but requested verification without public good instance",
      )
    }
    if root is { "tlogs": Array(items), .. } {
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
    add_root(@trust.trusted_root(self.client, self.app.cache, @trust.GITHUB))
    if !args.flag("no-public-good") {
      add_root(@trust.trusted_root(self.client, self.app.cache, @trust.PUBLIC))
    }
  }
  guard !roots.is_empty() else { raise Failure("empty trusted root") }
  let trust = @sigstore.TrustedRoot::combine(roots)
  let verified = []
  let predicate = args
    .value("predicate-type")
    .unwrap_or("https://slsa.dev/provenance/v1")
  let report = args.value("format") is None && (io.terminal)(2)
  let details = StringBuilder()
  if report {
    let n = bundles.length()
    let loaded = if args.value("bundle") is Some(path) {
      "\{n} attestations from " + clean(path)
    } else {
      (if n == 1 { "1 attestation" } else { "\{n} attestations" }) +
      (if from_registry { " from OCI registry" } else { " from GitHub API" })
    }
    (io.stderr)(
      "Loaded digest \{digest} for \{clean(location)}\nLoaded \{loaded}\n" +
      policy_report(args, source, predicate),
    )
  }
  let mut mismatched = 0
  let mut rejection = None
  for (bundle, url, initiator) in bundles {
    // Classify unrelated predicates for diagnostics only. An unverified
    // statement can never satisfy a policy.
    if bundle is { "mediaType": String(_), .. } {
      if @ops.field(bundle, "verificationMaterial") is Null {
        rejection = Some(
          "\nError: invalid bundle: validation error: missing verification material",
        )
        continue
      }
      if @ops.field(bundle, "dsseEnvelope") is Null &&
        @ops.field(bundle, "messageSignature") is Null {
        rejection = Some(
          "\nError: invalid bundle: validation error: missing bundle content",
        )
        continue
      }
    }
    let statement = bundle_statement(bundle) catch { _ => Json::null() }
    if bundle is { "dsseEnvelope": Object(_), .. } &&
      @ops.text(statement, "predicateType") != predicate {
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
    if report {
      details.write_string(attestation_detail(result, verified.length() + 1))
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
            "bundle": bundle_output(bundle),
            "bundle_url": Json::string(url),
            "initiator": Json::string(initiator),
          },
          "verificationResult": verification_output(
            args.value("cert-identity").unwrap_or(""),
            signer_pattern(args, source),
            cert,
            result,
            logs,
            local_zone,
          ),
        } : Json),
    )
  }
  if verified.is_empty() && report {
    let stage = if rejection is Some(msg) && msg.has_prefix("\nError: expected") {
      "Policy"
    } else {
      "Sigstore"
    }
    (io.stderr)("✗ " + stage + " verification failed\n")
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
  } else if report {
    let count = if verified.length() == 1 {
      "1 attestation"
    } else {
      "\{verified.length()} attestations"
    }
    (io.stderr)(
      "✓ Verification succeeded!\n\nThe following \{count} matched the policy criteria\n\n" +
      details.to_string(),
    )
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
    Rejected(
      Invalid(Policy([IssuerMismatch(expected~, actual=Some(actual)), ..])),
    ) =>
      raise Diagnostic(
        "\nError: expected Issuer to be \{expected}, got \{actual}",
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
      let field = if key == "source-digest" {
        "SourceRepositoryDigest"
      } else {
        "BuildSignerDigest"
      }
      let got = value.unwrap_or("")
      raise Diagnostic("\nError: expected \{field} to be \{want}, got \{got}")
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

///|
/// Only read inline Docker credentials for the requested registry. Never
/// invoke user-configured helpers from a registry authentication challenge.
async fn Application::registry_auth(
  self : Application,
  host : String,
) -> String? {
  let dir = if (self.io.env)("DOCKER_CONFIG") is Some(path) && !path.is_empty() {
    path
  } else if (self.io.env)("HOME") is Some(home) && !home.is_empty() {
    home + "/.docker"
  } else {
    return None
  }
  let path = dir + "/config.json"
  if !(self.io.exists)(path) {
    return None
  }
  guard @json.parse(@utf8.decode((self.io.read)(path)))
    is { "auths": Object(auths), .. } else {
    return None
  }
  let names = if host == "registry-1.docker.io" {
    ["https://index.docker.io/v1/", host, "docker.io"]
  } else {
    [host, "https://" + host]
  }
  for name in names {
    if auths.get(name) is Some({ "auth": String(encoded), .. }) &&
      !encoded.is_empty() {
      guard encoded =~ re"^[a-zA-Z0-9+/]+=*$" &&
        (@utf8.decode(@base64.decode(encoded)).contains(":") catch {
          _ => false
        }) else {
        raise Failure("invalid Docker registry credential")
      }
      return Some(encoded)
    }
  }
  None
}
