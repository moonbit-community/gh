///|
async fn Context::checks(self : Context, number : Int32) -> Unit {
  let args = self.args
  let watch = args.flag("watch")
  let delay = interval(args)
  for ;; {
    let checks = @ops.checks(
      self.client,
      self.repository(),
      number,
      required=args.flag("required"),
    )
    guard !checks.is_empty() else {
      raise Failure("no checks reported for this pull request")
    }
    let pending = checks.any(row => row is { "bucket": "pending", .. })
    let failed = checks.any(row => row is { "bucket": "fail" | "cancel", .. })
    self.show(Json::array(checks), fn(row) {
      columns(
        [
          for key in ["name", "bucket", "link", "description"] => {
            @ops.text(row, key)
          }
        ],
      )
    })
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
