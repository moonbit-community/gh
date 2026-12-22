///|
/// Device-flow requests go to the web host and never carry API credentials.
async fn Client::oauth(
  self : Client,
  path : String,
  fields : Array[(String, String)],
) -> Json {
  let req = @http.Request::post("https://" + self.host + "/login/" + path)
    .header("Accept", "application/json")
    .body_form(fields)
  let reply = self.exchange(req, authenticated=false)
  guard reply.status == 200 else {
    raise Failure("GitHub OAuth request failed (HTTP \{reply.status})")
  }
  reply.json()
}

///|
pub async fn Client::device_login(
  self : Client,
  app : String,
  scopes : Array[String],
  prompt : async (String, String) -> Unit,
) -> String {
  let data = self.oauth("device/code", [
    ("client_id", app),
    ("scope", scopes.join(" ")),
  ])
  guard data
    is {
      "device_code": String(secret),
      "user_code": String(code),
      "verification_uri": String(url),
      "expires_in": Number(life, ..),
      "interval": Number(interval, ..),
      ..
    } &&
    url == "https://" + self.host + "/login/device" &&
    code =~ re"^[0-9A-Za-z\-]+$" &&
    interval >= 1 &&
    interval <= 900 &&
    life > 0 &&
    life <= 3600 else {
    raise Failure("invalid GitHub device authorization response")
  }
  let limit = life.to_int() * 1000
  let mut wait = interval.to_int() * 1000
  @async.with_timeout(
    limit,
    async fn() {
      prompt(code, url)
      for ;; {
        @async.sleep(wait)
        let result = self.oauth("oauth/access_token", [
          ("client_id", app),
          ("device_code", secret),
          ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
        ])
        match result {
          { "access_token": String(token), .. } => return token
          { "error": "authorization_pending", .. } => continue
          { "error": "slow_down", .. } => wait += 5000
          { "error": "access_denied", .. } =>
            raise Failure("authorization denied")
          _ => raise Failure("GitHub device authorization failed")
        }
      }
    },
    error=Failure("GitHub device authorization expired"),
  )
}
