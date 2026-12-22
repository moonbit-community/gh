///|
async fn Context::rulesets(self : Context, action : String) -> Unit {
  let args = self.args
  let path = if args.value("org") is Some(org) {
    "orgs/" + @http.percent_encode(org)
  } else {
    "repos/" + self.repository().slug()
  }
  match action {
    "list" => {
      let rows = @ops.collect(
        self.client,
        @http.Request::get(path + "/rulesets"),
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
      self.app.io.print(
        self.client
        .request(@http.Request::get("\{path}/rulesets/\{id}"))
        .stringify(indent=2) +
        "\n",
      )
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
      let data = self.client.request(
        @http.Request::get(
          "\{path}/rules/branches/\{@http.percent_encode(branch)}",
        ),
      )
      self.app.io.print(data.stringify(indent=2) + "\n")
    }
  }
}
