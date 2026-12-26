///|
async fn main {
  let backend = @mttp.backend()
  defer backend.close()
  let app : @application.Application = {
    backend,
    connect: @relay.connect,
    io: {
      terminal: @host_wasm.terminal,
      remote: @host_process.remote,
      read_chunk: () => @stdio.stdin.read(),
      create_private: (path, data) => {
        @fs.write_binary(path, data, permission=0o600, create_mode=CreateNew)
      },
      ssh_config: @host_process.ssh_config,
      env: @env.get_env_var,
      extension_target: @host_wasm.extension_target,
      install: @host_wasm.install,
      execute: @host_process.execute,
      menu: @host_wasm.menu,
      read_secret: @host_wasm.read_secret,
      read_line: @host_wasm.read_line,
      realpath: path => @fs.realpath(path),
      entries: @host_wasm.entries,
      remove: path => @fs.remove(path, recursive=true),
      link: @host_wasm.link,
      shell: @host_process.shell,
      clipboard: @host_process.clipboard,
      edit: @host_process.edit,
      exists: path => @fs.exists(path),
      git: @host_process.git,
      open_url: @host_process.open_url,
      read: @host_wasm.read,
      directory: @host_wasm.create_directory,
      write: @host_wasm.write,
      write_stream: @host_wasm.write_stream,
      stdout: bytes => @stdio.stdout.write(bytes),
      stderr: text => @stdio.stderr.write(@utf8.encode(text)),
    },
    config: {
      read: @host_wasm.read_config,
      replace: @host_wasm.write_config,
      lookup: @host_process.keychain_get,
      update: @host_process.keychain_change,
    },
    cache: {
      get: @host_wasm.read_cache,
      put: @host_wasm.write_cache,
      clear: @host_wasm.clear_cache,
    },
  }
  let code = app.run(@env.args()[1:]) catch { _ => 1 }
  if code != 0 {
    @env.exit(code)
  }
}
