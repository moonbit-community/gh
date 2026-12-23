///|
/// gh decodes JSON numbers as float64, while template integer literals and
/// len results remain integers. This distinction is observable in printf.
priv enum Value {
  Data(Json)
  Integer(Int64)
  Octet(Byte)
  Styled(String, String)
}

///|
fn Value::integer(self : Value) -> Int64? {
  match self {
    Integer(n) => Some(n)
    Octet(b) => Some(b.to_int().to_int64())
    _ => None
  }
}

///|
fn Value::json(self : Value) -> Json {
  match self {
    Data(value) => value
    Styled(plain, _) => Json::string(plain)
    Octet(n) => Json(n.to_int())
    Integer(n) => Json::number(n.to_double())
  }
}

///|
priv enum Argument {
  Path(String)
  Literal(Value)
  Nested(Pipeline, String)
}

///|
priv struct Pipeline {
  commands : Array[(String, Array[Argument])]
}

///|
/// Keep quoted strings intact. A literal space, pipe or parenthesis in a
/// printf format must not split the enclosing command.
fn tokens(input : StringView) -> Array[String] raise {
  let result = []
  let mut rest = input
  while !rest.is_empty() {
    rest = rest.trim_start()
    if rest.is_empty() {
      break
    }
    guard rest =~ (
      re"^(\u{22}(\\.|[^\u{22}\\])*\u{22}|`[^`]*`|\)\.[a-zA-Z0-9_.]+|[()|]|[^()| \n\t\r\u{22}`]+)" as token
    ) else {
      raise Failure("invalid template argument")
    }
    result.push(token.to_owned())
    rest = rest[token.length():]
  }
  result
}

///|
fn pipeline(source : StringView) -> Pipeline raise {
  let words = tokens(source)
  let mut pos = 0
  fn parse_commands(depth : Int32) -> Pipeline raise {
    guard depth <= 64 else {
      raise Failure("template expression nesting too deep")
    }
    let commands = []
    for ;; {
      let mut name = ""
      let args = []
      while words.get(pos) is Some(word) && word != "|" && !word.has_prefix(")") {
        pos += 1
        if word == "(" {
          let inner = parse_commands(depth + 1)
          guard words.get(pos) is Some(stop) && stop.has_prefix(")") else {
            raise Failure("missing template parenthesis")
          }
          args.push(Nested(inner, stop[1:].to_owned()))
          pos += 1
        } else if word.has_prefix(".") || word.has_prefix("$") {
          args.push(Path(word))
        } else if word.has_prefix("`") {
          args.push(
            Literal(Data(Json::string(word[1:word.length() - 1].to_owned()))),
          )
        } else if word == "nil" {
          args.push(Literal(Data(Json::null())))
        } else if word =~ re"^-?[0-9]+$" {
          args.push(Literal(Integer(@string.parse_int64(word))))
        } else if word.has_prefix("\"") ||
          word is ("true" | "false") ||
          word =~ re"^-?[0-9]" {
          args.push(Literal(Data(@json.parse(word))))
        } else if args.is_empty() && name.is_empty() {
          name = word
        } else {
          raise Failure("invalid template argument: " + word)
        }
      }
      guard !name.is_empty() || (args.length() == 1 && commands.is_empty()) else {
        raise Failure("invalid template command")
      }
      commands.push((name, args))
      if words.get(pos) != Some("|") {
        break
      }
      pos += 1
    }
    { commands, }
  }
  let result = parse_commands(0)
  guard pos == words.length() else {
    raise Failure("unexpected template parenthesis")
  }
  result
}

///|
priv struct Expression {
  names : Array[String]
  assign : Bool
  pipe : Pipeline
}

///|
fn expression(source : StringView, range~ : Bool = false) -> Expression raise {
  if source =~ (
      (re"^\$[a-zA-Z_0-9]+([ \n\t\r]*,[ \n\t\r]*\$[a-zA-Z_0-9]+)?" as names) +
      re"[ \n\t\r]*" +
      (re":?=" as operator) +
      (re"(.|\n)*" as value)
    ) {
    let names = names.split(",").map(n => n.trim().to_owned()).collect()
    guard range || names.length() == 1 else {
      raise Failure("too many declarations")
    }
    { names, assign: operator == "=", pipe: pipeline(value), }
  } else {
    { names: [], assign: false, pipe: pipeline(source), }
  }
}

///|
fn Render::scope(self : Render, name : String) -> Map[String, Value] raise {
  for scope in self.scopes.rev_iter() {
    if scope.contains(name) {
      return scope
    }
  }
  raise Failure("undefined variable " + name)
}

///|
fn Expression::bind(
  self : Expression,
  ctx : Render,
  value : Value,
  index? : Value,
) -> Unit raise {
  for i, name in self.names {
    let scope = if self.assign {
      ctx.scope(name)
    } else {
      ctx.scopes.last().unwrap()
    }
    scope[name] = if i == 0 { index.unwrap_or(value) } else { value }
  }
}

///|
fn Value::fields(self : Value, path : StringView) -> Value raise {
  let mut item = self
  for key in path.split(".") {
    if key.is_empty() {
      continue
    }
    match item {
      Data(Object(obj)) =>
        item = Data(obj.get(key.to_owned()).unwrap_or(Json::null()))
      Data(Null) => return item
      _ => raise Failure("expected a template object")
    }
  }
  item
}

///|
fn Argument::eval(self : Argument, data : Value, ctx : Render) -> Value raise {
  match self {
    Path(path) if path.has_prefix("$") => {
      let (varname, fields) = path.split_once(".").unwrap_or((path[:], ""))
      let key = varname.to_owned()
      ctx.scope(key)[key].fields(fields)
    }
    Path(path) => data.fields(path[:])
    Literal(value) => value
    Nested(pipe, fields) => pipe.eval(data, ctx).fields(fields[:])
  }
}

///|
fn Pipeline::eval(self : Pipeline, data : Value, ctx : Render) -> Value raise {
  let mut prev : Value? = None
  for (name, args) in self.commands {
    let values = []
    let logic = name is ("and" | "or")
    for arg in args {
      let value = arg.eval(data, ctx)
      values.push(value)
      if logic && truthy(value.json()) == (name == "or") {
        break
      }
    } nobreak {
      if prev is Some(value) {
        values.push(value)
      }
    }
    prev = Some(
      if name.is_empty() {
        values[0]
      } else if logic && !values.is_empty() {
        values.last().unwrap()
      } else {
        ctx.call(name, values)
      },
    )
  }
  prev.unwrap()
}
