///|
async fn Context::ticket_comment(self : Context, n : Int32) -> Unit {
  let args = self.args
  let repo = self.repository()
  let delete = args.flag("delete-last")
  if delete && !args.flag("yes") {
    raise Failure("confirm deletion with --yes")
  }
  if delete || args.flag("edit-last") {
    let user = self.client.request(@http.Request::get("user"))
    guard user is { "login": String(login), .. } else {
      raise Failure("missing login")
    }
    let items = @ops.collect(
      self.client,
      @http.Request::get("repos/\{repo.slug()}/issues/\{n}/comments"),
      @int.MAX_VALUE,
    )
    for item in items.rev_iter() {
      if @ops.text(@ops.field(item, "user"), "login") != login {
        continue
      }
      let id = @ops.text(item, "id")
      guard id =~ re"^[0-9]+$" else { raise Failure("invalid comment ID") }
      let url = "repos/\{repo.slug()}/issues/comments/\{id}"
      if delete {
        ignore(self.client.request(@http.Request::delete(url)))
        return
      }
      let body = self.body(initial=@ops.text(item, "body"))
      let row = self.client.request(
        @http.Request::patch(url).body_json({ "body": Json::string(body) }),
      )
      return self.app.io.print(@ops.url(row) + "\n")
    }
    if !args.flag("create-if-none") {
      raise Failure("no comment found")
    }
  }
  self.app.io.print(@ops.comment(self.client, repo, n, self.body()) + "\n")
}
