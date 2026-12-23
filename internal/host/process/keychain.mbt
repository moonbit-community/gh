///|
pub async fn keychain_get(host : String, user : String) -> String? {
  guard @async.platform is MacOS && !user.is_empty() else { return None }
  let result = @subprocess.run(
    "/usr/bin/security",
    ["find-generic-password", "-s", "gh:" + host, "-a", user, "-w"],
    stdout=Collect,
    stderr=Discard,
    stdin=Empty,
  ) catch {
    _ => return None
  }
  let text = result.stdout_text().trim()
  if text.strip_prefix("go-keyring-base64:") is Some(data) {
    return Some(@utf8.decode(@base64.decode(data)))
  }
  None
}

///|
pub async fn keychain_change(
  host : String,
  user : String,
  token : String?,
) -> Unit {
  guard @async.platform is MacOS else {
    raise Failure("keyring unavailable, use GH_TOKEN or --insecure-storage")
  }
  guard user =~ re"^[a-zA-Z0-9_.\-]+$" else {
    raise Failure("invalid keychain account")
  }
  let service = "gh:" + host
  if token is Some(token) {
    // security -i accepts its command on stdin. Never pass a token in argv.
    let encoded = @base64.encode(@utf8.encode(token))
    let command = "add-generic-password -U -s '\{service}' -a '\{user}' -w go-keyring-base64:\{encoded}\n"
    guard command.length() < 4096 else {
      raise Failure("credential too long for keychain")
    }
    @async.with_task_group(group => {
      let process = @subprocess.spawn(
        group,
        "/usr/bin/security",
        ["-i"],
        stdin=FeedFromParent,
        stdout=Discard,
        stderr=Discard,
      )
      process.stdin.write(@utf8.encode(command))
      process.stdin.close()
      guard process.wait() == 0 else {
        raise Failure("could not store credentials")
      }
    })
    guard keychain_get(host, user) == Some(token) else {
      raise Failure("could not verify stored credential")
    }
  } else {
    ignore(
      @subprocess.run(
        "/usr/bin/security",
        ["delete-generic-password", "-s", service, "-a", user],
        stdin=Empty,
        stdout=Discard,
        stderr=Discard,
        // The exit status for errSecItemNotFound (-25300) is 44.
        accepted_exit_code=code => code == 0 || code == 44,
      ) catch {
        _ => raise Failure("could not remove stored credentials")
      },
    )
  }
}
