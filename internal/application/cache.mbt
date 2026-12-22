///|
async fn Context::caches(self : Context, action : String) -> Unit {
  let base = @ops.actions_path(self.repository()) + "/caches"
  let args = self.args
  if action == "delete" {
    let id = args.required("id")
    let req = if id =~ re"^[0-9]+$" {
      if args.value("ref") is Some(_) {
        raise Failure("--ref requires a cache key")
      }
      @http.Request::delete(base + "/" + id)
    } else {
      let req = @http.Request::delete(base).query("key", id)
      if args.value("ref") is Some(branch) {
        req.query("ref", branch)
      } else {
        req
      }
    }
    ignore(self.client.request(req))
    return
  }
  let mut req = @http.Request::get(base)
  for key in ["ref", "key", "sort", "order"] {
    if args.value(key) is Some(v) {
      req = req.query(key, v)
    }
  }
  let rows = @ops.collect(
    self.client,
    req,
    args.limit(),
    envelope="actions_caches",
  )
  self.show(Json::array(rows.map(row => Json::object(common_fields(row)))), row => {
    columns(
      [
        for
          key in [
            "id", "key", "sizeInBytes", "ref", "createdAt", "lastAccessedAt",
          ] => @ops.text(row, key)
      ],
    )
  })
}
