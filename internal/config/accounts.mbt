///|
pub async fn Store::accounts(self : Store) -> Map[String, Array[String]] {
  let hosts = self.load("hosts.yml")
  let result = Map([])
  for host, _ in hosts {
    let account = section(hosts, host)
    let users = section(account, "users")
    guard string_value(account, "user") is Some(active) &&
      users.contains(active) else {
      continue
    }
    let names = [active]
    for name, _ in users {
      if name != active {
        names.push(name)
      }
    }
    result[host] = names
  }
  result
}

///|
pub async fn Store::credential(
  self : Store,
  host : String,
  user : String?,
) -> (String, String)? {
  let account = section(self.load("hosts.yml"), host)
  let users = section(account, "users")
  let name = if user is Some(_) { user } else { string_value(account, "user") }
  guard name is Some(login) && users.contains(login) else { return None }
  if string_value(section(users, login), "oauth_token") is Some(token) {
    return Some((token, "hosts.yml"))
  }
  (self.lookup)(host, login).map(token => (token, "keyring"))
}

///|
/// Other GitHub clients read the active plaintext token at the host level.
/// Always clear that slot when switching back to secure storage.
fn set_active(account : Section, login : String) -> Unit raise {
  account["user"] = String(login)
  let details = section(section(account, "users"), login)
  if string_value(details, "oauth_token") is Some(token) {
    account["oauth_token"] = String(token)
  } else {
    account.remove("oauth_token")
  }
}

///|
/// A device grant belongs to one OAuth app on one host. Keep its public ID
/// with the account so refresh never borrows another account's application.
pub async fn Store::oauth_client(
  self : Store,
  host : String,
  login : String,
) -> String? {
  let account = section(self.load("hosts.yml"), host)
  string_value(section(section(account, "users"), login), "oauth_client_id")
}

///|
pub async fn Store::activate(
  self : Store,
  host : String,
  login : String,
  token : String,
  plaintext~ : Bool,
  protocol? : String,
  oauth_client? : String,
) -> Unit {
  guard login =~ re"^[a-zA-Z0-9_.\-]+$" else {
    raise Failure("invalid account name")
  }
  let hosts = self.load("hosts.yml")
  let account = section(hosts, host)
  let users = section(account, "users")
  let details = section(users, login)
  let leaving_keyring = plaintext &&
    users.contains(login) &&
    !details.contains("oauth_token")
  if oauth_client is Some(id) {
    details["oauth_client_id"] = String(id)
  } else {
    details.remove("oauth_client_id")
  }
  if plaintext {
    details["oauth_token"] = String(token)
  } else {
    (self.update)(host, login, Some(token))
    details.remove("oauth_token")
  }
  users[login] = Map(details)
  account["users"] = Map(users)
  set_active(account, login)
  if protocol is Some(p) {
    account["git_protocol"] = String(p)
  }
  hosts[host] = Map(account)
  self.write("hosts.yml", hosts)
  // Keep the previous credential usable until the replacement has been saved.
  if leaving_keyring && (self.lookup)(host, login) is Some(_) {
    (self.update)(host, login, None)
  }
}

///|
pub async fn Store::switch_user(
  self : Store,
  host : String,
  user : String,
) -> Unit {
  let hosts = self.load("hosts.yml")
  let account = section(hosts, host)
  guard section(account, "users").contains(user) else {
    raise Failure("account is not configured")
  }
  set_active(account, user)
  self.write("hosts.yml", hosts)
}

///|
pub async fn Store::logout(self : Store, host : String, user : String?) -> Unit {
  let hosts = self.load("hosts.yml")
  let account = section(hosts, host)
  let active = string_value(account, "user")
  let login = user.unwrap_or(active.unwrap_or(""))
  let users = section(account, "users")
  guard users.contains(login) else {
    raise Failure("account is not configured")
  }
  if string_value(section(users, login), "oauth_token") is None {
    (self.update)(host, login, None)
  }
  users.remove(login)
  if Some(login) == active {
    if users.keys().next() is Some(next) {
      set_active(account, next)
    } else {
      hosts.remove(host)
    }
  }
  self.write("hosts.yml", hosts)
}
