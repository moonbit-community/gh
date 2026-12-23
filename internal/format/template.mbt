///|
priv enum Part {
  Text(String)
  Invoke(String, Pipeline?)
  Control(LoopControl)
  Expr(Expression)
  Block(String, Expression, Array[Part], Array[Part])
}

///|
priv suberror LoopControl {
  Break
  Continue
}

///|
pub struct Template {
  priv definitions : Map[String, Array[Part]]
  priv parts : Array[Part]
}

///|
pub fn parse(source : String) -> Template raise {
  let definitions = Map([])
  let (parts, end, _) = parse_block(source[:], 0, definitions, false)
  guard end == "" else { raise Failure("unexpected template terminator") }
  check_scope(parts, ["$"])
  for _, body in definitions {
    check_scope(body, ["$"])
  }
  { parts, definitions, }
}

///|
/// Return the terminator that stopped this block and the text after it.
/// Only a dash next to whitespace is a trim marker. A negative number
/// starts an ordinary expression.
fn parse_block(
  input : StringView,
  depth : Int32,
  definitions : Map[String, Array[Part]],
  in_range : Bool,
) -> (Array[Part], StringView, StringView) raise {
  guard depth <= 64 else { raise Failure("template nesting too deep") }
  let parts = []
  let mut rest = input
  while rest.split_once("{{") is Some((prefix, actions)) {
    guard action_end(actions) is Some((action, tail)) else {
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
    if token is ("end" | "else") || token =~ re"^else[ \n\t\r]+" {
      return (parts, token, rest)
    }
    if token is ("break" | "continue") {
      guard in_range else { raise Failure("loop control outside range") }
      parts.push(Control(if token == "break" { Break } else { Continue }))
    } else if token =~ (
        (re"^(define|template|block)" as keyword) +
        re"[ \t\r\n]+" +
        (re"\u{22}(\\.|[^\u{22}\\])*\u{22}" as quoted)
      ) {
      guard @json.parse(quoted) is String(name) else {
        raise Failure("invalid template name")
      }
      let arg = token.after(quoted).unwrap_or("").trim()
      if keyword != "template" {
        guard (keyword == "block" || (depth == 0 && arg.is_empty())) &&
          !definitions.contains(name) else {
          raise Failure("invalid template definition " + name)
        }
        let (body, stop, tail) = parse_block(
          rest,
          depth + 1,
          definitions,
          false,
        )
        guard stop == "end" else { raise Failure("missing template end") }
        definitions[name] = body
        rest = tail
      }
      if keyword != "define" {
        parts.push(
          Invoke(name, if arg.is_empty() { None } else { Some(pipeline(arg)) }),
        )
      }
    } else if token =~ re"^(range|if|with)[ (\t\n]" {
      let (block, after) = parse_control(
        token,
        rest,
        depth + 1,
        definitions,
        in_range,
      )
      parts.push(block)
      rest = after
    } else if !token.has_prefix("/*") {
      parts.push(Expr(expression(token)))
    }
  }
  if !rest.is_empty() {
    parts.push(Text(rest.to_owned()))
  }
  (parts, "", "")
}

///|
/// A Go string, raw string or comment can itself contain the closing delimiter.
fn action_end(input : StringView) -> (StringView, StringView)? {
  if input =~ (re"^(-[ \n\r\t]+)?/\*" as start) {
    guard input[start.length():].split_once("*/") is Some((body, after)) else {
      return None
    }
    let n = start.length() + body.length() + 2
    guard after =~ ((re"^[ \n\r\t]*-?" as trim) + re"\}\}") else { return None }
    let end = n + trim.length()
    return Some((input[:end], input[end + 2:]))
  }
  let mut quote = 0
  let mut escape = false
  for i in 0..<input.length() {
    let c = input[i].to_int()
    if escape {
      escape = false
    } else if quote != 0 {
      if c == quote {
        quote = 0
      } else if quote == 34 && c == 92 {
        escape = true
      }
    } else if c == 34 || c == 96 {
      quote = c
    } else if c == 125 && i + 1 < input.length() && input[i + 1] == 125 {
      return Some((input[:i], input[i + 2:]))
    }
  }
  None
}

///|
fn parse_control(
  token : StringView,
  rest : StringView,
  depth : Int32,
  definitions : Map[String, Array[Part]],
  in_range : Bool,
) -> (Part, StringView) raise {
  guard token =~ (re"^(range|if|with)" as op) else {
    raise Failure("invalid control")
  }
  let arg = expression(token[op.length():].trim(), range=op == "range")
  let (body, stop, after) = parse_block(
    rest,
    depth,
    definitions,
    in_range || op == "range",
  )
  let (fallback, end, tail) = if stop == "else" {
    parse_block(after, depth, definitions, in_range)
  } else if stop.has_prefix("else") &&
    op != "range" &&
    stop[4:].trim().has_prefix(op) {
    let (nested, tail) = parse_control(
      stop[4:].trim(),
      after,
      depth + 1,
      definitions,
      in_range,
    )
    ([nested], "end", tail)
  } else {
    ([], stop, after)
  }
  guard end == "end" else { raise Failure("missing template end") }
  (Block(op.to_owned(), arg, body, fallback), tail)
}

///|
fn display(value : Json) -> String {
  match value {
    String(s) => s
    Null => "<no value>"
    Array(rows) => "[" + rows.map(display).join(" ") + "]"
    Object(fields) => {
      let keys = fields.keys().collect()
      keys.sort_by(String::lexical_compare)
      "map[" + keys.map(k => k + ":" + display(fields[k])).join(" ") + "]"
    }
    _ => value.stringify()
  }
}

///|
fn render_parts(parts : Array[Part], data : Value, ctx : Render) -> Unit raise {
  for part in parts {
    match part {
      Text(text) => ctx.out.write_string(ctx.plain(text))
      Control(flow) => raise flow
      Invoke(name, expr) => {
        guard ctx.calls < 64 else {
          raise Failure("template recursion too deep")
        }
        let body = ctx.definitions
          .get(name)
          .unwrap_or_error(Failure("undefined template " + name))
        let dot = if expr is Some(pipe) {
          pipe.eval(data, ctx)
        } else {
          Data(Json::null())
        }
        let sub = { ..ctx, scopes: [{ "$": dot }], calls: ctx.calls + 1, }
        render_parts(body, dot, sub)
      }
      Expr(expr) => {
        let value = expr.pipe.eval(data, ctx)
        if !expr.names.is_empty() {
          expr.bind(ctx, value)
          continue
        }
        match value {
          Styled(_, ansi) => ctx.out.write_string(ansi)
          _ => ctx.out.write_string(ctx.plain(display(value.json())))
        }
      }
      Block(op, expr, body, other) => {
        ctx.scopes.push({})
        defer ignore(ctx.scopes.pop())
        let value = expr.pipe.eval(data, ctx)
        let item = value.json()
        if op != "range" || !truthy(item) {
          expr.bind(ctx, value)
          if !truthy(item) {
            render_parts(other, data, ctx)
          } else {
            render_parts(body, if op == "with" { value } else { data }, ctx)
          }
          continue
        }
        fn each(index : Value, row : Value) -> Unit raise {
          ctx.scopes.push({})
          defer ignore(ctx.scopes.pop())
          expr.bind(ctx, row, index~)
          render_parts(body, row, ctx) catch {
            Continue => ()
            e => raise e
          }
        }
        try {
          match value {
            Data(Array(rows)) =>
              for i, row in rows {
                each(Integer(i.to_int64()), Data(row))
              }
            Data(Object(fields)) => {
              let keys = fields.keys().collect()
              keys.sort_by(String::lexical_compare)
              for key in keys {
                each(Data(Json::string(key)), Data(fields[key]))
              }
            }
            Integer(n) if expr.names.length() <= 1 => {
              if n < 0L {
                render_parts(other, data, ctx)
              }
              for i = 0L; i < n; i = i + 1L {
                each(Integer(i), Integer(i))
              }
            }
            _ => raise Failure("range expects a collection or integer")
          }
        } catch {
          Break => ()
          e => raise e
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
  color~ : Bool = false,
) -> String raise {
  let ctx : Render = {
    definitions: self.definitions,
    calls: 0,
    scopes: [{ "$": Data(data) }],
    out: StringBuilder(),
    rows: [],
    color,
    escapes,
  }
  render_parts(self.parts, Data(data), ctx)
  ctx.table()
  ctx.out.to_string()
}

///|
/// Variable references are resolved when the template is parsed, including
/// branches skipped at render time. A definition only inherits its own root.
fn Pipeline::check_scope(self : Pipeline, names : Array[String]) -> Unit raise {
  for (_, args) in self.commands {
    for arg in args {
      match arg {
        Path(path) if path.has_prefix("$") => {
          let name = path
            .split_once(".")
            .map(pair => pair.0.to_owned())
            .unwrap_or(path)
          guard names.contains(name) else {
            raise Failure("undefined variable " + name)
          }
        }
        Nested(pipe, _) => pipe.check_scope(names)
        _ => ()
      }
    }
  }
}

///|
fn check_scope(parts : Array[Part], names : Array[String]) -> Unit raise {
  for part in parts {
    match part {
      Invoke(_, Some(pipe)) => pipe.check_scope(names)
      Expr(expr) => {
        expr.pipe.check_scope(names)
        if !expr.assign {
          names.append(expr.names)
        }
      }
      Block(_, expr, body, other) => {
        expr.pipe.check_scope(names)
        check_scope(body, [..names, ..expr.names])
        check_scope(other, [..names, ..expr.names])
      }
      _ => ()
    }
  }
}
