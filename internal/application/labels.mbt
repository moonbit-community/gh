///|
async fn Context::labels(self : Context, action : String) -> Unit {
  if action == "clone" {
    return self.clone_labels()
  }
  let base = "repos/\{self.repository().slug()}/labels"
  let args = self.args
  if action == "list" {
    let repo = self.repository()
    let vars : Map[String, Json] = {
      "owner": Json::string(repo.owner),
      "name": Json::string(repo.name),
    }
    let mut suffix = ""
    if args.value("search") is Some(term) {
      guard args.value("sort") is None && args.value("order") is None else {
        raise Failure("cannot specify --order or --sort with --search")
      }
      vars["query"] = Json::string(term)
      suffix = "?q=" + @http.percent_encode(term)
    } else {
      let sort = args.value("sort").unwrap_or("created")
      let order = args.value("order").unwrap_or("asc")
      guard sort is ("created" | "name") && order is ("asc" | "desc") else {
        raise Failure("invalid label sort or order")
      }
      vars["orderBy"] = {
        "field": Json::string(
          if sort == "name" {
            "NAME"
          } else {
            "CREATED_AT"
          },
        ),
        "direction": Json::string(order.to_upper()),
      }
      if sort != "created" || order != "asc" {
        suffix = "?q=sort%3A" + sort + "-" + order
      }
    }
    if args.flag("web") {
      return (self.app.io.open_url)(
        "https://\{repo.host}/\{repo.slug()}/labels" + suffix,
      )
    }
    let labels = @ops.connection(
        self.client,
        "query($owner:String!,$name:String!,$first:Int!,$after:String,$query:String,$orderBy:LabelOrder){repository(owner:$owner,name:$name){labels(first:$first,after:$after,query:$query,orderBy:$orderBy){nodes{id name description color isDefault} pageInfo{hasNextPage endCursor}}}}",
        vars,
        ["repository", "labels"],
        args.limit(),
      ).nodes
    for label in labels {
      if label is Object(fields) && fields.get("description") is Some(Null) {
        fields["description"] = ""
      }
    }
    return self.show(Json::array(labels), row => {
      columns([
        @ops.text(row, "name"),
        @ops.text(row, "description"),
        "#" + @ops.text(row, "color"),
      ])
    })
  }
  let name = args.required("label")
  let endpoint = base + "/" + @http.percent_encode(name)
  if action == "delete" {
    ignore(self.client.request(@http.Request::delete(endpoint)))
    return
  }
  let fields : Map[String, Json] = Map([])
  copy_strings(args, fields, [
    ("name", "new_name"),
    ("description", "description"),
  ])
  if args.value("color") is Some(input) {
    let color = input.strip_prefix("#").unwrap_or(input[:])
    guard color.length() == 6 && color.iter().all(c => c.is_ascii_hexdigit()) else {
      raise Failure("color must be a six-digit hex value")
    }
    fields["color"] = Json::string(color.to_owned())
  }
  let create = if action == "create" && args.flag("force") {
    let response = self.client.send(@http.Request::get(endpoint))
    if response.status == 404 {
      true
    } else {
      self.client.check(response)
      false
    }
  } else {
    action == "create"
  }
  if create {
    fields["name"] = Json::string(name)
  }
  guard !fields.is_empty() else { raise Failure("no changes requested") }
  let req = if create {
    @http.Request::post(base)
  } else {
    @http.Request::patch(endpoint)
  }
  ignore(self.client.request(req.body_json(Json::object(fields))))
}
