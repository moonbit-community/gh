///|
/// Wasm exposes the operating system but has no native CPU type. Read only
/// the machine field of the runner, never an extension supplied by a repo.
pub async fn extension_target() -> String {
  match @async.platform {
    Windows => {
      let arch = @env.get_env_var("PROCESSOR_ARCHITEW6432")
        .unwrap_or(@env.get_env_var("PROCESSOR_ARCHITECTURE").unwrap_or(""))
        .to_lower()
      match arch {
        "amd64" | "arm64" => "windows-" + arch + ".exe"
        "x86" => "windows-386.exe"
        _ => raise Failure("unknown Windows architecture")
      }
    }
    Linux => {
      let file = @fs.open(
        "/proc/self/exe",
        mode=ReadOnly,
        create_mode=OpenExisting,
      )
      defer file.close()
      let header = file.read_exactly(20)
      guard header[:4] == b"\x7fELF" && header[5] == 1 else {
        raise Failure("unsupported ELF format")
      }
      match header[18:20] {
        b"\x3e\x00" => "linux-amd64"
        b"\xb7\x00" => "linux-arm64"
        b"\x03\x00" => "linux-386"
        b"\x28\x00" => "linux-arm"
        b"\xf3\x00" => "linux-riscv64"
        _ => raise Failure("unsupported Linux architecture")
      }
    }
    MacOS => {
      let home = @env.get_env_var("MOON_HOME").unwrap_or(
        @env.get_env_var("HOME").unwrap_or("") + "/.moon",
      )
      let file = @fs.open(
        home + "/bin/moonrun",
        mode=ReadOnly,
        create_mode=OpenExisting,
      )
      defer file.close()
      match file.read_exactly(8) {
        b"\xcf\xfa\xed\xfe\x0c\x00\x00\x01" => "darwin-arm64"
        b"\xcf\xfa\xed\xfe\x07\x00\x00\x01" => "darwin-amd64"
        _ => raise Failure("unsupported macOS runner architecture")
      }
    }
    @types.Platform::.. => raise Failure("unsupported extension platform")
  }
}
