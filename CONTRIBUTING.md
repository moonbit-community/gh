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
   Keep the short usage text and exportable field names in `usage.mbt`
   and `json_fields.mbt` aligned with the command. The wording comes from
   [gh 2.102.0](https://github.com/cli/cli/tree/v2.102.0/pkg/cmd)
   under [MIT](LICENSE.gh.txt).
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
moon fmt --check tests/compare.mbtx
moon fmt --check tests/compare_writes.mbtx
```

Review the generated interfaces when changing package boundaries. Use
`moon run . -- COMMAND` to exercise the local checkout.

## Comparing behavior with GitHub CLI

Build the release Wasm first. Set `GH_REFERENCE` to the absolute path of the
[official gh 2.102.0 executable](https://github.com/cli/cli/releases/tag/v2.102.0)
for the host platform.

```sh
export GH_REFERENCE=/path/to/gh
moonx tests/compare.mbtx
moon test tests/commands/reference_test.mbt
moon test tests/commands/codespace_test.mbt
moon test internal/github/relay
```

The first command creates separate temporary homes for both clients. It
compares exit status and both output streams, including the signed-out
path for every leaf command. It compares JSON as data and checks key
markers for shell completion and license output. The second command
compares REST operations, request bodies and piped output. The reference
client uses a loopback proxy with synthetic credentials and responses.
The proxy never forwards requests. Without `GH_REFERENCE`, `moon test`
still checks the MoonBit implementation against the fixtures.

The Codespaces tests use a local WebSocket relay and a MoonRPC HTTP/2 server.
With `GH_REFERENCE` set, the official CLI negotiates SSH with the test relay
and runs the same RPCs. On POSIX, the test captures SSH and SCP arguments
using temporary command stand-ins. It also exchanges binary data through
the reference CLI's forwarded ports. No test needs a paid Codespace.

With `GH_TOKEN` set, run `GH_COMPARE_LIVE=1 moonx tests/compare.mbtx` for
read-only checks against public repositories. The script also compares a
downloaded asset and verifies its signed release. It logs retries for
transport errors. Rapidly changing lists can differ between requests.

Run `GH_COMPARE_LEAVES=1 moonx tests/compare.mbtx` to enumerate the
reference command tree and compare argument errors on every leaf.
The suite also exercises four invalid invocations on each path that
offers JSON field selection. Some commands check positional arguments
before examining the field names. No credentials are needed.

### Write comparisons

Use a newly initialized, disposable **private** repository owned by
the signed-in account. It needs a commit on `main`, default labels, issues,
squash merging and Actions enabled. Use a token that can manage the test
repository, including its workflows, repository variables and secrets.

```sh
GH_WRITE_REPO=OWNER/gh-wasm-audit-NAME moonx tests/compare_writes.mbtx
```

The script needs `GH_REFERENCE` and `GH_TOKEN`. It checks the owner, name,
visibility and branch before writing. Both clients create separate test
objects. The script compares exit status and both streams after normalizing
generated names and IDs. It also checks remote state and downloaded bytes.
Set `GH_WRITE_GROUP` to `issues`, `pulls`, `resources`, `releases` or
`workflow` to run one group. The dispatch workflow skips its only job.
Delete the repository afterwards. It retains commits, branches, merged
pull requests and a changed description.

## Integration boundaries

- Codespace management uses GitHub REST. The [Dev Tunnels service](https://learn.microsoft.com/azure/developer/dev-tunnels/security)
  receives separate management and connect tokens. `internal/github/relay`
  follows Microsoft's [v1 client](https://github.com/microsoft/dev-tunnels/blob/v0.2.0/go/tunnels/ssh/client_session.go).
  The host announces ports and the client opens `forwarded-tcpip` channels
  over SSH inside WSS. [moonbit_openssh 0.2.4](https://github.com/riantr/moonbit_openssh)
  requires a custom Wasm socket host and lacks an async transport. We use
  core WebSocket and MoonCrypt for the subset required by this relay.
  The transport negotiates P-256 ECDH, P-256 or P-384 ECDSA host keys,
  AES-256-CTR and HMAC-SHA-256 in encrypt-then-MAC mode. It checks advertised
  host keys when present.
- `internal/github/codespaces` uses MoonRPC for the [internal services](https://github.com/cli/cli/tree/v2.102.0/internal/codespaces/rpc)
  on port 16634. System OpenSSH handles terminal sessions, copying and log
  commands over forwarded loopback ports. The CLI generates an Ed25519
  identity in OpenSSH format when it cannot find a usable pair.
- JSON templates implement a subset of [Go templates](https://pkg.go.dev/text/template)
  and [gh formatting functions](https://cli.github.com/manual/gh_help_formatting).
  The evaluator handles nested JSON, blocks, pipelines, common `printf` verbs
  and noninteractive table output. MoonLogQL templates consume string labels
  and a log line. Standalone printf commands do not expose a typed template
  evaluator. The CLI uses MoonDate for calendar conversion and MoonUCD for
  terminal cell widths.
- Attestation verification uses Sigstore with SHA-256 file digests.
  `trusted-root` reads the bundled roots. It does not refresh TUF metadata
  or fetch OCI attestations.
- Extension installation supports Git and local scripts, including MoonBit
  scripts. Copilot launches an installed CLI. Precompiled extension downloads
  and automatic Copilot installation are outside this implementation.
- Tests cover noninteractive output and isolated skill directories. Interactive
  menus, multi-agent skill discovery and extension browsing have limited
  support. Use a disposable checkout for manual installation tests.
