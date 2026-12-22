# cli/gh

A GitHub CLI written in MoonBit. MoonX runs the Wasm executable directly.

```text
moonx cli/gh --help
moonx cli/gh --anonymous repo view cli/cli --json nameWithOwner,defaultBranchRef
moonx cli/gh auth status
moonx cli/gh pr list -R cli/cli --limit 5 --json number,title
moonx cli/gh issue view 123 -R OWNER/REPO --comments
moonx cli/gh pr checks 123 -R OWNER/REPO --watch
moonx cli/gh run list --limit 5
moonx cli/gh api 'repos/{owner}/{repo}/pulls' --paginate --jq '.[].title'
moonx cli/gh release verify v2.103.3 -R cli/cli
```

MoonX resolves the published package. To run your checkout, use
`moon run . -- --help` from the repository root.

## Accounts and repositories

Use `GH_TOKEN` or `GITHUB_TOKEN` for GitHub.com. For Enterprise set `GH_HOST`
and `GH_ENTERPRISE_TOKEN` or `GITHUB_ENTERPRISE_TOKEN`. This follows the
[GitHub CLI environment conventions](https://cli.github.com/manual/gh_help_environment).
An environment token for a non-default host requires an explicit matching
`GH_HOST` or `api --hostname`. Use `--anonymous` for public REST reads.
GitHub GraphQL needs authentication.

The client reads `config.yml` and `hosts.yml` under `GH_CONFIG_DIR`,
`$XDG_CONFIG_HOME/gh` or `~/.config/gh`. Changes made by `auth`, `alias` and
`config` affect that directory. Set a separate `GH_CONFIG_DIR` if another
client manages your accounts. The active name selects an entry from
`users` for that host. Only per-user credentials are read and written.

* `auth login --with-token` reads a token from stdin. On macOS the default
  credential store uses the system Keychain. On other systems use environment
  variables, or explicitly opt into plaintext with `--insecure-storage`.
* For browser login or refresh, set `GH_OAUTH_CLIENT_ID` to your OAuth app's
  client ID and enable [device flow](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow).
* `auth setup-git` writes a host-scoped HTTPS credential helper to global
  Git configuration. It needs MoonX on the Git process's PATH.
* Select a repository with `-R [HOST/]OWNER/REPO`, `GH_REPO`, or a Git
  remote. `repo set-default` selects the preferred remote. For `api` use
  `GH_REPO` with placeholders. Local Git operations require Git.
* `config set git_protocol ssh` selects SSH for Git remotes. The default
  is HTTPS. Use the command names shown in help, such as `pr list` and
  `ruleset list`. You can define shortcuts with `alias set`, for example
  `moonx cli/gh alias set co 'pr checkout'`.

## Commands and limits

Run `moonx cli/gh help COMMAND`
and `moonx cli/gh COMMAND SUBCOMMAND --help` to see supported flags.
This release focuses on non-interactive use. It covers auth, config, alias,
API, repository, browse, status, issue, PR, label, discussion, search,
release, run, workflow, cache, project, org, ruleset, gist, variable,
secret, SSH and GPG key commands, plus completion, licenses and version.

* Supply explicit values for prompts, PR merge strategies, and write
  confirmations. Push a PR branch before creating the PR. Interactive
  pickers, editor flows, shell aliases and integrations such as Codespaces,
  extensions and Copilot are outside this release.
* Output wording, table layout, completion depth, flags, JSON field coverage,
  jq and Go template functions vary from upstream. Some nested GraphQL
  collections return at most 100 entries. A failed operation with several
  steps can leave earlier steps applied.
* Each HTTP response is bounded at 32 MiB. `api --cache` is opt-in for GETs.
  Cached response data is private to the local user and stored unencrypted
  under `GH_CACHE_DIR/moonx-http` or the user cache directory. Clear with
  `config clear-cache`. Verbose output omits HTTP bodies and credentials.
* Immutable release verification uses the pinned GitHub.com trust root
  from moonrockz/sigstore and requires a signed SHA-256 subject. Enterprise
  release roots and standalone attestation commands are outside this scope.
  Secret uploads support Actions and Dependabot at the scopes shown by
  `secret set --help`.

## Development

From the repository root, use a MoonBit toolchain with core async,
argparse and archive/zip support. Development was tested with moonc
1.0.0-rc2+ca74ebe6d.

```text
moon check --deny-warn
moon test --deny-warn
moon test --release --deny-warn
moon build --release --deny-warn --target wasm .
moonx tests/wasm_contract.mbtx
```

Tests use injected HTTP responses and synthetic credentials. No GitHub
account is needed. See `licenses` and the license files in this module for
third-party notices.
