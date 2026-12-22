///|
fn store(
  files : Map[String, String],
  secrets : Map[String, String],
) -> @config.Store {
  {
    read: name => files.get(name),
    replace: (name, text) => files[name] = text,
    lookup: (host, user) => secrets.get(host + "/" + user),
    update: (host, user, token) => {
      match token {
        Some(s) => secrets[host + "/" + user] = s
        None => secrets.remove(host + "/" + user)
      }
    },
  }
}

///|
async test "account switch preserves both accounts and never serializes a keyring token" {
  let files : Map[String, String] = Map([])
  let secrets : Map[String, String] = Map([])
  let config = store(files, secrets)
  let host = "github.com"
  config.activate(host, "alice", "one-secret", plaintext=false)
  assert_false(files["hosts.yml"].contains("one-secret"))
  config.activate(host, "bob", "two-secret", plaintext=false)
  assert_eq(secrets.length(), 2)
  assert_false(secrets.contains(host + "/"))
  assert_true(config.credential(host, None) == Some(("two-secret", "keyring")))
  config.switch_user(host, "alice")
  assert_true(config.credential(host, None) == Some(("one-secret", "keyring")))
  config.logout(host, Some("bob"))
  assert_false(secrets.contains(host + "/bob"))
  assert_true(config.credential(host, Some("bob")) is None)
  config.logout(host, None)
  assert_true(secrets.is_empty())
  assert_true(config.credential(host, None) is None)
}

///|
async test "plaintext credentials belong to one user and switching only changes the active name" {
  let host = "example.org"
  let files = Map([])
  let config = store(files, Map([]))
  config.activate(host, "alice", "first-token", plaintext=true, protocol="ssh")
  config.activate(host, "bob", "next-token", plaintext=true)
  config.switch_user(host, "alice")
  guard @yaml.Yaml::load_from_string(files["hosts.yml"]) is [Map(hosts)] &&
    hosts.get(host) is Some(Map(account)) else {
    fail("missing account")
  }
  assert_false(account.contains("oauth_token"))
  assert_true(
    config.credential(host, None) == Some(("first-token", "hosts.yml")),
  )
  config.set(None, "git_protocol", "https")
  assert_eq(config.settings(Some(host))["git_protocol"], "ssh")
  config.change_alias("mine", Some("pr list --author @me"), clobber=false)
  assert_eq(config.aliases()["mine"], "pr list --author @me")
  assert_eq(config.settings(None)["git_protocol"], "https")
}

///|
async test "unregistered accounts cannot read credentials" {
  let files = {
    "hosts.yml": "example.org:\n    user: alice\n    oauth_token: unrelated\n",
  }
  let secrets = { "example.org/": "unscoped", "example.org/bob": "another" }
  let config = store(files, secrets)
  assert_true(config.accounts().is_empty())
  assert_true(config.credential("example.org", None) is None)
  assert_true(config.credential("example.org", Some("bob")) is None)
}

///|
async test "changing storage for one account removes its previous credential" {
  let files = Map([])
  let secrets = Map([])
  let config = store(files, secrets)
  let host = "example.org"
  config.activate(host, "alice", "first", plaintext=false)
  config.activate(host, "bob", "second", plaintext=false)
  config.activate(host, "alice", "third", plaintext=true)
  assert_false(secrets.contains(host + "/alice"))
  assert_eq(secrets[host + "/bob"], "second")
  assert_true(config.credential(host, None) == Some(("third", "hosts.yml")))
  config.activate(host, "alice", "fourth", plaintext=false)
  assert_false(files["hosts.yml"].contains("third"))
  assert_true(config.credential(host, None) == Some(("fourth", "keyring")))
}
