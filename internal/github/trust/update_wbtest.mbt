///|
fn sign(key : @ecdsa.PrivateKey, signed : Json) -> Bytes raise {
  guard @wire.parse(@utf8.encode(signed.stringify())) is Ok(value) else {
    fail("invalid test metadata")
  }
  let sig = @x509.signature_value(Ec(key), @wire.canonical(value))
  let data : Json = {
    "signed": signed,
    "signatures": [{ "keyid": "a", "sig": Json::string(@hex.encode(sig)) }],
  }
  @utf8.encode(data.stringify())
}

///|
fn test_root(key : @ecdsa.PrivateKey, version : Int32) -> Bytes raise {
  let public = @x509.pem_wrap(
    @x509.Spki::encode(Ec(key.public())),
    label="PUBLIC KEY",
  )
  let role : Json = { "threshold": 1, "keyids": ["a"] }
  sign(key, {
    "_type": "root",
    "spec_version": "1.0",
    "expires": "2099-01-01T00:00:00Z",
    "version": Json(version),
    "consistent_snapshot": true,
    "keys": {
      "a": {
        "scheme": "ecdsa-sha2-nistp256",
        "keytype": "ecdsa",
        "keyval": { "public": Json::string(public) },
      },
    },
    "roles": {
      "root": role,
      "timestamp": role,
      "snapshot": role,
      "targets": role,
    },
  })
}

///|
async test "TUF checks the signed chain, cached evidence, rollback and target bytes" {
  let key = @ecdsa.PrivateKey::new(b"0123456789abcdef0123456789abcdef")
  let anchor = test_root(key, 1)
  let target = @utf8.encode(@sigstore.github_trusted_root_json())
  let snapshot = sign(key, {
    "_type": "snapshot",
    "spec_version": "1.0",
    "expires": "2099-01-01T00:00:00Z",
    "version": 3,
    "meta": { "targets.json": { "version": 2 } },
  })
  let targets = sign(key, {
    "_type": "targets",
    "spec_version": "1.0",
    "expires": "2099-01-01T00:00:00Z",
    "version": 2,
    "targets": {
      "trusted_root.json": {
        "length": Json(target.length()),
        "hashes": { "sha256": Json::string(digest(target)) },
      },
    },
  })
  let entries = Map([])
  let cache : @github.Cache = {
    get: k => entries.get(k),
    put: (k, v) => entries[k] = v,
    clear: () => entries.clear(),
  }
  let backend = @testing.BackendStub::new()
  let client = @github.Client("github.com", backend, token="api-only")
  let url = "https://mirror.example/test"
  fn serve(path : String, body : Bytes) -> Unit {
    ignore(
      backend.expect(
        r => r.url == url + "/" + path && !r.headers.contains("Authorization"),
        @testing.Canned::bytes(if body.is_empty() { 404 } else { 200 }, body~),
      ),
    )
  }
  fn start(version : Int32) -> Unit raise {
    serve("3.root.json", b"")
    serve(
      "timestamp.json",
      sign(key, {
        "_type": "timestamp",
        "spec_version": "1.0",
        "expires": "2099-01-01T00:00:00Z",
        "version": Json(version),
        "meta": { "snapshot.json": { "version": 3 } },
      }),
    )
  }
  serve("2.root.json", test_root(key, 2))
  start(4)
  serve("3.snapshot.json", snapshot)
  serve("2.targets.json", targets)
  serve("targets/" + digest(target) + ".trusted_root.json", target)
  assert_eq(trusted_root(client, cache, url, anchor~), @utf8.decode(target))
  assert_eq(trusted_root(client, cache, url, anchor~), @utf8.decode(target))
  start(3)
  let err = trusted_root(client, cache, url, anchor~, refresh=true) catch {
    Failure(msg) => msg
    e => raise e
  }
  assert_true(err.contains("rollback"))
  start(5)
  serve("3.snapshot.json", snapshot)
  serve("2.targets.json", targets)
  serve("targets/" + digest(target) + ".trusted_root.json", target + b"x")
  let err = trusted_root(client, cache, url, anchor~, refresh=true) catch {
    Failure(msg) => msg
    e => raise e
  }
  assert_true(err.contains("length mismatch"))
  start(5)
  serve("3.snapshot.json", snapshot)
  serve("2.targets.json", targets)
  serve(
    "targets/" + digest(target) + ".trusted_root.json",
    b"x" + target[1:].to_owned(),
  )
  let err = trusted_root(client, cache, url, anchor~, refresh=true) catch {
    Failure(msg) => msg
    e => raise e
  }
  assert_true(err.contains("SHA-256 mismatch"))
  assert_eq(trusted_root(client, cache, url, anchor~), @utf8.decode(target))
}

///|
test "TUF never accepts a self-authorized replacement root or an expired role" {
  let key = @ecdsa.PrivateKey::new(b"0123456789abcdef0123456789abcdef")
  let other = @ecdsa.PrivateKey::new(b"1123456789abcdef0123456789abcdef")
  let root = envelope(test_root(key, 1), "root")
  assert_true(
    (Some(advance(root, @utf8.decode(test_root(other, 2)))) catch { _ => None })
    is None,
  )
  assert_false(
    try {
      root.check_expiry(4102444800L)
      true
    } catch {
      _ => false
    },
  )
}
