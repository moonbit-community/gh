///|
async fn Context::variables(self : Context, action : String) -> Unit {
  let args = self.args
  let user = args.flag("user")
  let app = args
    .value("app")
    .unwrap_or(if user { "codespaces" } else { "actions" })
  guard app is ("actions" | "dependabot" | "codespaces" | "agents") &&
    (!user || app == "codespaces") &&
    (app == "actions" || args.value("env") is None) else {
    raise Failure("invalid secret application or scope")
  }
  let scope = if user {
    "user/codespaces"
  } else if args.value("org") is Some(org) {
    "orgs/\{@http.percent_encode(org)}/\{app}"
  } else if args.value("env") is Some(env) {
    "repos/\{self.repository().slug()}/environments/\{@http.percent_encode(env)}"
  } else {
    "repos/\{self.repository().slug()}/\{app}"
  }
  let resource = if args.command is Secret { "secrets" } else { "variables" }
  let base = scope + "/" + resource
  if action == "list" {
    let rows = @ops.collect(
      self.client,
      @http.Request::get(base),
      @int.MAX_VALUE,
      envelope=resource,
    )
    return self.show(
      Json::array(rows.map(row => Json::object(common_fields(row)))),
      fn(row) {
        let cols = [@ops.text(row, "name")]
        if args.command is Variable {
          cols.push(@ops.text(row, "value"))
        }
        cols.push(@ops.text(row, "updatedAt"))
        columns(cols)
      },
    )
  }
  if action == "set" && args.value("env-file") is Some(path) {
    if args.command is Secret && path == "-" && (self.app.io.terminal)(0) {
      raise Failure("pipe secret values to stdin or specify an env file")
    }
    let pairs : Map[String, String] = Map([])
    for raw in @utf8.decode((self.app.io.read)(path)).split("\n") {
      let line = raw.trim()
      if line.is_empty() || line.has_prefix("#") {
        continue
      }
      guard line.split_once("=") is Some((left, right)) else {
        raise Failure("expected NAME=VALUE")
      }
      let name = left
        .trim()
        .strip_prefix("export ")
        .unwrap_or(left.trim())
        .trim()
        .to_owned()
      guard name =~ re"^[a-zA-Z_][a-zA-Z0-9_]*$" else {
        raise Failure("invalid variable name")
      }
      let value = right.trim()
      pairs[name] = if value.length() >= 2 &&
        (
          (value.has_prefix("\"") && value.has_suffix("\"")) ||
          (value.has_prefix("'") && value.has_suffix("'"))
        ) {
        value[1:value.length() - 1].to_owned()
      } else {
        value.before(" #").unwrap_or(value).trim_end().to_owned()
      }
    }
    for name, value in pairs {
      self.variable(action, base, name, Some(value))
    }
    return
  }
  self.variable(action, base, args.required("name"), args.value("body"))
}

///|
async fn Context::variable(
  self : Context,
  action : String,
  base : String,
  name : String,
  value : String?,
) -> Unit {
  let args = self.args
  guard name =~ re"^[a-zA-Z_][a-zA-Z0-9_]*$" else {
    raise Failure("invalid name")
  }
  let endpoint = base + "/" + name
  match action {
    "delete" => ignore(self.client.request(@http.Request::delete(endpoint)))
    "get" => {
      let data = self.client.request(@http.Request::get(endpoint))
      self.show(Json::object(common_fields(data)), row => {
        @ops.text(row, "value")
      })
    }
    "set" => {
      let body : Map[String, Json] = Map([])
      let repos = args.csv("repos")
      let org = args.value("org")
      let user = args.flag("user")
      let selected = !repos.is_empty() || args.flag("no-repos-selected")
      if org is Some(_) {
        let visibility = args
          .value("visibility")
          .unwrap_or(if selected { "selected" } else { "private" })
        guard (visibility == "selected" && selected) ||
          (visibility is ("all" | "private") && !selected) else {
          raise Failure("invalid repository visibility")
        }
        body["visibility"] = Json::string(visibility)
      }
      if selected {
        guard org is Some(_) || user else {
          raise Failure("selected repositories require --org or --user")
        }
        let ids = []
        for repo in repos {
          let slug = if org is Some(owner) && !repo.contains("/") {
            owner + "/" + repo
          } else {
            repo
          }
          let parsed = @github.Repository::parse(
            slug,
            default_host=self.client.host,
          )
          guard parsed.host == self.client.host &&
            (org is None || org == Some(parsed.owner)) else {
            raise Failure("repository is outside the organization")
          }
          let row = @ops.repository(self.client, parsed)
          guard row is { "id": Number(_) as id, .. } else {
            raise Failure("missing repository ID")
          }
          ids.push(id)
        }
        body["selected_repository_ids"] = Json::array(ids)
      }
      if args.command is Secret {
        let raw = match value {
          Some(s) => @utf8.encode(s)
          None if (self.app.io.terminal)(0) => {
            guard self.app.can_prompt() else {
              raise Failure(
                "pipe the secret to stdin when prompting is disabled",
              )
            }
            guard (self.app.io.read_secret)("Paste your secret:")
              is Some(secret) else {
              raise Exit(2)
            }
            guard !secret.is_empty() else {
              raise Failure("secret cannot be empty")
            }
            @utf8.encode(secret)
          }
          None => {
            let bytes = (self.app.io.read)("-")
            let mut end = bytes.length()
            while end > 0 && bytes[end - 1] is (10 | 13) {
              end -= 1
            }
            bytes[:end].to_owned()
          }
        }
        guard raw.length() <= 48 * 1024 else {
          raise Failure("secret exceeds 48 KiB")
        }
        let key = self.client.request(@http.Request::get(base + "/public-key"))
        guard key is { "key_id": String(id), "key": String(public_key), .. } else {
          raise Failure("missing GitHub public key")
        }
        let encrypted = @seal.secret(public_key, raw)
        if args.flag("no-store") {
          return self.app.io.print(encrypted + "\n")
        }
        body["key_id"] = Json::string(id)
        body["encrypted_value"] = Json::string(encrypted)
        ignore(
          self.client.request(
            @http.Request::put(endpoint).body_json(Json::object(body)),
          ),
        )
        return
      }
      let content = match value {
        Some(s) => s
        None =>
          @utf8.decode((self.app.io.read)("-"))
          .trim_end(chars="\r\n")
          .to_owned()
      }
      let existing = self.client.send(@http.Request::get(endpoint))
      let req = if existing.status == 404 {
        @http.Request::post(base)
      } else {
        self.client.check(existing)
        @http.Request::patch(endpoint)
      }
      body["name"] = Json::string(name)
      body["value"] = Json::string(content)
      ignore(self.client.request(req.body_json(Json::object(body))))
    }
    _ => raise Failure("unknown action")
  }
}
