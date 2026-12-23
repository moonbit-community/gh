///|
priv struct BinaryExtension {
  repo : @github.Repository
  tag : String
  pinned : Bool
}

///|
/// Resolve the executable from its installation directory. A manifest
/// copied from another machine can contain an unrelated absolute path.
async fn Application::binary_extension(
  self : Application,
  dir : String,
  name : String,
) -> BinaryExtension? {
  let file = dir + "/manifest.yml"
  if !(self.io.exists)(file) || (self.io.exists)(dir + "/.git") {
    return None
  }
  let raw = @utf8.decode((self.io.read)(file))
  guard @yaml.Yaml::load_from_string(raw) is [Map(fields)] &&
    fields.get("name") is Some(String(installed)) &&
    installed == name &&
    fields.get("owner") is Some(String(owner)) &&
    fields.get("tag") is Some(String(tag)) &&
    !tag.is_empty() &&
    fields.get("ispinned") is Some(Boolean(pinned)) else {
    raise Failure("invalid extension manifest for " + name)
  }
  let host = match fields.get("host") {
    Some(String(value)) => @github.hostname(value)
    None => "github.com"
    _ => raise Failure("invalid extension host")
  }
  let repo = @github.Repository::parse(owner + "/" + name, default_host=host)
  guard repo.owner == owner && repo.name == name else {
    raise Failure("invalid extension repository")
  }
  Some({ repo, tag, pinned, })
}

///|
fn BinaryExtension::manifest(
  self : BinaryExtension,
  path : String,
) -> Bytes raise {
  let data = @yaml.Yaml::Map({
    "owner": String(self.repo.owner),
    "name": String(self.repo.name),
    "host": String(self.repo.host),
    "tag": String(self.tag),
    "ispinned": Boolean(self.pinned),
    "path": String(path),
  })
  let raw = data.dump()
  guard @yaml.Yaml::load_from_string(raw) == [data] else {
    raise Failure("invalid extension metadata")
  }
  @utf8.encode(raw)
}

///|
fn extension_assets(release : Json) -> Array[Json] {
  guard release is { "assets": Array(assets), .. } else { return [] }
  assets.filter(a => {
    @ops.text(a, "name") =~ re"((aix|android|darwin|dragonfly|freebsd|illumos|ios|js|linux|netbsd|openbsd|plan9|solaris|wasip1)-(386|amd64|arm|arm64|ppc64le|ppc64|mips(64)?(le)?|riscv64|s390x|wasm)|windows-(386|amd64|arm64)\.exe)$"
  })
}

///|
/// GitHub's release API is the authority for the asset ID. Keep all
/// authenticated downloads on the selected repository's API endpoint.
async fn Context::install_binary(
  self : Context,
  repo : @github.Repository,
  dir : String,
  current : BinaryExtension?,
) -> Bool {
  let io = self.app.io
  guard repo.host == self.client.host else {
    raise Failure("extension source host mismatch")
  }
  let label = "[" + repo.name[3:].to_owned() + "]: "
  if current is Some(ext) && ext.pinned && !self.args.flag("force") {
    io.print(label + "pinned extensions can not be upgraded\n")
    return true
  }
  guard @ops.find_release(self.client, repo, None) is Some(latest) &&
    !extension_assets(latest).is_empty() else {
    if current is Some(_) {
      raise Failure("no binary release found for " + repo.slug())
    }
    return false
  }
  let pin = if current is None { self.args.value("pin") } else { None }
  let release = if pin is Some(version) &&
    @ops.text(latest, "tag_name") != version {
    @ops.find_release(self.client, repo, pin).unwrap_or_error(
      Diagnostic(
        "X Could not find a release of " + repo.slug() + " for " + version,
      ),
    )
  } else {
    latest
  }
  let tag = @ops.text(release, "tag_name")
  guard !tag.is_empty() &&
    tag.iter().all(c => c.to_int() >= 32 && c != '\u007f') &&
    (pin is None || pin == Some(tag)) else {
    raise Failure("invalid extension release tag")
  }
  if current is Some(ext) && ext.tag == tag {
    io.print(label + "already up to date\n")
    return true
  }
  let target = (io.extension_target)()
  let assets = extension_assets(release)
  let mut selected = assets
    .iter()
    .find_first(a => @ops.text(a, "name").has_suffix(target))
  let sign = target == "darwin-arm64" && selected is Some(_)
  if selected is None &&
    target == "darwin-arm64" &&
    assets
    .iter()
    .find_first(a => @ops.text(a, "name").has_suffix("darwin-amd64"))
    is Some(fallback) {
    guard (io.exists)("/Library/Apple/usr/libexec/oah/libRosettaRuntime") else {
      raise Diagnostic(
        "\{repo.name} unsupported for \{target}. Install Rosetta with `softwareupdate --install-rosetta` to use the available darwin-amd64 binary, or open an issue: `gh issue create -R \{repo.slug()} -t'Support \{target}'`",
      )
    }
    io.print(
      "\{repo.name} not available for \{target}. Falling back to compatible darwin-amd64 binary\n",
    )
    selected = Some(fallback)
  }
  guard selected is Some(asset) else {
    raise Diagnostic(repo.name + " unsupported for " + target + ".")
  }
  let dry = self.args.flag("dry-run")
  if !dry {
    let id = @ops.text(asset, "id")
    guard id =~ re"^[0-9]+$" else {
      raise Failure("invalid extension asset ID")
    }
    let bytes = self.client.download(
      "repos/\{repo.slug()}/releases/assets/\{id}",
      binary=true,
    )
    guard !bytes.is_empty() else { raise Failure("empty extension asset") }
    match @ops.field(asset, "digest") {
      Null => ()
      String(hash) if hash ==
        @sigstore.ArtifactDigest::of_bytes(bytes).to_string() => ()
      _ => raise Failure("extension asset digest mismatch")
    }
    let bin = repo.name + (if target.has_suffix(".exe") { ".exe" } else { "" })
    let extension : BinaryExtension = { repo, tag, pinned: pin is Some(_), }
    let files = { "manifest.yml": extension.manifest(dir + "/" + bin) }
    files[bin] = bytes
    (io.install)(dir, files, current is Some(_), Extension(bin, sign~))
  }
  if current is Some(ext) {
    io.print(
      label +
      (if dry { "would have upgraded" } else { "upgraded" }) +
      " from " +
      ext.tag +
      " to " +
      tag +
      "\n",
    )
  } else if (io.terminal)(1) {
    io.print("✓ Installed extension " + repo.slug() + "\n")
    if pin is Some(version) {
      io.print("✓ Pinned extension at " + version + "\n")
    }
  }
  true
}
