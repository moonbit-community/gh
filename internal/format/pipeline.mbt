///|
/// gh decodes JSON numbers as float64, while template integer literals and
/// len results remain integers. This distinction is observable in printf.
priv enum Value {
  Data(Json)
  Integer(Int64)
}

///|
fn Value::json(self : Value) -> Json {
  match self {
    Data(value) => value
    Integer(n) => Json::number(n.to_double())
  }
}

///|
priv enum Argument {
  Path(String)
  Literal(Value)
  Nested(Pipeline)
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
      re"^(\u{22}(\\.|[^\u{22}\\])*\u{22}|`[^`]*`|[()|]|[^()| \n\t\r\u{22}`]+)" as token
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
      while words.get(pos) is Some(word) && word != "|" && word != ")" {
        pos += 1
        if word == "(" {
          args.push(Nested(parse_commands(depth + 1)))
          guard words.get(pos) == Some(")") else {
            raise Failure("missing template parenthesis")
          }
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
fn Pipeline::eval(self : Pipeline, data : Json, ctx : Render) -> Value raise {
  let mut prev = None
  for (name, args) in self.commands {
    let values = [
      for arg in args => {
        match arg {
          Path(path) => {
            let from_root = path.has_prefix("$")
            let mut item = if from_root { ctx.root } else { data }
            for key in path.trim_start(chars="$.").split(".") {
              if key.is_empty() {
                continue
              }
              guard item is Object(obj) else {
                raise Failure("expected a template object")
              }
              item = obj.get(key.to_owned()).unwrap_or(Json::null())
            }
            Data(item)
          }
          Literal(value) => value
          Nested(pipe) => pipe.eval(data, ctx)
        }
      }
    ]
    if prev is Some(value) {
      values.push(value)
    }
    prev = Some(
      if name.is_empty() {
        values[0]
      } else {
        ctx.call(name, values)
      },
    )
  }
  prev.unwrap()
}
