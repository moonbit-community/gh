# Working on cli/gh

The package layout follows [MoonJust's executable](https://github.com/moonbit-community/MoonJust/blob/e855bbc16113227fa7a5c76dd0eaa71002b6faf1/main.mbt).
The root owns the lifetime of the HTTP backend and connects the host services.
Everything that implements a command lives under `internal/`. A command can
stream binary data or several pages to stdout, so the application writes to
injected streams as results arrive.

## Adding a command

1. Update the pinned command catalog in `internal/cli` as described below.
   `command.mbt` selects the dispatch target and root help category.
   `flags.mbt` consumes options, `positionals.mbt` binds operands, and
   `validation.mbt` checks command requirements once the account is known.
   Keep checks that precede sign-in in the parser. Parsing has no filesystem,
   Git or network dependencies.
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
`internal/host/process` invokes Git, the browser, macOS Keychain and `codesign` directly.
`internal/config` owns YAML settings, aliases and account selection.

The client uses gaato/mttp, moonjq, YAML, Snappy, mooncrypt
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
moon fmt --check tests/upstream.mbtx
```

Review the generated interfaces when changing package boundaries. Use
`moon run . -- COMMAND` to exercise the local checkout.

## Comparing behavior with GitHub CLI

Build the release Wasm first. Set `GH_REFERENCE` to the absolute path of the
[official gh 2.102.0 executable](https://github.com/cli/cli/releases/tag/v2.102.0)
for the host platform.

```sh
export GH_REFERENCE=/path/to/gh
moonx tests/upstream.mbtx
GH_COMPARE_LEAVES=1 moonx tests/compare.mbtx
moonx tests/compare.mbtx
moon test tests/commands/reference_test.mbt
moon test tests/commands/codespace_test.mbt
moon test internal/github/relay
```

The upstream check follows [cmd's spelling and behavior checks](https://github.com/moonbit-community/cmd/blob/8b240cd5/tools/README.md).
It enumerates the [reference tree](https://github.com/cli/cli/blob/v2.102.0/pkg/cmd/root/help_reference.go)
and launches both executables with isolated configuration, empty stdin and
a blocked proxy. It compares exit code, stdout and stderr exactly for help,
defaults, shell scripts and parser probes. An invalid trailing flag checks
that each earlier option was consumed. Separate checks cover the actual
dependency licenses, device login without a client ID and offline trust
metadata failures. These outputs depend on the implementation or transport.
The client also identifies its own build and telemetry policy.

Pushes, pull requests and manual runs use the same Wasm checks on
Ubuntu 24.04 x64, macOS 26 ARM64 and Windows 2025.
For local macOS acceptance, use the commands above with the official macOS
binary for your architecture.

The Linux x64 job verifies the archive checksum and regenerates the catalog
before comparing it with the committed files. When upgrading, change the
version and checksum together, then run the following with the new binary.

```sh
moonx tests/upstream.mbtx --generate
moon fmt internal/cli
git diff -- internal/cli
```

Review new paths, flag types, enum choices and examples before updating
the expected counts. The generator reads help and probes string enums.
The resulting `catalog.mbt` supplies accepted spellings, short aliases,
diagnostics, JSON field names, help and completion. A dedicated token
parser implements explicit Boolean assignments, command-specific `-h`
and clustered short flags in input order. Core argparse could not express
those pflag rules and diagnostic ordering through its command declarations.
Static topics and Cobra's shell templates live in `documentation.mbt` and
`completion_scripts.mbt`. The shipped command never invokes the reference
client. The [GitHub CLI text](LICENSE.gh.txt) and [Cobra templates](LICENSE)
retain their respective licenses.

The leaf check compares argument failures on every leaf and four invalid
invocations on each command with JSON field selection. The invalid trailing
flag intentionally stops dispatch. Report parser counts separately from
successful commands, sign-in errors and other matched failures.

For a behavior change, exercise a successful invocation with representative
data. Check the values that a script consumes through jq, the exit status and
the resulting state. Include explicit false and omitted flags when their
meanings differ. For multi-target writes check every target and a partial
failure. Use the disposable Git repositories in `tests/commands/git_test.mbt`
to inspect the index, file contents, branch tips and tracking configuration.

The offline suite compares JSON as data, checks signed-out behavior and exercises
commands with synthetic accounts. The request tests in `reference_test.mbt`
compare REST operations, request bodies and piped output. The reference
client uses a loopback proxy with synthetic credentials and responses.
The proxy never forwards requests. Without `GH_REFERENCE`, `moon test`
still checks the MoonBit implementation against the fixtures. Linux CI
reruns these tests with the pinned binary, including repository counts,
job step timestamps, and JSON export of a failed run. These tests run
without a GitHub account or access to a writable repository.

The Codespaces tests use a local WebSocket relay and a MoonRPC HTTP/2 server.
With `GH_REFERENCE` set, the official CLI negotiates SSH with the test relay
and runs the same RPCs. On POSIX, the test captures SSH and SCP arguments
using temporary command stand-ins. It also exchanges binary data through
the reference CLI's forwarded ports. No test needs a paid Codespace.

Set `GH_REFERENCE_SOURCE` to the root of a [gh 2.102.0 source checkout](https://github.com/cli/cli/tree/v2.102.0/pkg/cmd/attestation/test/data)
when running `moonx tests/compare.mbtx` to add offline signature checks.
Both clients use the same bundled trust roots. Cases include reusable
workflows, mismatched issuers and digests, missing verification material
and a different artifact paired with a valid bundle.

With `GH_TOKEN` set, run `GH_COMPARE_LIVE=1 moonx tests/compare.mbtx` for
read-only checks against public repositories. The script also compares a
downloaded asset, verifies its signed release, refreshes both TUF mirrors
and checks a public GHCR image with registry-hosted evidence. It logs retries for
transport errors. Rapidly changing lists can differ between requests.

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
  The evaluator supports scoped variables, named templates, sorted object
  iteration, loop control, pipelines, escaping helpers and tables. MoonNum
  handles numeric formatting for the supported `printf` verbs. String
  indexing returns UTF-8 bytes and `len` counts bytes as in Go.
  ANSI styles use a restricted set of numeric SGR parameters to keep data
  out of control sequences. MoonLogQL templates consume string labels
  and a log line. Standalone printf commands do not expose a typed template
  evaluator. The CLI uses MoonDate for calendar conversion and MoonUCD for
  terminal cell widths.
- [Device authorization](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow)
  uses the caller's `GH_OAUTH_CLIENT_ID`. The public ID stays with the account
  for refresh. A new environment override takes priority and token login
  clears the association. Tests inject OAuth responses and storage. The [refresh flow](https://github.com/cli/cli/blob/v2.102.0/pkg/cmd/auth/refresh/refresh.go)
  preserves the minimum scopes, applies removals last and checks the active
  account before saving. Plaintext storage mirrors the active token in
  `hosts.yml`. Keychain entries stay scoped to the host and username.
- The Wasm terminal adapter uses [moonbit-community/tty](https://github.com/moonbit-community/tonyfettes-tty)
  and its embedded C helper for raw key events and hidden token input.
  It restores terminal state on cancellation. A `TTY_SIDECAR` override
  disables raw prompts so credentials never go to an external helper.
  Numbered menus remain available with `GH_ACCESSIBLE_PROMPTER=1` or
  `TERM=dumb`. If hidden input is unavailable, pipe the token through
  `--with-token`. Use `GH_PROMPT_DISABLED=1` to disable prompts.
- [Attestation verification](https://cli.github.com/manual/gh_attestation_verify)
  uses Sigstore with SHA-256 digests. File downloads can also look up SHA-512
  subjects. Offline verification requires both a local bundle and a local
  trust root.
- [Registry authentication](https://docs.docker.com/reference/api/registry/auth/)
  uses anonymous access or the matching inline Docker `auths` entry. The CLI
  requests pull access only. External credential helpers are unsupported.
  The [OCI referrers API](https://github.com/opencontainers/distribution-spec/blob/main/spec.md#listing-referrers)
  and fallback tag locate evidence. The client checks exact manifest and
  layer digests, then applies the same Sigstore policies as for local files.
  MoonOCI builds image layouts and does not provide a registry client.
- [Trusted root updates](https://cli.github.com/manual/gh_attestation_trusted-root)
  pin SHA-256 digests of [Sigstore root 16](https://tuf-repo-cdn.sigstore.dev/16.root.json)
  and [GitHub root 10](https://tuf-repo.github.com/10.root.json). Both matched
  the roots independently verified by a fresh gh 2.102.0 installation.
  `internal/github/trust` implements the [TUF update steps](https://theupdateframework.github.io/specification/latest/)
  for top-level `trusted_root.json`, P-256 signatures and SHA-256 targets.
  It checks old and new thresholds on rotation and revalidates cached metadata
  before use. The cache lasts up to one day and `trusted-root` forces a refresh.
  A custom HTTPS mirror requires an independently trusted `--tuf-root`.
  Delegated targets and other key schemes are unsupported.
  MoonTUF 0.3.0's full client requires an older MoonCrypt RSA API. The CLI
  uses its signed JSON parser and canonical encoder with MoonCred's signature
  verifier to keep the same MoonCrypt version as the HTTP and Sigstore stack.
- [Extension installation](https://github.com/cli/cli/blob/v2.102.0/pkg/cmd/extension/manager.go)
  searches release assets by platform suffix before cloning a script.
  The Wasm host reads the runner's machine type on Linux and macOS and
  uses the processor environment on Windows. Downloads use the repository
  asset ID and check the SHA-256 digest when GitHub supplies one. This
  checks file integrity only. Installation never runs the downloaded file.
  Binary upgrades stage the executable and manifest together. Apple Silicon
  prefers native releases and allows Intel binaries when Rosetta is installed.
  The interactive browser supports filtering, README previews and confirmed
  installation. Native Apple Silicon assets are signed ad hoc with
  `/usr/bin/codesign` before activation. A signing failure discards the
  staged directory and preserves the active version. Local extensions can
  be MoonBit scripts. Automatic Copilot installation remains unsupported.
