///|
async fn Context::expand(self : Context, text : String, path~ : Bool) -> String {
  let mut result = text
  if text.contains("{owner}") || text.contains("{repo}") {
    let repo = self.repository()
    result = result
      .replace_all(old="{owner}", new=repo.owner)
      .replace_all(old="{repo}", new=repo.name)
  }
  if text.contains("{branch}") {
    let branch = self.app.io.current_branch()
    result = result.replace_all(
      old="{branch}",
      new=if path { @http.percent_encode(branch) } else { branch },
    )
  }
  result
}

///|
async fn Context::typed(self : Context, text : String) -> Json {
  if text.strip_prefix("@") is Some(path) {
    return Json::string(@utf8.decode((self.app.io.read)(path.to_owned())))
  }
  match text {
    "true" => true
    "false" => false
    "null" => Json::null()
    _ => {
      if text =~ re"^-?(0|[1-9][0-9]*)$" {
        return @json.parse(text, preserve_number_repr=true)
      }
      Json::string(self.expand(text, path=false))
    }
  }
}

///|
fn field_path(key : StringView) -> Array[String] raise {
  let parts = key.split("[").collect()
  guard parts is [name, .. rest] &&
    !name.is_empty() &&
    !name.contains("]") &&
    parts.length() <= 64 else {
    raise Failure("invalid field name")
  }
  let path = [name.to_owned()]
  for part in rest {
    guard part.strip_suffix("]") is Some(segment) && !segment.contains("]") else {
      raise Failure("invalid bracket syntax")
    }
    path.push(segment.to_owned())
  }
  path
}

///|
/// A repeated key in an array of objects starts the next record.
fn insert_field(
  old : Json?,
  path : ArrayView[String],
  data : Json?,
) -> Json raise {
  match path {
    [] => {
      guard old is None else { raise Failure("duplicate field") }
      data.unwrap_or_error(Failure("expected key=value"))
    }
    ["", .. tail] => {
      let items = match old {
        Some(Array(a)) => a
        None => []
        _ => raise Failure("expected array field")
      }
      if tail.is_empty() {
        if data is Some(item) {
          items.push(item)
        }
      } else if items.last() is Some(Object(fields)) &&
        !fields.contains(tail[0]) {
        ignore(insert_field(items.last(), tail, data))
      } else {
        items.push(insert_field(None, tail, data))
      }
      Json::array(items)
    }
    [name, .. tail] => {
      let fields = match old {
        Some(Object(o)) => o
        None => {}
        _ => raise Failure("expected object field")
      }
      fields[name] = insert_field(fields.get(name), tail, data)
      Json::object(fields)
    }
  }
}

///|
async fn Context::fields(self : Context) -> Map[String, Json] {
  let fields : Map[String, Json] = Map([])
  for option in ["raw-field", "field"] {
    for field in self.args.values(option) {
      let (key, data) = match field.split_once("=") {
        Some((key, text)) =>
          (
            key,
            Some(
              if option == "field" {
                self.typed(text.to_owned())
              } else {
                Json::string(text.to_owned())
              },
            ),
          )
        None => (field[:], None)
      }
      ignore(insert_field(Some(Json::object(fields)), field_path(key), data))
    }
  }
  fields
}

///|
fn query_fields(
  request : @http.Request,
  key : String,
  data : Json,
) -> @http.Request {
  match data {
    Object(obj) =>
      obj
      .iter()
      .fold(init=request, fn(req, entry) {
        let (name, child) = entry
        query_fields(
          req,
          if key.is_empty() {
            name
          } else {
            "\{key}[\{name}]"
          },
          child,
        )
      })
    Array(arr) =>
      arr.fold(init=request, fn(req, item) {
        query_fields(req, key + "[]", item)
      })
    String(text) => request.query(key, text)
    _ => request.query(key, data.stringify())
  }
}

///|
fn graphql_body(fields : Map[String, Json]) -> Json {
  let body : Map[String, Json] = Map([])
  let variables : Map[String, Json] = Map([])
  for key, v in fields {
    if key is ("query" | "operationName") {
      body[key] = v
    } else {
      variables[key] = v
    }
  }
  if !variables.is_empty() {
    body["variables"] = Json::object(variables)
  }
  Json::object(body)
}
