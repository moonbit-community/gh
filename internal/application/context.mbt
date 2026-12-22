///|
priv struct Context {
  app : Application
  client : @github.Client
  args : @cli.Arguments
  repo : @github.Repository?
}

///|
fn Context::repository(self : Context) -> @github.Repository raise {
  self.repo.unwrap_or_error(
    Failure("specify a repository with -R OWNER/REPO or GH_REPO"),
  )
}

///|
async fn Application::resolve_repo(
  self : Application,
  name : String?,
  host : String,
  use_env~ : Bool = true,
) -> @github.Repository? {
  let explicit = if !use_env || name is Some(_) {
    name
  } else {
    (self.io.env)("GH_REPO")
  }
  if explicit is Some(repo) {
    return Some(@github.Repository::parse(repo, default_host=host))
  }
  let remote = self.default_remote().unwrap_or("origin")
  let url = (self.io.git)(["remote", "get-url", remote]) catch {
    e => {
      if !use_env {
        raise e
      }
      return None
    }
  }
  try @github.Repository::parse(url, default_host=host) catch {
    _ => None
  } noraise {
    repo => Some(repo)
  }
}
