///|
test "nested blocks preserve range and with context" {
  let template = @format.parse(
    "{{range .}}{{.number}} {{with .author}}{{.login}}{{else}}none{{end}}{{\"\\n\"}}{{end}}",
  )
  assert_eq(
    template.render([
      { "number": 1, "author": { "login": "one" } },
      { "number": 2 },
    ]),
    "1 one\n2 none\n",
  )
}

///|
test "malformed blocks cannot produce a partial answer" {
  for source in ["{{range .}}", "{{end}}", "before {{.field"] {
    assert_true((Some(@format.parse(source)) catch { _ => None }) is None)
  }
}
