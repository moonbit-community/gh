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
fn Value::kind(self : Value) -> String {
  match self {
    Integer(_) => "int"
    Octet(_) => "uint8"
    _ => value_type(self.json())
  }
}

///|
fn printf(fmt : String, args : ArrayView[Value]) -> String raise {
  let buf = StringBuilder()
  let mut rest = fmt[:]
  let mut index = 0
  let mut reordered = false
  while rest.split_once("%") is Some((before, after)) {
    buf.write_string(before.to_owned())
    if after.strip_prefix("%") is Some(tail) {
      buf.write_char('%')
      rest = tail
      continue
    }
    guard after =~ (
      re"^" +
      (re"[+#0 \-]*" as flags) +
      (re"[0-9]*" as width) +
      (re"(\.[0-9]+)?" as precision) +
      (re"(\[[0-9]+\])?" as position) +
      (re"[a-zA-Z]" as verb)
    ) else {
      raise Failure("invalid template format")
    }
    rest = after[flags.length() +
      width.length() +
      precision.length() +
      position.length() +
      1:]
    let code = verb.to_string()
    if !position.is_empty() {
      reordered = true
      index = @string.parse_int(position[1:position.length() - 1]) - 1
      if index < 0 || index >= args.length() {
        buf.write_string("%!" + code + "(BADINDEX)")
        continue
      }
    }
    guard args.get(index) is Some(arg) else {
      buf.write_string("%!" + code + "(MISSING)")
      continue
    }
    index += 1
    let size = if width.is_empty() { 0 } else { @string.parse_int(width) }
    let digits = if precision.is_empty() {
      None
    } else {
      Some(@string.parse_int(precision[1:]))
    }
    guard size <= 1000000 && digits.unwrap_or(0) <= 1000000 else {
      raise Failure("template field width or precision too large")
    }
    let value = arg.json()
    let left = flags.contains("-")
    let zero = flags.contains("0") && !left
    let sign = if flags.contains("+") {
      "+"
    } else if flags.contains(" ") {
      " "
    } else {
      ""
    }
    let spec = sign +
      (if flags.contains("#") { "#" } else { "" }) +
      (if zero { "0" + width.to_owned() } else { "" })
    let text = match (code, value) {
      ("T", _) => arg.kind()
      ("v", Null) => "<nil>"
      ("v" | "d" | "x" | "X" | "o" | "b" | "c", Number(_, ..)) if arg.integer()
        is Some(n) => {
        let digits = digits.unwrap_or(0)
        let kind = if code == "v" { "d" } else { code }
        let format = if code == "v" {
          if zero {
            "0" + width.to_owned()
          } else {
            ""
          }
        } else {
          spec
        }
        let raw = @moonnum.format_int(BigInt::from_int64(n), format + kind)
        if digits == 0 || code == "c" {
          raw
        } else {
          let prefix = if raw.has_prefix("-") ||
            raw.has_prefix("+") ||
            raw.has_prefix(" ") {
            1
          } else {
            0
          }
          raw[:prefix].to_owned() +
          "0".repeat((digits - raw.length() + prefix).max(0)) +
          raw[prefix:].to_owned()
        }
      }
      ("f" | "F" | "e" | "E" | "g" | "G", Number(n, ..)) if arg is Data(_) =>
        @moonnum.format_float(n, spec + precision.to_owned() + code)
      ("x" | "X", String(s)) => {
        let bytes = @utf8.encode(s)
        let hex = @hex.encode(
          bytes[:digits.unwrap_or(bytes.length()).min(bytes.length())],
        )
        if code == "X" {
          hex.to_upper()
        } else {
          hex
        }
      }
      ("v" | "s" | "q", String(s)) => {
        let s = if digits is Some(n) {
          String::from_iter(s.iter().take(n))
        } else {
          s
        }
        if code == "q" {
          Json::string(s).stringify()
        } else {
          s
        }
      }
      ("v", _) | ("t", True | False) => display(value)
      (_, Null) => "%!" + code + "(<nil>)"
      _ => "%!" + code + "(" + arg.kind() + "=" + display(value) + ")"
    }
    let pad = (if zero { "0" } else { " " }).repeat(
      (size - text.char_length()).max(0),
    )
    buf.write_string(if left { text + pad } else { pad + text })
  }
  buf.write_string(rest.to_owned())
  if !reordered && index < args.length() {
    let extras = args[index:]
      .iter()
      .map(arg => {
        if arg is Data(Null) {
          "<nil>"
        } else {
          arg.kind() + "=" + display(arg.json())
        }
      })
      .collect()
    buf.write_string("%!(EXTRA " + extras.join(", ") + ")")
  }
  buf.to_string()
}
