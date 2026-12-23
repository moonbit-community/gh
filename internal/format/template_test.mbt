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

///|
test "printf, pipes and nested calls keep whitespace and quoting" {
  let tpl = @format.parse(
    (
      #|{{printf "%-6s:%v/%q/%T" .name .private .name .name}} {{.names | pluck "login" | join " | "}} {{if eq (len .name) 3}}ok{{end}}
    ),
  )
  assert_eq(
    tpl.render({
      "name": "cli",
      "private": false,
      "names": [{ "login": "one" }, { "login": "two" }],
    }),
    "cli   :false/\"cli\"/string one | two ok",
  )
}

///|
test "template tables have one width per column and reset after rendering" {
  let tpl = @format.parse(
    (
      #|{{range .}}{{tablerow .name (truncate 6 .text)}}{{end}}{{tablerender}}{{"done"}}
    ),
  )
  assert_eq(
    tpl.render([
      { "name": "one", "text": "a" },
      { "name": "three", "text": "abcdefghi" },
    ]),
    "one    a\nthree  abc...\ndone",
  )
}

///|
test "an invalid nested command or an empty pipeline cannot render" {
  for
    source in [
      "{{printf (\"oops\"}}", "{{.name | }}", "{{.name | | len}}", "{{printf \"abc}}",
    ] {
    assert_true((Some(@format.parse(source)) catch { _ => None }) is None)
  }
}

///|
test "trim markers, pluck, tablerow and timefmt in gh templates" {
  let tpl = @format.parse(
    (
      #|before {{- range(pluck "name" .) -}}{{tablerow . (truncate 6 "测试用例")}}{{- end}}{{tablerender}}
    ),
  )
  assert_eq(
    tpl.render([{ "name": "猫" }, { "name": "abc" }]),
    "before猫   测... \nabc  测... \n",
  )
  assert_eq(
    @format.parse("{{timefmt \"Mon Jan 2, 2006\" .}}").render(
      "2008-02-25T20:18:33Z",
    ),
    "Mon Feb 25, 2008",
  )
}

///|
test "hyperlinks sanitize untrusted input and ordinary expressions discard escapes" {
  let tpl = @format.parse("{{hyperlink .url .name}} {{.name}}")
  assert_eq(
    tpl.render({ "url": "https://example.org", "name": "hi\u001b!" }),
    "\u001b]8;;https://example.org\u001b\\hi!\u001b]8;;\u001b\\ hi!",
  )
  assert_true(
    (Some(tpl.render({ "url": "bad\u0007", "name": "x" })) catch { _ => None })
    is None,
  )
}

///|
test "printf distinguishes a JSON number from the integer returned by len" {
  let tpl = @format.parse("{{printf \"%03d/%d/%T/%d\" (len .s) 3 2 .n}}")
  assert_eq(tpl.render({ "s": "猫", "n": 42 }), "003/3/int/%!d(float64=42)")
}

///|
test "tablerow cannot pass control sequences from a remote title" {
  let tpl = @format.parse("{{tablerow .title}}")
  assert_eq(tpl.render({ "title": "hi\u001b!" }), "hi!\n")
}
