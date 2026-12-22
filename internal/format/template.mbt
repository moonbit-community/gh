///|
priv enum Part {
  Text(String)
  Expr(String)
  Block(String, String, Array[Part], Array[Part])
}

///|
pub struct Template {
  priv parts : Array[Part]
}

///|
pub fn parse(source : String) -> Template raise {
  let (parts, tail) = parse_block(source[:], 0)
  guard tail.is_empty() else { raise Failure("unexpected template terminator") }
  { parts, }
}

///|
fn parse_block(
  input : StringView,
  depth : Int32,
) -> (Array[Part], StringView) raise {
  guard depth <= 64 else { raise Failure("template nesting too deep") }
  let parts = []
  let mut rest = input
  while rest.split_once("{{") is Some((prefix, actions)) {
    guard actions.split_once("}}") is Some((action, tail)) else {
      raise Failure("unterminated template action")
    }
    if !prefix.is_empty() {
      parts.push(Text(prefix.to_owned()))
    }
    let token = action.trim()
    if token is ("end" | "else") {
      return (parts, rest[prefix.length():])
    }
    if token.split_once(" ") is Some((op, arg)) &&
      op is ("range" | "if" | "with") {
      let (body, after_body) = parse_block(tail, depth + 1)
      guard after_body.split_once("}}") is Some((stop, after)) else {
        raise Failure("missing template end")
      }
      let (fallback, end) = if stop[2:].trim() == "else" {
        let (other, after_other) = parse_block(after, depth + 1)
        guard after_other.split_once("}}") is Some((last, final_tail)) &&
          last[2:].trim() == "end" else {
          raise Failure("missing template end")
        }
        (other, final_tail)
      } else {
        ([], after)
      }
      parts.push(Block(op.to_owned(), arg.trim().to_owned(), body, fallback))
      rest = end
    } else {
      parts.push(Expr(token.to_owned()))
      rest = tail
    }
  }
  if !rest.is_empty() {
    parts.push(Text(rest.to_owned()))
  }
  (parts, "")
}

///|
fn display(value : Json) -> String {
  match value {
    String(s) => s
    Null => "<no value>"
    _ => value.stringify()
  }
}

///|
fn resolve(expr : String, data : Json) -> Json raise {
  if expr == "." {
    return data
  }
  if expr.has_prefix("\"") {
    return @json.parse(expr) catch {
      _ => raise Failure("invalid quoted template string")
    }
  }
  if expr.strip_prefix("len ") is Some(path) {
    return match resolve(path.trim().to_owned(), data) {
      Array(a) => Json(a.length())
      Object(m) => Json(m.length())
      String(s) => Json(s.length())
      _ => raise Failure("len expects a collection or string")
    }
  }
  guard expr.strip_prefix(".") is Some(path) && !path.contains_any(chars=" |\t") else {
    raise Failure("unsupported template expression")
  }
  let mut result = data
  for key in path.split(".") {
    guard result is Object(fields) && fields.get(key.to_owned()) is Some(v) else {
      return Json::null()
    }
    result = v
  }
  result
}

///|
fn render_parts(
  parts : Array[Part],
  data : Json,
  out : StringBuilder,
) -> Unit raise {
  for part in parts {
    match part {
      Text(text) => out.write_string(text)
      Expr(expr) => out.write_string(display(resolve(expr, data)))
      Block(op, expr, body, other) => {
        let item = resolve(expr, data)
        let empty = match item {
          Null | False | Number(0, ..) | String("") | Array([]) => true
          Object(fields) => fields.is_empty()
          _ => false
        }
        if empty {
          render_parts(other, data, out)
        } else if op == "range" {
          guard item is Array(rows) else {
            raise Failure("range expects a JSON array")
          }
          for row in rows {
            render_parts(body, row, out)
          }
        } else {
          render_parts(body, if op == "with" { item } else { data }, out)
        }
      }
    }
  }
}

///|
pub fn Template::render(self : Template, data : Json) -> String raise {
  let out = StringBuilder()
  render_parts(self.parts, data, out)
  out.to_string()
}
