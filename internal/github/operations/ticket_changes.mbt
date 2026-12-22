///|
pub(all) enum TicketChange {
  Pin
  Unpin
  Delete
  Transfer(@github.Repository)
  UpdateBranch(rebase~ : Bool)
}

///|
pub async fn TicketChange::apply(
  self : TicketChange,
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
) -> Unit {
  let kind : Ticket = if self is UpdateBranch(..) { Pull } else { Issue }
  let row = kind.view(client, repo, number)
  guard row is { "node_id": String(id), .. } else {
    raise Failure("missing node ID")
  }
  let input : Map[String, Json] = Map([])
  input[if kind == Pull { "pullRequestId" } else { "issueId" }] = Json::string(
    id,
  )
  let (op, ty, selection) = match self {
    Pin => ("pinIssue", "PinIssueInput", "issue{id}")
    Unpin => ("unpinIssue", "UnpinIssueInput", "issue{id}")
    Delete => ("deleteIssue", "DeleteIssueInput", "repository{id}")
    Transfer(dest) => {
      guard dest.host == repo.host else {
        raise Failure("cannot transfer between hosts")
      }
      let destination = repository(client, dest)
      input["repositoryId"] = field(destination, "node_id")
      ("transferIssue", "TransferIssueInput", "issue{url}")
    }
    UpdateBranch(rebase~) => {
      input["updateMethod"] = Json::string(
        if rebase {
          "REBASE"
        } else {
          "MERGE"
        },
      )
      input["expectedHeadOid"] = field(field(row, "head"), "sha")
      (
        "updatePullRequestBranch", "UpdatePullRequestBranchInput", "pullRequest{id}",
      )
    }
  }
  let query = "mutation Change($input:\{ty}!){result:\{op}(input:$input){\{selection}}}"
  guard client.graphql(query, { "input": Json::object(input) })
    is { "result": Object(_), .. } else {
    raise Failure("GitHub did not confirm the change")
  }
}

///|
pub async fn lock(
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
  unlock~ : Bool,
  reason? : String,
) -> Unit {
  let endpoint = "\{Issue.path(repo)}/\{number}/lock"
  let req = if unlock {
    @http.Request::delete(endpoint)
  } else if reason is Some(reason) {
    guard reason is ("off_topic" | "resolved" | "spam" | "too_heated") else {
      raise Failure("invalid lock reason")
    }
    @http.Request::put(endpoint).body_json({
      "lock_reason": Json::string(reason.replace_all(old="_", new=" ")),
    })
  } else {
    @http.Request::put(endpoint)
  }
  ignore(client.request(req))
}

///|
pub async fn change_metadata(
  client : @github.Client,
  repo : @github.Repository,
  number : Int32,
  resource : String,
  values : Array[String],
  remove~ : Bool,
) -> Unit {
  let names = values.map(Json::string)
  let (path, body) = match resource {
    "label" =>
      ("\{Issue.path(repo)}/\{number}/labels", { "labels": Json::array(names) })
    "assignee" =>
      (
        "\{Issue.path(repo)}/\{number}/assignees",
        { "assignees": Json::array(names) },
      )
    "reviewer" => {
      let teams = []
      let users = []
      for name in values {
        if name.split_once("/") is Some((_, team)) {
          teams.push(Json::string(team.to_owned()))
        } else {
          users.push(Json::string(name))
        }
      }
      (
        "\{Pull.path(repo)}/\{number}/requested_reviewers",
        {
          "reviewers": Json::array(users),
          "team_reviewers": Json::array(teams),
        },
      )
    }
    _ => raise Failure("unknown issue metadata")
  }
  if resource == "label" && remove {
    for name in values {
      ignore(
        client.request(
          @http.Request::delete(path + "/" + @http.percent_encode(name)),
        ),
      )
    }
  } else {
    let req = if remove {
      @http.Request::delete(path)
    } else {
      @http.Request::post(path)
    }
    ignore(client.request(req.body_json(Json::object(body))))
  }
}
