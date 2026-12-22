///|
priv enum Filter {
  Jq(@jq.Query)
  Template(@format.Template)
}

///|
fn output_filter(args : @cli.Arguments) -> Filter? raise {
  if args.value("template") is Some(expr) {
    return Some(Template(@format.parse(expr)))
  }
  args
  .value("jq")
  .map(expr => {
    Jq(@jq.parse(expr) catch { _ => raise Failure("invalid jq expression") })
  })
}

///|
async fn Application::json(
  self : Application,
  data : Json,
  query : Filter?,
  escapes~ : Bool = false,
) -> Unit {
  if query is Some(Template(template)) {
    let text = template.render(data)
    self.io.print(
      if escapes {
        text
      } else {
        text.replace_all(old="\u001b", new="")
      },
    )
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
