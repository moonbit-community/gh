///|
fn signer_prefix(args : @cli.Arguments, source : String) -> String {
  let slug = args
    .value("signer-repo")
    .unwrap_or(source.after("/").unwrap_or("").to_owned())
  "https://github.com/" + slug + "/"
}

///|
fn quote_pattern(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    if c
      is ('\\'
      | '.'
      | '+'
      | '*'
      | '?'
      | '('
      | ')'
      | '|'
      | '['
      | ']'
      | '{'
      | '}'
      | '^'
      | '$') {
      out.write_char('\\')
    }
    out.write_char(c)
  }
  out.to_string()
}

///|
fn signer_pattern(args : @cli.Arguments, source : String) -> String {
  if args.value("cert-identity") is Some(_) {
    return ""
  }
  if args.value("cert-identity-regex") is Some(pattern) {
    return pattern
  }
  if args.value("signer-workflow") is Some(workflow) {
    let uri = if workflow.has_prefix("https://") {
      workflow
    } else {
      "https://github.com/" + workflow
    }
    let suffix = if uri =~ re"@(refs/.*|[0-9a-fA-F]+)$" {
      "$"
    } else {
      "(@(refs/.*|[0-9a-fA-F]+))?$"
    }
    return "^" + quote_pattern(uri) + suffix
  }
  "(?i)^" + quote_pattern(signer_prefix(args, source))
}

///|
fn certificate_tbs(bundle : Json) -> Array[@asn1.Tlv] raise {
  let material = @ops.field(bundle, "verificationMaterial")
  let der = match material {
    { "certificate": { "rawBytes": String(raw), .. }, .. } => raw
    {
      "x509CertificateChain": {
        "certificates": [{ "rawBytes": String(raw), .. }, ..],
        ..
      },
      ..
    } => raw
    _ => raise Failure("missing signing certificate")
  }
  certificate_fields(der)
}

///|
fn certificate_fields(der : String) -> Array[@asn1.Tlv] raise {
  guard @asn1.only(@base64.decode(der)).items() is [tbs, ..] else {
    raise Failure("invalid certificate")
  }
  tbs.items()
}

///|
/// The certificate parser is only a source of display metadata and a
/// candidate URI to pin. Sigstore verifies the actual certificate and URI.
priv struct SigningCertificate {
  issuer : String
  uri : String?
  fields : Map[String, String]
}

///|
fn issuer_name(issuer : @asn1.Tlv) -> (String, Array[String]) raise {
  let mut org = ""
  let dn = []
  for set in issuer.items() {
    for attr in set.items() {
      guard attr.items() is [oid, raw] else { continue }
      let key = match oid.oid() {
        "2.5.4.3" => "CN"
        "2.5.4.10" => "O"
        "2.5.4.11" => "OU"
        "2.5.4.6" => "C"
        _ => continue
      }
      if key == "O" {
        org = raw.text()
      }
      dn.push(
        key +
        "=" +
        raw
        .text()
        .replace_all(old="\\", new="\\\\")
        .replace_all(old=",", new="\\,"),
      )
    }
  }
  dn.rev_in_place()
  (org, dn)
}

///|
fn contains_public_good(root : Json) -> Bool raise {
  guard root is { "certificateAuthorities": Array(authorities), .. } else {
    return false
  }
  for authority in authorities {
    guard authority
      is {
        "certChain": {
          "certificates": [{ "rawBytes": String(der), .. }, ..],
          ..
        },
        ..
      } &&
      certificate_fields(der) is [_, _, _, issuer, ..] else {
      raise Failure("invalid certificate authority")
    }
    if issuer_name(issuer).0 == "sigstore.dev" {
      return true
    }
  }
  false
}

///|
fn signing_certificate(bundle : Json) -> SigningCertificate raise {
  guard certificate_tbs(bundle) is [_, _, _, issuer, .. rest] else {
    raise Failure("missing issuer")
  }
  let (org, dn) = issuer_name(issuer)
  let mut uri = None
  let fields : Map[String, String] = Map([])
  if !dn.is_empty() {
    fields["certificateIssuer"] = dn.join(",")
  }
  for wrapper in rest {
    if wrapper.tag != 0xa3 {
      continue
    }
    for extension in @asn1.only(wrapper.value).items() {
      guard extension.items() is [oid, .., raw] else { continue }
      let key = match oid.oid() {
        "2.5.29.17" => {
          for name in @asn1.only(raw.octets()).items() {
            if name.tag == 0x86 {
              uri = Some(@asn1.ascii(name.value))
              break
            }
          }
          continue
        }
        "1.3.6.1.4.1.57264.1.2" => "githubWorkflowTrigger"
        "1.3.6.1.4.1.57264.1.3" => "githubWorkflowSHA"
        "1.3.6.1.4.1.57264.1.4" => "githubWorkflowName"
        "1.3.6.1.4.1.57264.1.5" => "githubWorkflowRepository"
        "1.3.6.1.4.1.57264.1.6" => "githubWorkflowRef"
        _ => continue
      }
      fields[key] = @utf8.decode(raw.octets())
    }
  }
  { issuer: org, uri, fields, }
}

///|
fn verification_output(
  san : String,
  pattern : String,
  cert : SigningCertificate,
  verified : @sigstore.VerifiedBundle,
  logs : Map[String, String],
  local_zone : @zone.Tz?,
) -> Json raise {
  let c = verified.claims
  let fields = Map([])
  for
    (key, value) in [
      ("certificateIssuer", cert.fields.get("certificateIssuer")),
      ("subjectAlternativeName", c.subject_names.get(0)),
      ("issuer", c.issuer),
      ("githubWorkflowTrigger", cert.fields.get("githubWorkflowTrigger")),
      ("githubWorkflowSHA", cert.fields.get("githubWorkflowSHA")),
      ("githubWorkflowName", cert.fields.get("githubWorkflowName")),
      ("githubWorkflowRepository", cert.fields.get("githubWorkflowRepository")),
      ("githubWorkflowRef", cert.fields.get("githubWorkflowRef")),
      ("buildSignerURI", c.build_signer_uri),
      ("buildSignerDigest", c.build_signer_digest),
      ("runnerEnvironment", c.runner_environment),
      ("sourceRepositoryURI", c.source_repository_uri),
      ("sourceRepositoryDigest", c.source_repository_digest),
      ("sourceRepositoryRef", c.source_repository_ref),
      ("sourceRepositoryIdentifier", c.source_repository_identifier),
      ("sourceRepositoryOwnerURI", c.source_repository_owner_uri),
      ("sourceRepositoryOwnerIdentifier", c.source_repository_owner_identifier),
      ("buildConfigURI", c.build_config_uri),
      ("buildConfigDigest", c.build_config_digest),
      ("buildTrigger", c.build_trigger),
      ("runInvocationURI", c.run_invocation_uri),
      ("sourceRepositoryVisibilityAtSigning", c.source_repository_visibility),
    ] {
    if value is Some(text) {
      fields[key] = Json::string(text)
    }
  }
  let times : Array[Json] = []
  for t in verified.times {
    let (kind, uri) = match t.source {
      Authority(uri~) => ("TimestampAuthority", uri)
      Log(log_id~, ..) =>
        ("Tlog", logs.get(@base64.encode(log_id)).unwrap_or(""))
    }
    let epoch = t.time.unix_seconds()
    let time = if t.source is Log(..) &&
      local_zone is Some(zone) &&
      zone.offset(epoch) != 0 {
      zone.moment(epoch).strftime("%Y-%m-%dT%H:%M:%S%:z")
    } else {
      @date.Moment::of_epoch(epoch).strftime("%Y-%m-%dT%H:%M:%SZ")
    }
    times.push({
      "type": Json::string(kind),
      "uri": Json::string(uri),
      "timestamp": Json::string(time),
    })
  }
  let statement = @json.parse(@utf8.decode(verified.statement.unwrap().payload))
  if statement is Object(fields) && fields.get("predicate") is Some(value) {
    fields["predicate"] = ordered_predicate(value)
  }
  {
    "mediaType": "application/vnd.dev.sigstore.verificationresult+json;version=0.1",
    "signature": { "certificate": Json::object(fields) },
    "verifiedTimestamps": Json::array(times),
    "verifiedIdentity": {
      "subjectAlternativeName": {
        "subjectAlternativeName": Json::string(san),
        "regexp": Json::string(pattern),
      },
      "issuer": { "issuer": "", "regexp": ".*" },
    },
    "statement": statement,
  }
}

///|
fn dotted_rows(rows : Array[(String, String)]) -> String {
  let width = rows.fold(init=0, fn(n, row) { n.max(row.0.length()) })
  rows
  .map(row => {
    row.0 + ":" + ".".repeat(width - row.0.length()) + " " + clean(row.1) + "\n"
  })
  .join("")
}

///|
fn policy_report(
  args : @cli.Arguments,
  source : String,
  predicate : String,
) -> String {
  let slug = source.after("/").unwrap_or("")
  let owner = slug.before("/").unwrap_or(slug).to_owned()
  let rows = [
    ("- Predicate type must match", predicate),
    ("- Source Repository Owner URI must match", "https://github.com/" + owner),
  ]
  if source.has_prefix("repos/") {
    rows.push(
      (
        "- Source Repository URI must match",
        "https://github.com/" + slug.to_owned(),
      ),
    )
  }
  for
    (flag, label) in [
      ("signer-digest", "- Build signer digest must match"),
      ("source-digest", "- Source repo digest digest must match"),
      ("source-ref", "- Source repo ref must match"),
    ] {
    if args.value(flag) is Some(value) {
      rows.push((label, value))
    }
  }
  if args.value("cert-identity") is Some(identity) {
    rows.push(("- Subject Alternative Name must match", identity))
  } else {
    rows.push(
      (
        "- Subject Alternative Name must match regex",
        signer_pattern(args, source),
      ),
    )
  }
  rows.push(
    (
      "- OIDC Issuer must match",
      args
      .value("cert-oidc-issuer")
      .unwrap_or(@sigstore.Issuer::github_actions().to_string()),
    ),
  )
  if args.flag("deny-self-hosted-runners") {
    rows.push(
      ("- Action workflow Runner Environment must match ", "github-hosted"),
    )
  }
  "\nThe following policy criteria will be enforced:\n" +
  dotted_rows(rows) +
  "\n"
}

///|
fn workflow_detail(uri : String?) -> (String, String) {
  guard uri is Some(url) &&
    url.strip_prefix("https://github.com/") is Some(path) &&
    path.split_once("/.github/workflows/") is Some((repo, file)) else {
    return ("", uri.unwrap_or(""))
  }
  (repo.to_owned(), ".github/workflows/" + file.to_owned())
}

///|
fn attestation_detail(
  verified : @sigstore.VerifiedBundle,
  number : Int32,
) -> String {
  let (build, workflow) = workflow_detail(verified.claims.build_config_uri)
  let (signer, signed_by) = workflow_detail(verified.claims.build_signer_uri)
  "- Attestation #\{number}\n" +
  dotted_rows([
    ("  - Build repo", build),
    ("  - Build workflow", workflow),
    ("  - Signer repo", signer),
    ("  - Signer workflow", signed_by),
  ]) +
  "\n"
}

///|
/// The protobuf JSON encoder omits empty scalar and repeated fields. Only
/// normalize the output envelope after checking the original evidence.
fn bundle_output(bundle : Json) -> Json {
  if @ops.field(bundle, "dsseEnvelope")
    is { "signatures": Array(signatures), .. } {
    for entry in signatures {
      if entry is Object(fields) && fields.get("keyid") is Some(String("")) {
        fields.remove("keyid")
      }
    }
  }
  let material = @ops.field(bundle, "verificationMaterial")
  if @ops.field(material, "timestampVerificationData") is Object(fields) &&
    fields.get("rfc3161Timestamps") is Some(Array([])) {
    fields.remove("rfc3161Timestamps")
  }
  bundle
}

///|
/// The in-toto predicate is a protobuf Struct. Its map keys are serialized
/// in lexical order, including maps nested inside arrays.
fn ordered_predicate(value : Json) -> Json {
  match value {
    Object(fields) => {
      let keys = fields.keys().collect()
      keys.sort_by(String::lexical_compare)
      let ordered = Map([])
      for k in keys {
        ordered[k] = ordered_predicate(fields[k])
      }
      Json::object(ordered)
    }
    Array(items) => Json::array(items.map(ordered_predicate))
    _ => value
  }
}
