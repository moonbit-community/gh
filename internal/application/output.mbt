///|
priv enum Filter {
  Jq(@jq.Query)
  Template(@format.Template)
}

///|
fn output_filter(args : @cli.Arguments) -> Filter? raise {
  if args.value("jq") is Some(expr) && !expr.is_empty() {
    return Some(
      Jq(@jq.parse(expr) catch { _ => raise Failure("invalid jq expression") }),
    )
  }
  if args.value("template") is Some(expr) && !expr.is_empty() {
    return Some(Template(@format.parse(expr)))
  }
  None
}

///|
async fn Application::color_enabled(self : Application) -> Bool {
  let env = self.io.env
  if !(env("CLICOLOR_FORCE").unwrap_or("") is ("" | "0")) {
    return true
  }
  env("NO_COLOR").unwrap_or("").is_empty() &&
  env("CLICOLOR") != Some("0") &&
  (!env("GH_FORCE_TTY").unwrap_or("").is_empty() || (self.io.terminal)(1))
}

///|
async fn Application::json(
  self : Application,
  data : Json,
  query : Filter?,
  escapes~ : Bool = false,
) -> Unit {
  if query is Some(Template(template)) {
    self.io.print(template.render(data, escapes~, color=self.color_enabled()))
  } else if query is Some(Jq(query)) {
    let results = query.eval_all(data) catch {
      _ => raise Failure("jq evaluation failed")
    }
    for result in results {
      let text = match result {
        String(s) => s
        _ => result.stringify()
      }
      self.io.print(
        (if escapes { text } else { text.replace_all(old="\u001b", new="") }) +
        "\n",
      )
    }
  } else {
    self.io.print(data.stringify() + "\n")
  }
}

///|
fn select_fields(data : Json, keys : Array[String]) -> Json raise {
  guard data is Object(obj) else { raise Failure("expected an object") }
  let selected : Map[String, Json] = Map([])
  for key in keys {
    selected[key] = obj
      .get(key)
      .unwrap_or_error(Failure("unknown JSON field: " + key))
  }
  Json::object(selected)
}

///|
async fn Context::show(
  self : Context,
  data : Json,
  render : (Json) -> String,
) -> Unit {
  let fields = self.args.csv("json")
  if !fields.is_empty() {
    let subset = match data {
      Array(rows) => Json::array(rows.map(row => select_fields(row, fields)))
      _ => select_fields(data, fields)
    }
    self.app.json(subset, output_filter(self.args))
    return
  }
  let items = match data {
    Array(rows) => rows
    _ => [data]
  }
  for row in items {
    self.app.io.print(render(row).replace_all(old="\u001b", new="") + "\n")
  }
}

///|
fn clean(text : String) -> String {
  text
  .replace_all(old="\u001b", new="")
  .replace_all(old="\t", new=" ")
  .replace_all(old="\r", new=" ")
  .replace_all(old="\n", new=" ")
}

///|
fn columns(values : Array[String]) -> String {
  values.map(clean).join("\t")
}

///|
fn names(list : Json, key : String) -> String {
  if list is Array(items) {
    items.map(item => @ops.text(item, key)).join(", ")
  } else {
    ""
  }
}

///|
fn common_fields(data : Json) -> Map[String, Json] {
  let result : Map[String, Json] = Map([])
  if data is Object(fields) {
    for name, field in fields {
      let parts = name.split("_").collect()
      if parts is [first, .. rest] {
        let key = StringBuilder()
        key.write_stringview(first)
        for word in rest {
          if word.is_empty() {
            continue
          }
          key.write_stringview(word[:1].to_upper())
          key.write_stringview(word[1:])
        }
        result[key.to_string()] = field
      }
    }
  }
  if result.get("htmlUrl") is Some(url) {
    result["url"] = url
  }
  result
}
