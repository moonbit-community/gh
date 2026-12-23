///|
fn value_type(value : Json) -> String {
  match value {
    String(_) => "string"
    True | False => "bool"
    Number(_, ..) => "float64"
    Array(_) => "[]interface {}"
    Object(_) => "map[string]interface {}"
    Null => "<nil>"
  }
}

///|
fn printf(fmt : String, args : ArrayView[Value]) -> String raise {
  let buf = StringBuilder()
  let mut rest = fmt[:]
  let mut index = 0
  while rest.split_once("%") is Some((before, after)) {
    buf.write_string(before.to_owned())
    if after.strip_prefix("%") is Some(tail) {
      buf.write_char('%')
      rest = tail
      continue
    }
    guard after =~ (
      re"^" +
      (re"-?" as left) +
      (re"[0-9]*" as width) +
      (re"[a-zA-Z]" as verb)
    ) else {
      raise Failure("invalid template format")
    }
    rest = after[left.length() + width.length() + 1:]
    guard args.get(index) is Some(arg) else {
      buf.write_string("%" + verb.to_string() + "(MISSING)")
      continue
    }
    index += 1
    let value = arg.json()
    let kind = if arg is Integer(_) { "int" } else { value_type(value) }
    let text = match (verb.to_string(), value) {
      ("T", _) => kind
      ("d" | "v", _) if arg is Integer(n) => n.to_string()
      ("v", Null) => "<nil>"
      ("v", _) | ("s", String(_)) | ("t", True | False) => display(value)
      ("q", String(_)) => value.stringify()
      _ => "%!" + verb.to_string() + "(" + kind + "=" + display(value) + ")"
    }
    let size = if width.is_empty() { 0 } else { @string.parse_int(width) }
    guard size <= 1000000 else {
      raise Failure("template field width too large")
    }
    let pad = (if left.is_empty() && width.has_prefix("0") { "0" } else { " " }).repeat(
      (size - text.char_length()).max(0),
    )
    buf.write_string(if left.is_empty() { pad + text } else { text + pad })
  }
  buf.write_string(rest.to_owned())
  buf.to_string()
}
