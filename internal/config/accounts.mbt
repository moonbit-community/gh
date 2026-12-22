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
pub async fn Store::activate(
  self : Store,
  host : String,
  login : String,
  token : String,
  plaintext~ : Bool,
  protocol? : String,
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
  if plaintext {
    details["oauth_token"] = String(token)
  } else {
    (self.update)(host, login, Some(token))
    details.remove("oauth_token")
  }
  users[login] = Map(details)
  account["users"] = Map(users)
  account["user"] = String(login)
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
  account["user"] = String(user)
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
  if Some(login) == active && users.length() > 1 {
    raise Failure(
      "switch to another account before removing the active account",
    )
  }
  if string_value(section(users, login), "oauth_token") is None {
    (self.update)(host, login, None)
  }
  users.remove(login)
  if Some(login) == active {
    account.remove("user")
  }
  self.write("hosts.yml", hosts)
}
