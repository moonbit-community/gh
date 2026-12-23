///|
/// Only top-level Sigstore metadata is needed. Keep the signed tree in
/// MoonTUF's integer-preserving, duplicate-key-rejecting representation.
priv struct Envelope {
  signed : @wire.Value
  signatures : Array[@wire.Value]
  version : Int32
  expires : Int64
}

///|
fn field(value : @wire.Value, name : String) -> @wire.Value raise {
  value.field(name).unwrap_or_error(Failure("missing TUF field " + name))
}

///|
fn number(value : @wire.Value, name : String) -> Int32 raise {
  guard field(value, name) is Integer(text) && text =~ re"^[1-9][0-9]*$" else {
    raise Failure("invalid TUF " + name)
  }
  @string.parse_int(text)
}

///|
fn envelope(bytes : Bytes, role : String) -> Envelope raise {
  guard @wire.parse(bytes) is Ok(value) &&
    value.field("signed") is Some(signed) &&
    signed.field("_type") is Some(Text(kind)) &&
    kind == role &&
    signed.field("spec_version") is Some(Text(spec)) &&
    spec.has_prefix("1.") &&
    signed.field("expires") is Some(Text(expiry)) &&
    expiry.has_suffix("Z") &&
    @date.parse(expiry).epoch() is Some(expires) &&
    value.field("signatures") is Some(List(signatures)) else {
    raise Failure("invalid TUF " + role + " metadata")
  }
  { signed, signatures, expires, version: number(signed, "version"), }
}

///|
fn Envelope::check_expiry(self : Envelope, now : Int64) -> Unit raise {
  guard self.expires > now else {
    raise Failure("expired or invalid TUF metadata")
  }
}

///|
fn valid_signature(
  key : @wire.Value,
  message : Bytes,
  signature : String,
) -> Bool raise {
  guard key.field("keytype") is Some(Text("ecdsa")) &&
    key.field("scheme") is Some(Text("ecdsa-sha2-nistp256")) &&
    field(key, "keyval").field("public") is Some(Text(pem)) &&
    @x509.pems(pem, label="PUBLIC KEY") is [der] else {
    return false
  }
  let spki = @x509.Spki::read(der)
  ignore(spki.p256())
  @x509.signature_ok(
    message,
    alg="1.2.840.10045.4.3.2",
    params=None,
    sig={ bytes: @hex.decode(signature), unused: 0, },
    key=spki,
  )
}

///|
fn Envelope::verify(
  self : Envelope,
  root : Envelope,
  role : String,
) -> Unit raise {
  let keys = field(root.signed, "keys")
  let rule = field(field(root.signed, "roles"), role)
  let threshold = number(rule, "threshold")
  guard rule.field("keyids") is Some(List(ids)) else {
    raise Failure("invalid TUF role")
  }
  let message = @wire.canonical(self.signed)
  let valid = []
  for signature in self.signatures {
    if signature.field("keyid") is Some(Text(id)) &&
      !valid.contains(id) &&
      ids.any(k => k is Text(v) && v == id) &&
      keys.field(id) is Some(key) &&
      signature.field("sig") is Some(Text(sig)) &&
      (valid_signature(key, message, sig) catch { _ => false }) {
      valid.push(id)
      if valid.length() >= threshold {
        return
      }
    }
  }
  raise Failure("TUF " + role + " signature threshold not met")
}

///|
fn digest(data : Bytes) -> String {
  @hex.encode(@sha2.hash(data))
}

///|
fn check_file(data : Bytes, descriptor : @wire.Value) -> Unit raise {
  if descriptor.field("length") is Some(_) &&
    data.length() != number(descriptor, "length") {
    raise Failure("TUF length mismatch")
  }
  if descriptor.field("hashes") is Some(hashes) {
    guard hashes.field("sha256") is Some(Text(hash)) && hash == digest(data) else {
      raise Failure("TUF SHA-256 mismatch")
    }
  }
}
