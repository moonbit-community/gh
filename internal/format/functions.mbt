///|
priv struct Render {
  definitions : Map[String, Array[Part]]
  calls : Int32
  scopes : Array[Map[String, Value]]
  color : Bool
  escapes : Bool
  out : StringBuilder
  rows : Array[Array[(String, Int32)]]
}

///|
fn Render::plain(self : Render, text : String) -> String {
  if self.escapes {
    text
  } else {
    text.replace_all(old="\u001b", new="")
  }
}

///|
fn Render::table(self : Render) -> Unit {
  let widths = []
  for row in self.rows {
    for i, value in row {
      if widths.length() == i {
        widths.push(0)
      }
      widths[i] = widths[i].max(value.1)
    }
  }
  for row in self.rows {
    for i, value in row {
      self.out.write_string(value.0)
      if i + 1 < row.length() {
        self.out.write_string(" ".repeat(widths[i] - value.1 + 2))
      }
    }
    self.out.write_char('\n')
  }
  self.rows.clear()
}

///|
fn truthy(item : Json) -> Bool {
  match item {
    Null | False | Number(0, ..) | String("") | Array([]) => false
    Object(fields) => !fields.is_empty()
    _ => true
  }
}

///|
fn Render::call(
  self : Render,
  name : String,
  values : Array[Value],
) -> Value raise {
  if name == "tablerow" {
    self.rows.push(
      values.map(value => {
        match value {
          Styled(text, ansi) => (ansi, @width.text_width(text).max(0))
          _ => {
            let text = self.plain(scalar(value.json()))
            (text, @width.text_width(text).max(0))
          }
        }
      }),
    )
    return Data(Json::string(""))
  }
  if name is ("autocolor" | "color") && values is [Data(String(style)), value] {
    let text = self.plain(scalar(value.json()))
    return if self.color {
      Styled(text, styled_text(style, text))
    } else {
      Data(Json::string(text))
    }
  }
  if name == "hyperlink" && values is [Data(String(url)), Data(String(label))] {
    guard !url
      .iter()
      .any(c => c.to_int() < 32 || (c.to_int() >= 127 && c.to_int() <= 159)) else {
      raise Failure("control character in hyperlink")
    }
    let text = if label.is_empty() {
      url
    } else {
      label.replace_all(old="\u001b", new="")
    }
    return Styled(
      text,
      "\u001b]8;;" + url + "\u001b\\" + text + "\u001b]8;;\u001b\\",
    )
  }
  if name == "printf" && values[:] is [Data(String(fmt)), .. args] {
    return Data(Json::string(printf(fmt, args)))
  }
  if name == "slice" && values[:] is [Data(item), .. bounds] {
    let size = match item {
      Array(rows) => rows.length()
      String(s) => @utf8.encode(s).length()
      _ => raise Failure("slice expects a string or array")
    }
    guard bounds.length() <= 2 else { raise Failure("too many slice indices") }
    let indices = [0, size]
    for i, bound in bounds {
      guard bound.integer() is Some(n) && n >= 0L && n <= size.to_int64() else {
        raise Failure("invalid slice index")
      }
      indices[i] = n.to_int()
    }
    let start = indices[0]
    let end = indices[1]
    guard start <= end else { raise Failure("invalid slice bounds") }
    if item is Array(rows) {
      return Data(Json::array(rows[start:end].to_owned()))
    }
    guard item is String(s) else { raise Failure("expected string") }
    return Data(Json::string(@utf8.decode(@utf8.encode(s)[start:end])))
  }
  if name == "index" && values[:] is [first, .. keys] {
    let mut item = first
    for k in keys {
      item = match (item.json(), k) {
        (Array(rows), _) if k.integer() is Some(n) &&
          n >= 0L &&
          n < rows.length().to_int64() => Data(rows[n.to_int()])
        (String(s), _) if k.integer() is Some(n) => {
          let bytes = @utf8.encode(s)
          guard n >= 0L && n < bytes.length().to_int64() else {
            raise Failure("invalid template index")
          }
          Octet(bytes[n.to_int()])
        }
        (Object(fields), Data(String(key))) =>
          Data(fields.get(key).unwrap_or(Json::null()))
        _ => raise Failure("invalid template index")
      }
    }
    return item
  }
  if name is ("eq" | "ne" | "lt" | "le" | "gt" | "ge") &&
    values[:] is [first, .. rest] {
    for other in rest {
      if (first is (Integer(_) | Octet(_)) && other is Data(Number(_, ..))) ||
        (other is (Integer(_) | Octet(_)) && first is Data(Number(_, ..))) {
        raise Failure("incompatible types for comparison")
      }
    }
  }
  let args = values.map(Value::json)
  if name == "len" {
    let n = match args[:] {
      [Array(a)] => a.length()
      [Object(m)] => m.length()
      [String(s)] => @utf8.encode(s).length()
      _ => raise Failure("len expects a collection or string")
    }
    return Integer(n.to_int64())
  }
  Data(self.apply(name, args))
}

///|
fn Render::apply(
  self : Render,
  name : String,
  args : Array[Json],
) -> Json raise {
  match (name, args[:]) {
    ("print" | "println" | "html" | "js" | "urlquery", _) => {
      let result = StringBuilder()
      for i, value in args {
        if i > 0 &&
          (
            name == "println" ||
            (!(args[i - 1] is String(_)) && !(value is String(_)))
          ) {
          result.write_char(' ')
        }
        result.write_string(
          if value is Null {
            "<nil>"
          } else {
            display(value)
          },
        )
      }
      let text = result.to_string()
      Json::string(
        match name {
          "println" => text + "\n"
          "urlquery" => @percent.encode(text).replace_all(old="%20", new="+")
          "html" =>
            text
            .replace_all(old="&", new="&amp;")
            .replace_all(old="<", new="&lt;")
            .replace_all(old=">", new="&gt;")
            .replace_all(old="'", new="&#39;")
            .replace_all(old="\"", new="&#34;")
            .replace_all(old="\u0000", new="�")
          "js" => {
            let out = StringBuilder()
            for c in text {
              if c is ('\\' | '\'' | '"') {
                out.write_char('\\')
                out.write_char(c)
              } else if c.to_int() < 32 ||
                c is ('<' | '>' | '&' | '=' | '\u2028' | '\u2029') {
                let code = c.to_int().to_string(radix=16).to_upper()
                out.write_string("\\u" + "0".repeat(4 - code.length()) + code)
              } else {
                out.write_char(c)
              }
            }
            out.to_string()
          }
          _ => text
        },
      )
    }
    ("join", [String(sep), Array(values)]) =>
      Json::string(values.map(scalar).join(sep))
    ("pluck", [String(key), Array(items)]) => {
      let rows = []
      for item in items {
        guard item is Object(m) else {
          raise Failure("pluck expects an array of objects")
        }
        rows.push(m.get(key).unwrap_or(Json::null()))
      }
      Json(rows)
    }
    ("not", [v]) => Json(!truthy(v))
    ("eq", [v, .. rest]) if !rest.is_empty() =>
      Json(rest.iter().any(x => x == v))
    ("ne", [v, w]) => Json(v != w)
    ("lt" | "le" | "gt" | "ge", [a, b]) => {
      let order = match (a, b) {
        (Number(x, ..), Number(y, ..)) => x.compare(y)
        (String(x), String(y)) => String::lexical_compare(x, y)
        _ => raise Failure("incompatible types for comparison")
      }
      Json(
        match name {
          "lt" => order < 0
          "le" => order <= 0
          "gt" => order > 0
          _ => order >= 0
        },
      )
    }
    ("replace", [String(old), String(new), String(value)]) =>
      Json::string(
        if old.is_empty() {
          new + value.iter().map(c => c.to_string() + new).collect().join("")
        } else {
          value.replace_all(old~, new~)
        },
      )
    ("contains", [String(needle), String(s)]) => Json(s.contains(needle))
    ("hasPrefix", [String(prefix), String(s)]) => Json(s.has_prefix(prefix))
    ("hasSuffix", [String(suffix), String(s)]) => Json(s.has_suffix(suffix))
    ("regexMatch", [String(pattern), String(s)]) =>
      Json(@regexp.compile(pattern).match_(s) is Some(_))
    ("truncate", [Number(_, ..), Null]) => Json::string("")
    ("truncate", [Number(n, ..), String(s)]) if n >= 0 =>
      Json::string(truncate(s, n))
    ("tablerender", []) => {
      self.table()
      Json::string("")
    }
    ("timeago", [String(s)]) => {
      let stamp = @date.of_isoformat(s)
        .epoch()
        .unwrap_or_error(Failure("missing timestamp offset"))
      Json::string(time_ago(@env.now().reinterpret_as_int64() / 1000L - stamp))
    }
    ("timefmt", [String(layout), String(time)]) => {
      let mut fmt = layout.replace_all(old="%", new="%%")
      for
        (token, directive) in [
          ("Z07:00", if time.has_suffix("Z") { "Z" } else { "%:z" }),
          ("-07:00", "%:z"),
          ("-0700", "%z"),
          ("MST", "%Z"),
          ("2006", "%Y"),
          ("January", "%B"),
          ("Jan", "%b"),
          ("Monday", "%A"),
          ("Mon", "%a"),
          ("01", "%m"),
          ("02", "%d"),
          ("15", "%H"),
          ("03", "%I"),
          ("04", "%M"),
          ("05", "%S"),
          ("06", "%y"),
          ("PM", "%p"),
          ("pm", "%P"),
          ("2", "%-d"),
          ("1", "%-m"),
          ("3", "%-I"),
          ("4", "%-M"),
          ("5", "%-S"),
        ] {
        fmt = fmt.replace_all(old=token, new=directive)
      }
      Json::string(@date.of_isoformat(time).strftime(fmt))
    }
    _ =>
      raise Failure("unknown template function or invalid arguments: " + name)
  }
}

///|
fn scalar(value : Json) -> String raise {
  match value {
    Null => ""
    Array(_) | Object(_) => raise Failure("expected a scalar template value")
    _ => display(value)
  }
}

///|
fn truncate(text : String, limit : Double) -> String {
  if @width.text_width(text).to_double() <= limit {
    return text
  }
  let suffix = if limit >= 5 { "..." } else { "" }
  let mut remaining = limit.to_int() - suffix.length()
  let buf = StringBuilder()
  for c in text {
    let size = @width.width(c).max(0)
    if size > remaining {
      break
    }
    remaining -= size
    buf.write_char(c)
  }
  buf.to_string() + suffix + " ".repeat(remaining)
}

///|
fn time_ago(seconds : Int64) -> String {
  for
    (unit, name) in [
      (31536000L, "year"),
      (2592000L, "month"),
      (86400L, "day"),
      (3600L, "hour"),
      (60L, "minute"),
    ] {
    if seconds >= unit {
      let n = seconds / unit
      return n.to_string() +
        " " +
        name +
        (if n == 1L { "" } else { "s" }) +
        " ago"
    }
  }
  "just now"
}
