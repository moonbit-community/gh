///|
pub fn issue_reference(
  repo : @github.Repository,
  value : String,
) -> (@github.Repository, Int32) raise {
  let (target, id) = if value.has_prefix("https://") {
    guard value.split("/").collect()
      is ["https:", "", host, owner, name, "issues", id] &&
      host == repo.host[:] else {
      raise Failure("invalid issue URL")
    }
    (
      @github.Repository::parse(
        owner.to_owned() + "/" + name.to_owned(),
        default_host=repo.host,
      ),
      id.to_owned(),
    )
  } else {
    (repo, value.trim_start(chars="#").to_owned())
  }
  let number = @string.parse_int(id)
  guard number > 0 else { raise Failure("invalid issue number") }
  (target, number)
}

///|
pub async fn relate(
  client : @github.Client,
  repo : @github.Repository,
  n : Int32,
  kind : String,
  values : Array[String],
  remove~ : Bool,
) -> Unit {
  let row = Issue.view(client, repo, n)
  let current = field(row, "node_id")
  let others = []
  if kind == "parent" && remove {
    let data = client.graphql(
      "query($id:ID!){node(id:$id){... on Issue{parent{id}}}}",
      { "id": current },
    )
    guard data is { "node": { "parent": { "id": id, .. }, .. }, .. } else {
      raise Failure("issue has no parent")
    }
    others.push(id)
  } else {
    for value in values {
      let (target, id) = issue_reference(repo, value)
      guard target.slug() != repo.slug() || id != n else {
        raise Failure("an issue cannot reference itself")
      }
      others.push(field(Issue.view(client, target, id), "node_id"))
    }
  }
  let hierarchy = kind == "parent" || kind == "sub-issue"
  let op = (if remove { "remove" } else { "add" }) +
    (if hierarchy { "SubIssue" } else { "BlockedBy" })
  let input = op[:1].to_upper().to_owned() + op[1:].to_owned() + "Input"
  for other in others {
    let (a, b) = if kind == "parent" || kind == "blocking" {
      (other, current)
    } else {
      (current, other)
    }
    let data = { "issueId": a }
    data[if hierarchy { "subIssueId" } else { "blockingIssueId" }] = b
    if hierarchy && !remove {
      data["replaceParent"] = Json::boolean(kind == "parent")
    }
    ignore(
      client.graphql(
        "mutation($input:\{input}!){\{op}(input:$input){clientMutationId}}",
        { "input": Json::object(data) },
      ),
    )
  }
}

///|
pub async fn assign_projects(
  client : @github.Client,
  repo : @github.Repository,
  url : String,
  names : Array[String],
  remove~ : Bool,
) -> Unit {
  let available = projects(client, repo.owner, @int.MAX_VALUE, closed=true)
  for name in names {
    guard available.filter(p => text(p, "title") == name) is [project] else {
      raise Failure("expected a unique project named " + name)
    }
    let id = field(project, "id")
    if remove {
      let items = project_rows(client, id, @int.MAX_VALUE, fields=false)
      guard items.filter(i => text(field(i, "content"), "url") == url) is [item] else {
        raise Failure("missing project item")
      }
      ignore(
        ProjectChange::submit(RemoveItem, client, {
          "projectId": id,
          "itemId": field(item, "id"),
        }),
      )
    } else {
      ignore(add_item(client, id, url~))
    }
  }
}
