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
  fields : Map[String, Json]
}

///|
fn signing_certificate(bundle : Json) -> SigningCertificate raise {
  guard certificate_tbs(bundle) is [_, _, _, issuer, .. rest] else {
    raise Failure("missing issuer")
  }
  let mut org = ""
  let mut uri = None
  let fields : Map[String, Json] = Map([])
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
  if !dn.is_empty() {
    fields["certificateIssuer"] = Json::string(dn.join(","))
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
      fields[key] = Json::string(@utf8.decode(raw.octets()))
    }
  }
  { issuer: org, uri, fields, }
}

///|
fn verification_output(
  args : @cli.Arguments,
  source : String,
  cert : SigningCertificate,
  verified : @sigstore.VerifiedBundle,
  logs : Map[String, String],
  local_zone : @zone.Tz?,
) -> Json raise {
  let c = verified.claims
  let fields = cert.fields
  for
    (key, value) in [
      ("subjectAlternativeName", c.subject_names.get(0)),
      ("issuer", c.issuer),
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
  let san = args.value("cert-identity").unwrap_or("")
  {
    "mediaType": "application/vnd.dev.sigstore.verificationresult+json;version=0.1",
    "statement": @json.parse(@utf8.decode(verified.statement.unwrap().payload)),
    "signature": { "certificate": Json::object(fields) },
    "verifiedTimestamps": Json::array(times),
    "verifiedIdentity": {
      "subjectAlternativeName": {
        "subjectAlternativeName": Json::string(san),
        "regexp": Json::string(signer_pattern(args, source)),
      },
      "issuer": { "issuer": "", "regexp": ".*" },
    },
  }
}
