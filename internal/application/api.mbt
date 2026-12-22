///|
fn api_headers(args : @cli.Arguments) -> @http.Headers raise {
  let mut headers = @http.Headers::empty()
  for raw in args.values("header") {
    guard raw.split_once(":") is Some((key, v)) else {
      raise Failure("expected header in name:value format")
    }
    if key.to_lower() is ("host" | "content-length" | "transfer-encoding") {
      raise Failure("reserved HTTP header")
    }
    headers = headers.add(key.to_owned(), v.trim().to_owned())
  }
  let accept = []
  for raw in args.values("preview") {
    for preview in raw.split(",") {
      let name = preview.strip_suffix("-preview").unwrap_or(preview)
      accept.push("application/vnd.github.\{name}-preview+json")
    }
  }
  if !accept.is_empty() {
    headers = headers.add("Accept", accept.join(", "))
  }
  headers.validate() catch {
    _ => raise Failure("invalid HTTP header")
  }
  headers
}

///|
fn next_cursor(json : Json) -> String? raise {
  match json {
    { "pageInfo": { "hasNextPage": true, "endCursor": String(cursor), .. }, .. } =>
      Some(cursor)
    { "pageInfo": { "hasNextPage": true, .. }, .. } =>
      raise Failure("missing GraphQL endCursor")
    Object(obj) => {
      for _, child in obj {
        if next_cursor(child) is Some(c) {
          return Some(c)
        }
      }
      None
    }
    Array(items) => {
      for child in items {
        if next_cursor(child) is Some(c) {
          return Some(c)
        }
      }
      None
    }
    _ => None
  }
}

///|
async fn Context::api(self : Context) -> Unit {
  let args = self.args
  let path = self.expand(args.required("endpoint"), path=true)
  let graphql = path == "graphql"
  let paginate = args.flag("paginate")
  let slurp = args.flag("slurp")
  if slurp && !paginate {
    raise Failure("--paginate required when passing --slurp")
  }
  let has_jq = args.value("jq") is Some(_)
  let has_template = args.value("template") is Some(_)
  if slurp && (has_jq || has_template) {
    raise Failure("--slurp is not supported with --jq or --template")
  }
  if [has_jq, has_template, args.flag("silent"), args.flag("verbose")]
    .filter(b => b)
    .length() >
    1 {
    raise Failure(
      "only one of --template, --jq, --silent or --verbose may be used",
    )
  }
  let filter = output_filter(args)
  let input = args.value("input")
  let has_body = input is Some(_) ||
    args.value("field") is Some(_) ||
    args.value("raw-field") is Some(_)
  let verb = args
    .value("method")
    .map(s => s.to_upper())
    .unwrap_or(if has_body { "POST" } else { "GET" })
  if paginate && (input is Some(_) || (!graphql && verb != "GET")) {
    raise Failure("--paginate requires GET or GraphQL without --input")
  }
  let headers = api_headers(args)
  let lifetime = args.value("cache").map(cache_duration)
  if lifetime is Some(_) && (verb != "GET" || input is Some(_)) {
    raise Failure("--cache requires a GET request without --input")
  }
  let fields = self.fields()
  let mut req = @http.Request::new(@http.Method::parse(verb), path)
  if verb == "GET" || input is Some(_) {
    req = query_fields(req, "", Json::object(fields))
  }
  if paginate && !graphql && !req.url.contains("per_page=") {
    req = req.query("per_page", "100")
  }
  if input is Some(file) {
    req = { ..req, body: Bytes((self.app.io.read)(file)), }
  } else if !fields.is_empty() && verb != "GET" {
    req = req.body_json(
      if graphql {
        graphql_body(fields)
      } else {
        Json::object(fields)
      },
    )
  }
  let mut array_open = false
  let mut comma = false
  let visited : Map[String, Bool] = Map([])
  for ;; {
    let mut combined = req.headers
    for entry in headers.iter() {
      let (name, v) = entry
      if name.to_lower() == "content-type" {
        combined = combined.remove(name)
      }
      combined = combined.add(name, v)
    }
    if args.flag("verbose") {
      (self.app.io.stderr)(
        "> \{verb} \{self.client.host} (\{if graphql {"GraphQL"} else {"REST"}})\n",
      )
    }
    let request = { ..req, headers: combined, }
    let reply = match lifetime {
      Some(ms) => self.client.cached_get(request, self.app.cache, ms)
      None => self.client.send(request)
    }
    if args.flag("verbose") {
      (self.app.io.stderr)(
        "< HTTP \{reply.status} \{@http.reason_phrase(reply.status)} (\{reply.bytes.length()} bytes)\n",
      )
    }
    if args.flag("include") {
      self.app.io.print(
        "HTTP/1.1 \{reply.status} \{@http.reason_phrase(reply.status)}\r\n",
      )
      for entry in reply.headers.iter() {
        let (key, v) = entry
        self.app.io.print("\{key}: \{v}\r\n")
      }
      self.app.io.print("\r\n")
    }
    if !args.flag("silent") {
      if reply.status < 300 &&
        (
          slurp ||
          (
            paginate &&
            !graphql &&
            !args.flag("include") &&
            filter is None &&
            reply.bytes is [91, ..]
          )
        ) {
        // Stream array pages without retaining earlier responses. A slurped
        // page is one element, whereas ordinary REST arrays share brackets.
        let page = reply.json()
        let chunk = if slurp {
          [page]
        } else if page is Array(items) {
          items
        } else {
          raise Failure("expected an array page")
        }
        if !array_open {
          self.app.io.print("[")
          array_open = true
        }
        if !chunk.is_empty() {
          let text = Json::array(chunk).stringify()
          if comma {
            self.app.io.print(",")
          }
          self.app.io.print(text[1:text.length() - 1].to_owned())
          comma = true
        }
      } else if reply.status >= 400 || filter is None {
        let raw = if reply.status >= 400 || graphql {
          try @utf8.decode(reply.bytes) catch {
            _ => reply.bytes
          } noraise {
            text => @utf8.encode(self.client.redact(text))
          }
        } else {
          reply.bytes
        }
        let binary = reply.headers
          .get("Content-Type")
          .unwrap_or("")
          .has_prefix("application/octet-stream") ||
          raw.iter().any(b => b == 0)
        if !binary &&
          !args.flag("allow-escape-sequences") &&
          raw.iter().any(b => b == 27) {
          raise Failure(
            "the response contains terminal escape sequences; use --allow-escape-sequences to output it",
          )
        } else {
          (self.app.io.stdout)(raw)
        }
      } else {
        self.app.json(
          reply.json(),
          filter,
          escapes=args.flag("allow-escape-sequences"),
        )
      }
    }
    self.client.check(reply, graphql~)
    if !paginate {
      break
    }
    let next = if graphql { next_cursor(reply.json()) } else { reply.next() }
    guard next is Some(key) else { break }
    guard !visited.contains(key) && (graphql || key != req.url) else {
      raise Failure("pagination cycle")
    }
    visited[key] = true
    if graphql {
      fields["endCursor"] = Json::string(key)
      req = req.body_json(graphql_body(fields))
    } else {
      req = @http.Request::get(key)
    }
  }
  if array_open {
    self.app.io.print("]\n")
  }
}
