///|
async fn Context::project_output(
  self : Context,
  data : Json,
  collection? : String,
) -> Unit {
  if self.args.value("format") is Some(_) {
    let json = if collection is Some(name) && data is Array(items) {
      Json::object(Map([(name, data), ("totalCount", Json(items.length()))]))
    } else {
      data
    }
    return self.app.json(json, output_filter(self.args))
  }
  self.show(data, fn(item) {
    if item is { "content": content, .. } {
      columns([
        @ops.text(item, "type"),
        @ops.text(content, "title"),
        @ops.text(item, "id"),
      ])
    } else if item is { "name": String(name), .. } {
      columns([name, @ops.text(item, "dataType"), @ops.text(item, "id")])
    } else {
      columns([
        @ops.text(item, "number"),
        @ops.text(item, "title"),
        @ops.text(item, "id"),
        @ops.text(item, "url"),
      ])
    }
  })
}

///|
async fn Context::projects(self : Context, action : String) -> Unit {
  let args = self.args
  if args.value("format") is Some(format) && format != "json" {
    raise Failure("expected --format json")
  }
  ignore(output_filter(args))
  let owner = args
    .value(if action == "copy" { "source-owner" } else { "owner" })
    .unwrap_or("@me")
  if action == "field-delete" {
    return self.project_output(
      @ops.ProjectChange::submit(RemoveField, self.client, {
        "fieldId": Json::string(args.required("id")),
      }),
    )
  }
  if action == "item-edit" {
    return self.project_output(self.edit_item())
  }
  if action == "list" {
    let rows = @ops.projects(
      self.client,
      owner,
      args.limit(),
      closed=args.flag("closed"),
    )
    return self.project_output(Json::array(rows), collection="projects")
  }
  if action == "create" {
    let title = args.required("title")
    let inputs = {
      "ownerId": @ops.owner_id(self.client, owner),
      "title": Json::string(title),
    }
    return self.project_output(
      @ops.save_project(self.client, inputs, create=true),
    )
  }
  let data = @ops.project(
    self.client,
    owner,
    @cli.positive(args.required("number"), "number"),
  )
  let id = @ops.field(data, "id")
  match action {
    "view" => self.project_output(data)
    "field-list" | "item-list" => {
      let fields = action == "field-list"
      let rows = @ops.project_rows(self.client, id, args.limit(), fields~)
      self.project_output(
        Json::array(rows),
        collection=if fields { "fields" } else { "items" },
      )
    }
    "item-create" | "item-add" =>
      self.project_output(
        @ops.add_item(
          self.client,
          id,
          url?=args.value("url"),
          title?=args.value("title"),
          body?=args.value("body"),
        ),
      )
    "close" | "edit" => {
      let fields : Map[String, Json] = Map([])
      copy_strings(args, fields, [
        ("title", "title"),
        ("readme", "readme"),
        ("description", "shortDescription"),
      ])
      if args.value("visibility") is Some(v) {
        guard v is ("PRIVATE" | "PUBLIC") else {
          raise Failure("use PUBLIC or PRIVATE")
        }
        fields["public"] = Json::boolean(v == "PUBLIC")
      }
      if action == "close" {
        fields["closed"] = Json::boolean(!args.flag("undo"))
      }
      guard !fields.is_empty() else { raise Failure("no changes requested") }
      fields["projectId"] = id
      self.project_output(@ops.save_project(self.client, fields, create=false))
    }
    _ => self.project_output(self.change_project(action, id))
  }
}
