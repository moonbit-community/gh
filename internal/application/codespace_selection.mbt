///|
priv enum ConnectionAction {
  Forward(Array[(Int32, Int32)])
  Remote(RemoteCommand)
  Jupyter
  Rebuild
}

///|
async fn Context::list_spaces(
  self : Context,
  path : String,
  limit : Int32,
  owner : String?,
  repo : String?,
  name? : String,
) -> Array[Json] {
  @ops.collect(
    self.client,
    @http.Request::get(path),
    limit,
    envelope="codespaces",
    on_error=(url, reply) => {
      raise Diagnostic(
        "error getting codespaces: " + self.client.codespace_error(url, reply),
      )
    },
    keep=row => {
      if name is Some(id) && id != @ops.text(row, "name") {
        return false
      }
      let slug = @ops.text(@ops.field(row, "repository"), "full_name").to_lower()
      match (owner, repo) {
        (Some(user), _) => slug.has_prefix(user.to_lower() + "/")
        (_, Some(filter)) => slug == filter.to_lower()
        _ => true
      }
    },
  )
}

///|
async fn Context::connect_spaces(
  self : Context,
  name : String?,
  owner : String?,
  repo : String?,
) -> Unit {
  let args = self.args
  let action = match args.action {
    "ports" => Forward(port_pairs(args))
    "jupyter" => Jupyter
    "rebuild" => Rebuild
    _ => {
      self.validate_ssh()
      Remote(remote_command(args))
    }
  }
  if name is Some(id) {
    return self.space_connection(id, action)
  }
  let rows = self.list_spaces("user/codespaces", @int.MAX_VALUE, owner, repo)
  if args.flag("config") {
    let mut failed = false
    for row in rows {
      let id = @ops.text(row, "name")
      let state = @ops.text(row, "state")
      if state != "Available" {
        failed = true
        (self.app.io.stderr)(
          clean("skipping unavailable codespace \{id}: \{state}").replace_all(
            old="\u001b",
            new="",
          ) +
          "\n",
        )
        continue
      }
      self.space_connection(id, action) catch {
        _ => {
          failed = true
          (self.app.io.stderr)("error getting ssh server details\n")
        }
      }
    }
    if failed {
      raise Exit(1)
    }
    return
  }
  guard !rows.is_empty() else { raise Diagnostic("you have no codespaces") }
  if repo is Some(_) && rows is [only] {
    return self.space_connection(@ops.text(only, "name"), action)
  }
  guard self.app.can_prompt() else {
    raise Diagnostic("choosing codespace: error getting answers: no terminal")
  }
  rows.sort_by((a, b) => {
    String::lexical_compare(
      @ops.text(b, "created_at"),
      @ops.text(a, "created_at"),
    )
  })
  let n = self.app.choose(
    "Choose codespace:",
    rows.map(row => {
      @ops.text(row, "name") + " " + @ops.text(row, "display_name")
    }),
  )
  self.space_connection(@ops.text(rows[n], "name"), action)
}
