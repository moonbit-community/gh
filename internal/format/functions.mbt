///|
priv struct Render {
  root : Json
  escapes : Bool
  out : StringBuilder
  rows : Array[Array[String]]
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
      widths[i] = widths[i].max(@width.text_width(value).max(0))
    }
  }
  for row in self.rows {
    for i, value in row {
      self.out.write_string(value)
      if i + 1 < row.length() {
        self.out.write_string(
          " ".repeat(widths[i] - @width.text_width(value).max(0) + 2),
        )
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
  if name == "printf" && values[:] is [Data(String(fmt)), .. args] {
    return Data(Json::string(printf(fmt, args)))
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
    ("print", _) => Json::string(args.map(display).join(""))
    ("println", _) => Json::string(args.map(display).join(" ") + "\n")
    ("index", [first, .. keys]) => {
      let mut next = first
      for k in keys {
        next = match (next, k) {
          (Array(a), Number(n, ..)) if n >= 0 && n < a.length().to_double() =>
            a[n.to_int()]
          (Object(m), String(k)) => m.get(k).unwrap_or(Json::null())
          _ => raise Failure("invalid template index")
        }
      }
      next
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
    ("and", _) | ("or", _) if !args.is_empty() => {
      for v in args {
        if truthy(v) == (name == "or") {
          return v
        }
      }
      args.last().unwrap()
    }
    ("contains", [String(needle), String(s)]) => Json(s.contains(needle))
    ("hasPrefix", [String(prefix), String(s)]) => Json(s.has_prefix(prefix))
    ("hasSuffix", [String(suffix), String(s)]) => Json(s.has_suffix(suffix))
    ("regexMatch", [String(pattern), String(s)]) =>
      Json(@regexp.compile(pattern).match_(s) is Some(_))
    ("autocolor" | "color", [String(_), value]) => Json::string(scalar(value))
    ("truncate", [Number(_, ..), Null]) => Json::string("")
    ("truncate", [Number(n, ..), String(s)]) if n >= 0 =>
      Json::string(truncate(s, n))
    ("tablerow", _) => {
      self.rows.push(args.map(value => self.plain(scalar(value))))
      Json::string("")
    }
    ("tablerender", []) => {
      self.table()
      Json::string("")
    }
    ("hyperlink", [String(url), String(label)]) => {
      guard !url
        .iter()
        .any(c => c.to_int() < 32 || (c.to_int() >= 127 && c.to_int() <= 159)) else {
        raise Failure("control character in hyperlink")
      }
      let text = if label.is_empty() { url } else { label }
      Json::string(
        "\u001b]8;;" +
        url +
        "\u001b\\" +
        text.replace_all(old="\u001b", new="") +
        "\u001b]8;;\u001b\\",
      )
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
