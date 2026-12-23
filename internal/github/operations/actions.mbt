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
) -> String? {
  guard inputs is Object(_) && !ref_name.is_empty() else {
    raise Failure("expected workflow inputs and a ref")
  }
  let endpoint = "\{actions_path(repo)}/workflows/\{id}/dispatches"
  let body = { "ref": Json::string(ref_name), "inputs": inputs }
  if @github.public_host(client.host) {
    body["return_run_details"] = true
  }
  let response = client.request(
    @http.Request::post(endpoint).body_json(Json::object(body)),
  )
  match response {
    { "html_url": String(url), .. } if !url.is_empty() => Some(url)
    _ => None
  }
}

///|
pub(all) enum RunAction {
  Cancel(force~ : Bool)
  Rerun(failed~ : Bool, debug~ : Bool)
  RerunJob(debug~ : Bool)
  Delete
}

///|
pub fn RunAction::request(
  self : RunAction,
  repo : @github.Repository,
  id : String,
) -> @http.Request {
  let resource = if self is RerunJob(..) { "jobs" } else { "runs" }
  let endpoint = "\{actions_path(repo)}/\{resource}/\{id}"
  match self {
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
}
