///|
async fn Context::edit_item(self : Context) -> Json {
  let args = self.args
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
