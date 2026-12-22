///|
async fn Context::rulesets(self : Context, action : String) -> Unit {
  let args = self.args
  let path = if args.value("org") is Some(org) {
    "orgs/" + @http.percent_encode(org)
  } else {
    "repos/" + self.repository().slug()
  }
  let parents = args.flag_value("parents").unwrap_or(true).to_string()
  match action {
    "list" => {
      if args.flag("web") {
        let resource = if args.value("org") is Some(org) {
          "organizations/" + @http.percent_encode(org) + "/settings/rules"
        } else {
          self.repository().slug() + "/rules"
        }
        return (self.app.io.open_url)("https://\{self.client.host}/" + resource)
      }
      let rows = @ops.collect(
        self.client,
        @http.Request::get(path + "/rulesets").query(
          "includes_parents", parents,
        ),
        args.limit(),
      )
      self.show(Json::array(rows), row => {
        columns(
          [
            for key in ["id", "name", "enforcement", "source"] => {
              @ops.text(row, key)
            }
          ],
        )
      })
    }
    "view" => {
      let id = @cli.positive(args.required("id"), "ruleset ID")
      let data = self.client.request(
        @http.Request::get("\{path}/rulesets/\{id}").query(
          "includes_parents", parents,
        ),
      )
      if args.flag("web") {
        guard data
          is { "_links": { "html": { "href": String(url), .. }, .. }, .. } else {
          raise Failure("missing ruleset URL")
        }
        return (self.app.io.open_url)(url)
      }
      self.app.io.print(data.stringify(indent=2) + "\n")
    }
    _ => {
      let branch = if args.flag("default") {
        @ops.text(
          @ops.repository(self.client, self.repository()),
          "default_branch",
        )
      } else if args.value("branch") is Some(branch) {
        branch
      } else {
        self.app.io.current_branch()
      }
      if args.flag("web") {
        return (self.app.io.open_url)(
          "https://\{self.client.host}/\{self.repository().slug()}/rules?ref=" +
          @http.percent_encode("refs/heads/" + branch),
        )
      }
      let data = self.client.request(
        @http.Request::get(
          "\{path}/rules/branches/\{@http.percent_encode(branch)}",
        ),
      )
      self.app.io.print(data.stringify(indent=2) + "\n")
    }
  }
}
