///|
priv enum Part {
  Text(String)
  Expr(Pipeline)
  Block(String, Pipeline, Array[Part], Array[Part])
}

///|
pub struct Template {
  priv parts : Array[Part]
}

///|
pub fn parse(source : String) -> Template raise {
  let (parts, end, _) = parse_block(source[:], 0)
  guard end == "" else { raise Failure("unexpected template terminator") }
  { parts, }
}

///|
/// Return the terminator that stopped this block and the text after it.
/// Only a dash next to whitespace is a trim marker. A negative number
/// starts an ordinary expression.
fn parse_block(
  input : StringView,
  depth : Int32,
) -> (Array[Part], StringView, StringView) raise {
  guard depth <= 64 else { raise Failure("template nesting too deep") }
  let parts = []
  let mut rest = input
  while rest.split_once("{{") is Some((prefix, actions)) {
    guard actions.split_once("}}") is Some((action, tail)) else {
      raise Failure("unterminated template action")
    }
    let left = action =~ re"^-[ \n\r\t]"
    let right = action =~ re"[ \n\r\t]-$"
    let text = if left { prefix.trim_end() } else { prefix }
    if !text.is_empty() {
      parts.push(Text(text.to_owned()))
    }
    let start = if left { 1 } else { 0 }
    let stop = action.length() - (if right { 1 } else { 0 })
    let token = action[start:stop].trim()
    rest = if right { tail.trim_start() } else { tail }
    if token is ("end" | "else") {
      return (parts, token, rest)
    }
    if token =~ ((re"^(range|if|with)" as op) + re"[ (\t\n]") {
      let arg = pipeline(token[op.length():].trim())
      let (body, stop, after) = parse_block(rest, depth + 1)
      let (fallback, end, tail) = if stop == "else" {
        parse_block(after, depth + 1)
      } else {
        ([], stop, after)
      }
      guard end == "end" else { raise Failure("missing template end") }
      parts.push(Block(op.to_owned(), arg, body, fallback))
      rest = tail
    } else if !token.has_prefix("/*") {
      parts.push(Expr(pipeline(token)))
    }
  }
  if !rest.is_empty() {
    parts.push(Text(rest.to_owned()))
  }
  (parts, "", "")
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
fn render_parts(parts : Array[Part], data : Json, ctx : Render) -> Unit raise {
  for part in parts {
    match part {
      Text(text) => ctx.out.write_string(ctx.plain(text))
      Expr(expr) => {
        let text = display(expr.eval(data, ctx).json())
        if expr.commands.last() is Some(("hyperlink", _)) {
          ctx.out.write_string(text)
        } else {
          ctx.out.write_string(ctx.plain(text))
        }
      }
      Block(op, expr, body, other) => {
        let item = expr.eval(data, ctx).json()
        if !truthy(item) {
          render_parts(other, data, ctx)
        } else if op == "range" {
          guard item is Array(rows) else {
            raise Failure("range expects a JSON array")
          }
          for row in rows {
            render_parts(body, row, ctx)
          }
        } else {
          render_parts(body, if op == "with" { item } else { data }, ctx)
        }
      }
    }
  }
}

///|
pub fn Template::render(
  self : Template,
  data : Json,
  escapes~ : Bool = false,
) -> String raise {
  let ctx : Render = { root: data, out: StringBuilder(), rows: [], escapes, }
  render_parts(self.parts, data, ctx)
  ctx.table()
  ctx.out.to_string()
}
