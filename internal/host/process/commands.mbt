///|
pub async fn git(args : Array[String]) -> String {
  let result = @subprocess.run("git", args, stdout=Collect, stderr=Discard) catch {
    _ => raise Failure("git could not complete " + args[0])
  }
  result.stdout_text().trim_end().to_owned()
}

///|
pub async fn open_url(url : String) -> Unit {
  let tool = match @async.platform {
    MacOS => "/usr/bin/open"
    Windows => "explorer.exe"
    _ => "xdg-open"
  }
  ignore(
    @subprocess.run(tool, [url], stdout=Discard, stderr=Discard) catch {
      _ => raise Failure("could not open browser")
    },
  )
}
