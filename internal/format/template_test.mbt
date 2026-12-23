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

///|
test "Go template range keeps typed indices and isolates loop variables" {
  let tpl = @format.parse(
    (
      #|{{$name := "before"}}{{range $i, $v := .rows}}{{if gt $i 0}},{{end}}{{printf "%d" $i}}={{$v.name}}/{{$.name}}{{$name = .name}}{{end}}:{{$name}}:{{(index .rows 0).name}}
    ),
  )
  assert_eq(
    tpl.render({ "name": "root", "rows": [{ "name": "a" }, { "name": "b" }] }),
    "0=a/root,1=b/root:b:a",
  )
  assert_eq(
    @format.parse("{{range $k,$v:=.}}{{$k}}={{$v}} {{end}}").render({
      "z": 3,
      "apple": 1,
    }),
    "apple=1 z=3 ",
  )
}

///|
test "block scope, else if, lazy logic and embedded delimiters" {
  let tpl = @format.parse(
    (
      #|{{$v := "outer"}}{{if .empty}}no{{else if or .ok (index .rows 99)}}{{with $v := .ok}}{{$v}}{{end}}{{end}}{{/* }} */}}{{$v}}{{printf "}}"}}
    ),
  )
  assert_eq(tpl.render({ "ok": "yes" }), "yesouter}}")
  for
    source in [
      "{{if .}}{{$x := .}}{{end}}{{$x}}", "{{$x = .}}", "{{range $k,$v := .}}{{end}}{{$v}}",
    ] {
    assert_true(
      (Some(@format.parse(source).render([1])) catch { _ => None }) is None,
    )
  }
}

///|
test "named templates reset root and loop control applies only to the nearest range" {
  let tpl = @format.parse(
    (
      #|{{define "row"}}{{$.name | replace "-" " "}}{{end}}{{range .}}{{if .skip}}{{continue}}{{end}}{{if .done}}{{break}}{{end}}{{template "row" .}}{{end}}
    ),
  )
  assert_eq(
    tpl.render([
      { "skip": true },
      { "name": "a-b" },
      { "done": true },
      { "name": "c" },
    ]),
    "a b",
  )
  assert_eq(
    @format.parse("{{range 3}}{{printf \"%d\" .}}{{end}}").render(null),
    "012",
  )
  assert_eq(@format.parse("{{slice . 1 3}}").render([1, 2, 3, 4]), "[2 3]")
  assert_eq(
    @format.parse("{{printf \"%.2s\" .}}").render("猫猫猫"),
    "猫猫",
  )
  assert_true((Some(@format.parse("{{break}}")) catch { _ => None }) is None)
  let recursive = @format.parse(
    "{{define \"x\"}}{{template \"x\"}}{{end}}{{template \"x\"}}",
  )
  assert_true((Some(recursive.render(null)) catch { _ => None }) is None)
}

///|
test "ANSI table width excludes decorations and styles cannot inject escape sequences" {
  let tpl = @format.parse(
    (
      #|{{tablerow (color .style .text) "x"}}{{tablerow "abc" "y"}}{{tablerender}}
    ),
  )
  let data : Json = { "style": "red+b", "text": "A" }
  assert_eq(tpl.render(data), "A    x\nabc  y\n")
  assert_eq(
    tpl.render(data, color=true),
    "\u001b[0;1;31mA\u001b[0m    x\nabc  y\n",
  )
  let hostile = tpl.render(
    { "style": "\u001b[2J", "text": "\u001b[2J" },
    color=true,
  )
  assert_false(hostile.contains("\u001b[2J"))
}

///|
test "index preserves UTF-8 bytes and printf distinguishes int, uint8 and float64" {
  let source =
    #|{{$b := index "猫" 0}}{{printf "%T %02X %06d %.2f" $b $b -2 .value}}
  assert_eq(
    @format.parse(source).render({ "value": 1.25 }),
    "uint8 E7 -00002 1.25",
  )
  assert_eq(
    @format.parse("{{printf \"%[2]s:%[1]s\" \"a\" \"b\"}}").render(null),
    "b:a",
  )
  assert_true(
    (Some(@format.parse("{{eq . 1}}").render(1)) catch { _ => None }) is None,
  )
}

///|
test "template print and escaping helpers operate on the formatted arguments" {
  let source =
    #|{{print 1 2 "x" 3 4 true}} {{html .}} {{urlquery .}} {{js .}}
  assert_eq(
    @format.parse(source).render("<& a"),
    "1 2x3 4 true &lt;&amp; a %3C%26+a \\u003C\\u0026 a",
  )
}

///|
test "unreachable references and separately defined templates respect lexical scope" {
  for
    src in [
      "{{if false}}{{$missing}}{{end}}", "{{$v := .}}{{define \"row\"}}{{$v}}{{end}}",
      "{{if .}}{{$v := .}}{{else}}{{$v}}{{end}}",
    ] {
    assert_true((Some(@format.parse(src)) catch { _ => None }) is None)
  }
}
