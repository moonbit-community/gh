///|
async fn Context::attach(self : Context, body : String) -> String {
  let files = self.args.values("attach")
  if files.is_empty() {
    return body
  }
  guard !self.args.flag("web") &&
    !self.args.flag("dry-run") &&
    files.length() <= 50 else {
    raise Failure("invalid attachment options")
  }
  let repo = @ops.repository(self.client, self.repository())
  guard repo is { "permissions": { "push": true, .. }, .. } else {
    raise Failure("attaching files requires write access to the repository")
  }
  let parts = if body.is_empty() { [] } else { [body] }
  for item in files {
    let path = item.before("#").unwrap_or(item[:]).to_owned()
    let name = path
      .replace_all(old="\\", new="/")
      .split("/")
      .last()
      .unwrap_or("")
      .to_owned()
    let alt = item.after("#").unwrap_or(name[:]).to_owned()
    guard !alt.contains_any(chars="\r\n") else {
      raise Failure("invalid attachment description")
    }
    let mime = match name.rev_after(".").unwrap_or("").to_lower() {
      "png" => "image/png"
      "jpg" | "jpeg" => "image/jpeg"
      "gif" => "image/gif"
      "webp" => "image/webp"
      "svg" => "image/svg+xml"
      "mp4" => "video/mp4"
      "mov" => "video/quicktime"
      "webm" => "video/webm"
      _ => raise Failure("unsupported attachment type")
    }
    let bytes = (self.app.io.read)(path)
    let video = mime.has_prefix("video/")
    let limit = if video { 100 } else { 10 }
    guard !bytes.is_empty() && bytes.length() <= limit * 1024 * 1024 else {
      raise Failure("invalid attachment size")
    }
    let url = self.client.attach(@ops.text(repo, "id"), name, mime, bytes)
    let escaped = alt
      .replace_all(old="\\", new="\\\\")
      .replace_all(old="[", new="\\[")
      .replace_all(old="]", new="\\]")
    parts.push(if video { url } else { "![" + escaped + "](" + url + ")" })
  }
  parts.join("\n\n")
}
