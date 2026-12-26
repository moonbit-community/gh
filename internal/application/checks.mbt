///|
async fn Context::checks(self : Context, number : Int32) -> Unit {
  let args = self.args
  let watch = args.flag("watch")
  let delay = interval(args)
  for ;; {
    let checks = match
      @ops.checks(
        self.client,
        self.repository(),
        number,
        required=args.flag("required"),
      ) {
      Checks(rows) => rows
      NoChecks(branch~, filtered~) => {
        let kind = if filtered { "required checks" } else { "checks" }
        raise Diagnostic("no \{kind} reported on the '\{branch}' branch")
      }
    }
    let pending = checks.any(row => row is { "bucket": "pending", .. })
    let failed = checks.any(row => row is { "bucket": "fail", .. })
    self.show(Json::array(checks), fn(row) {
      columns(
        [
          for key in ["name", "bucket", "link", "description"] => {
            @ops.text(row, key)
          }
        ],
      )
    })
    if args.value("json") is Some(_) {
      return
    }
    if !watch || !pending || (failed && args.flag("fail-fast")) {
      if failed {
        raise Exit(1)
      }
      if pending {
        raise Exit(8)
      }
      return
    }
    @async.sleep(delay)
  }
}
