///|
pub(all) enum ProjectChange {
  Copy
  Delete
  NewField
  RemoveField
  RemoveItem
  ArchiveItem(undo~ : Bool)
  Template(undo~ : Bool)
  Link(undo~ : Bool)
  Team(undo~ : Bool)
  EditDraft
  EditField(clear~ : Bool)
}

///|
pub async fn ProjectChange::submit(
  self : ProjectChange,
  client : @github.Client,
  inputs : Map[String, Json],
) -> Json {
  let (name, selection) = match self {
    Copy => ("CopyProjectV2", "projectV2{\{PROJECT_FIELDS}}")
    Delete => ("DeleteProjectV2", "projectV2{id number title url}")
    NewField =>
      (
        "CreateProjectV2Field", "projectV2Field{... on ProjectV2FieldCommon{id name dataType}}",
      )
    RemoveField =>
      (
        "DeleteProjectV2Field", "projectV2Field{... on ProjectV2FieldCommon{id name dataType}}",
      )
    RemoveItem => ("DeleteProjectV2Item", "deletedItemId")
    ArchiveItem(undo~) =>
      (
        if undo {
          "UnarchiveProjectV2Item"
        } else {
          "ArchiveProjectV2Item"
        },
        "item{id type isArchived}",
      )
    Template(undo~) =>
      (
        if undo {
          "UnmarkProjectV2AsTemplate"
        } else {
          "MarkProjectV2AsTemplate"
        },
        "projectV2{id number title url}",
      )
    Team(undo~) =>
      (
        if undo {
          "UnlinkProjectV2FromTeam"
        } else {
          "LinkProjectV2ToTeam"
        },
        "team{id name url}",
      )
    Link(undo~) =>
      (
        if undo {
          "UnlinkProjectV2FromRepository"
        } else {
          "LinkProjectV2ToRepository"
        },
        "repository{id nameWithOwner url}",
      )
    EditDraft => ("UpdateProjectV2DraftIssue", "draftIssue{id title body}")
    EditField(clear~) =>
      (
        if clear {
          "ClearProjectV2ItemFieldValue"
        } else {
          "UpdateProjectV2ItemFieldValue"
        },
        "projectV2Item{id type}",
      )
  }
  let verb = name[:1].to_lower().to_owned() + name[1:].to_owned()
  let query = "mutation \{name}($input:\{name}Input!){result:\{verb}(input:$input){value:\{selection}}}"
  let response = client.graphql(query, { "input": Json::object(inputs) })
  guard response is { "result": { "value": result, .. }, .. } &&
    !(result is Null) else {
    raise Failure("missing project mutation result")
  }
  if result is String(id) {
    { "id": Json::string(id) }
  } else {
    result
  }
}
