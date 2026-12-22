///|
async fn Context::edit_item(self : Context) -> Json {
  let args = self.args
  if args.value("project-number") is Some(n) {
    let project = @ops.project(
      self.client,
      args.value("owner").unwrap_or("@me"),
      @cli.positive(n, "number"),
    )
    let project_id = @ops.field(project, "id")
    let url = args.required("url")
    let name = args.required("field")
    let fields = @ops.project_rows(
      self.client,
      project_id,
      @int.MAX_VALUE,
      fields=true,
    )
    guard fields.filter(f => @ops.text(f, "name").equal_ignore_ascii_case(name))
      is [field] else {
      raise Failure("expected a unique field")
    }
    let items = @ops.project_rows(
      self.client,
      project_id,
      @int.MAX_VALUE,
      fields=false,
    )
    guard items.filter(i => @ops.text(@ops.field(i, "content"), "url") == url)
      is [item] else {
      raise Failure("expected a unique project item")
    }
    let input = {
      "projectId": project_id,
      "itemId": @ops.field(item, "id"),
      "fieldId": @ops.field(field, "id"),
    }
    let clear = args.flag("clear")
    if !clear {
      let raw = args.required("value")
      input["value"] = match @ops.text(field, "dataType") {
        "TEXT" => { "text": Json::string(raw) }
        "DATE" => { "date": Json::string(raw) }
        "NUMBER" => {
          let num = @json.parse(raw)
          guard num is Number(_) else { raise Failure("expected number") }
          { "number": num }
        }
        "SINGLE_SELECT" => {
          guard field is { "options": Array(options), .. } &&
            options.filter(v => {
              @ops.text(v, "name").equal_ignore_ascii_case(raw)
            })
            is [option] else {
            raise Failure("unknown option")
          }
          { "singleSelectOptionId": @ops.field(option, "id") }
        }
        _ => raise Failure("unsupported project field type")
      }
    }
    return @ops.ProjectChange::submit(EditField(clear~), self.client, input)
  }
  let id = Json::string(args.required("id"))
  let inputs : Map[String, Json] = Map([])
  copy_strings(args, inputs, [("title", "title"), ("body", "body")])
  let data : Map[String, Json] = Map([])
  copy_strings(args, data, [
    ("text", "text"),
    ("date", "date"),
    ("iteration-id", "iterationId"),
    ("single-select-option-id", "singleSelectOptionId"),
  ])
  if args.value("number") is Some(raw) {
    let number = @json.parse(raw) catch {
      _ => raise Failure("expected a number")
    }
    guard number is Number(_) else { raise Failure("expected a number") }
    data["number"] = number
  }
  let clear = args.flag("clear")
  if !inputs.is_empty() {
    guard data.is_empty() && !clear && args.value("field-id") is None else {
      raise Failure("edit either the draft or one field")
    }
    inputs["draftIssueId"] = id
    return @ops.ProjectChange::submit(EditDraft, self.client, inputs)
  }
  guard clear || !data.is_empty() else {
    raise Failure("specify a field value or --clear")
  }
  inputs["projectId"] = Json::string(args.required("project-id"))
  inputs["itemId"] = id
  inputs["fieldId"] = Json::string(args.required("field-id"))
  if !clear {
    inputs["value"] = Json::object(data)
  }
  @ops.ProjectChange::submit(EditField(clear~), self.client, inputs)
}

///|
async fn Context::change_project(
  self : Context,
  action : String,
  id : Json,
) -> Json {
  let args = self.args
  let fields = { "projectId": id }
  let undo = args.flag("undo")
  let change : @ops.ProjectChange = match action {
    "delete" => Delete
    "mark-template" => Template(undo~)
    "item-delete" | "item-archive" => {
      fields["itemId"] = Json::string(args.required("id"))
      if action == "item-delete" {
        RemoveItem
      } else {
        ArchiveItem(undo~)
      }
    }
    "link" | "unlink" if args.value("team") is Some(team) => {
      guard args.value("repo") is None else {
        raise Failure("choose either --repo or --team")
      }
      let org = args.required("owner")
      let result = self.client.request(
        @http.Request::get(
          "orgs/" +
          @http.percent_encode(org) +
          "/teams/" +
          @http.percent_encode(team),
        ),
      )
      fields["teamId"] = @ops.field(result, "node_id")
      Team(undo=action == "unlink")
    }
    "link" | "unlink" => {
      guard args.value("repo") is Some(_) else {
        raise Failure("specify a repository with -R")
      }
      fields["repositoryId"] = @ops.field(
        @ops.repository(self.client, self.repository()),
        "node_id",
      )
      Link(undo=action == "unlink")
    }
    "copy" => {
      fields["ownerId"] = @ops.owner_id(
        self.client,
        args.value("target-owner").unwrap_or("@me"),
      )
      fields["includeDraftIssues"] = Json::boolean(args.flag("drafts"))
      fields["title"] = Json::string(args.required("title"))
      Copy
    }
    "field-create" => {
      let kind = args.required("data-type")
      guard kind is ("TEXT" | "NUMBER" | "DATE" | "SINGLE_SELECT") else {
        raise Failure("unsupported field type")
      }
      fields["dataType"] = Json::string(kind)
      fields["name"] = Json::string(args.required("name"))
      if kind == "SINGLE_SELECT" {
        let opts = args.csv("single-select-options")
        guard !opts.is_empty() else {
          raise Failure("specify --single-select-options")
        }
        fields["singleSelectOptions"] = Json::array(
          opts.map(name => {
            "name": Json::string(name),
            "color": "GRAY",
            "description": "",
          }),
        )
      }
      NewField
    }
    _ => raise Failure("unknown project command")
  }
  change.submit(self.client, fields)
}
