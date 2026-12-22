///|
pub fn actions_path(repo : @github.Repository) -> String {
  "repos/\{repo.slug()}/actions"
}

///|
pub async fn runs(
  client : @github.Client,
  repo : @github.Repository,
  count : Int32,
  workflow? : String,
  filters~ : Map[String, String],
) -> Array[Json] {
  let base = actions_path(repo)
  let prefix = match workflow {
    Some(w) => "\{base}/workflows/\{@http.percent_encode(w)}"
    None => base
  }
  let mut request = @http.Request::get(prefix + "/runs")
  for name, v in filters {
    request = request.query(name, v)
  }
  collect(client, request, count, envelope="workflow_runs")
}

///|
pub async fn workflows(
  client : @github.Client,
  repo : @github.Repository,
  count : Int32,
  all~ : Bool,
) -> Array[Json] {
  collect(
    client,
    @http.Request::get(actions_path(repo) + "/workflows"),
    count,
    envelope="workflows",
  ).filter(row => all || row is { "state": "active", .. })
}

///|
pub async fn workflow_id(
  client : @github.Client,
  repo : @github.Repository,
  value : String,
  all~ : Bool = true,
) -> String {
  if value =~ re"^[0-9]+$" ||
    value.has_suffix(".yml") ||
    value.has_suffix(".yaml") {
    return @http.percent_encode(value)
  }
  let matches = workflows(client, repo, 1000, all~).filter(w => {
    text(w, "name").equal_ignore_ascii_case(value)
  })
  guard matches is [workflow] else {
    raise Failure("expected a unique workflow name or file")
  }
  text(workflow, "id")
}

///|
pub async fn dispatch_workflow(
  client : @github.Client,
  repo : @github.Repository,
  id : String,
  ref_name : String,
  inputs : Json,
) -> Unit {
  guard inputs is Object(_) && !ref_name.is_empty() else {
    raise Failure("expected workflow inputs and a ref")
  }
  let endpoint = "\{actions_path(repo)}/workflows/\{id}/dispatches"
  ignore(
    client.request(
      @http.Request::post(endpoint).body_json({
        "ref": Json::string(ref_name),
        "inputs": inputs,
      }),
    ),
  )
}

///|
pub(all) enum RunAction {
  Cancel(force~ : Bool)
  Rerun(failed~ : Bool, debug~ : Bool)
  RerunJob(debug~ : Bool)
  Delete
}

///|
pub async fn RunAction::execute(
  self : RunAction,
  client : @github.Client,
  repo : @github.Repository,
  id : String,
) -> Unit {
  let resource = if self is RerunJob(..) { "jobs" } else { "runs" }
  let endpoint = "\{actions_path(repo)}/\{resource}/\{id}"
  let request = match self {
    Cancel(force~) =>
      @http.Request::post(
        endpoint + (if force { "/force-cancel" } else { "/cancel" }),
      )
    Rerun(debug~, ..) | RerunJob(debug~) => {
      let suffix = if self is Rerun(failed=true, ..) {
        "/rerun-failed-jobs"
      } else {
        "/rerun"
      }
      let req = @http.Request::post(endpoint + suffix)
      if debug {
        req.body_json({ "enable_debug_logging": true })
      } else {
        req
      }
    }
    Delete => @http.Request::delete(endpoint)
  }
  ignore(client.request(request))
}
