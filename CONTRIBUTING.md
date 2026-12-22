# Working on cli/gh

The package layout follows [MoonJust's executable](https://github.com/moonbit-community/MoonJust/blob/e855bbc16113227fa7a5c76dd0eaa71002b6faf1/main.mbt).
The root owns the lifetime of the HTTP backend and connects the host services.
Everything that implements a command lives under `internal/`. A command can
stream binary data or several pages to stdout, so the application writes to
injected streams as results arrive.

## Adding a command

1. Declare the arguments in `internal/cli`. The registry in `command.mbt`
   supplies parser definitions, completion and the typed command used for
   dispatch. Parsing has no filesystem, Git or network dependencies.
2. Select repository scope and dispatch in `internal/application/dispatch.mbt`.
   Keep local actions independent of authentication. Add command behavior
   beside other commands in the same group.
3. Put shared GitHub calls in `internal/github/operations`. The client in
   `internal/github` owns origins, authentication and response size limits.
   Its single-exchange transport lets the client decide when to follow a
   redirect. Signed downloads use a fresh request without API credentials.
4. Exercise requests, output and exit status in `tests/commands`. Use
   synthetic accounts and canned HTTP responses. Keep focused unit tests
   with the package that owns the behavior.

`internal/host` defines file, environment, Git, browser and output operations.
`internal/host/wasm` implements file, config and cache access.
`internal/host/process` invokes Git, the browser and macOS Keychain directly.
`internal/config` owns YAML settings, aliases and account selection.

The client uses core argparse, gaato/mttp, moonjq, YAML, Snappy, mooncrypt
and Sigstore. `internal/format` implements the supported template functions.
[Secret uploads](https://docs.github.com/en/rest/guides/encrypting-secrets-for-the-rest-api)
use the [sealed box format](https://doc.libsodium.org/public-key_cryptography/sealed_boxes).
The MoonBit library exposes the primitives individually. The adapter in
`internal/seal` combines them and has an interoperability test.

## Checks

Run these commands at the module root. The last test runs the release Wasm
in an isolated directory with a clean environment. It exercises argument
passing, exit status, separate output streams, stdin and persisted settings.

```text
moon check --deny-warn
moon test --deny-warn
moon test --release --deny-warn
moon build --release --deny-warn --target wasm .
moonx tests/wasm_contract.mbtx
moon info
moon fmt
moon fmt --check
moon fmt --check tests/wasm_contract.mbtx
```

Review the generated interfaces when changing package boundaries. Use
`moon run . -- COMMAND` to exercise the local checkout.
