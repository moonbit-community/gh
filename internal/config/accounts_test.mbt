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
async test "plaintext active token follows account selection and logout" {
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
  assert_eq(account.get("oauth_token"), Some(@yaml.Yaml::String("first-token")))
  assert_true(
    config.credential(host, None) == Some(("first-token", "hosts.yml")),
  )
  config.logout(host, None)
  assert_false(files["hosts.yml"].contains("first-token"))
  assert_true(
    config.credential(host, None) == Some(("next-token", "hosts.yml")),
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

///|
async test "refresh client IDs follow the account and disappear on token replacement" {
  let config = store(Map([]), Map([]))
  config.activate(
    "github.com",
    "alice",
    "first",
    plaintext=false,
    oauth_client="device-a",
  )
  config.activate(
    "github.com",
    "bob",
    "second",
    plaintext=true,
    oauth_client="device-b",
  )
  config.activate(
    "git.example",
    "alice",
    "third",
    plaintext=true,
    oauth_client="enterprise",
  )
  config.switch_user("github.com", "alice")
  assert_eq(config.oauth_client("github.com", "alice"), Some("device-a"))
  config.activate("github.com", "alice", "token", plaintext=false)
  assert_eq(config.oauth_client("github.com", "alice"), None)
  assert_eq(config.oauth_client("github.com", "bob"), Some("device-b"))
  assert_eq(config.oauth_client("git.example", "alice"), Some("enterprise"))
}
