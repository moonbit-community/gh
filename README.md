# cli/gh

A GitHub CLI written in MoonBit for the terminal and CI. Review pull
requests, find failed Actions runs, and query the GitHub API.

## Quick start

[MoonX](https://docs.moonbitlang.com/en/stable/toolchain/moon/moonx.html)
downloads and runs the Wasm package. Sign in first. Set
`GH_TOKEN` or `GITHUB_TOKEN` for GitHub.com. Run `moonx cli/gh auth login`
to choose browser login or paste a token without echo. On macOS, tokens
are stored in Keychain by default. For scripts, pipe a token to
`moonx cli/gh auth login --with-token`.

For browser sign-in, set `GH_OAUTH_CLIENT_ID` to the client ID of an OAuth
app with [device flow](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow)
enabled. Run `moonx cli/gh auth login --web` with token environment variables
unset. `auth refresh` reuses the public client ID saved for that account.
`--insecure-storage` saves tokens in plain text.

```sh
moonx cli/gh auth status

# Print the Actions URL without opening a browser
moonx cli/gh browse -R moonbit-community/gh --actions -n
# https://github.com/moonbit-community/gh/actions

moonx cli/gh repo view cli/cli --json nameWithOwner
# {"nameWithOwner":"cli/cli"}
```

`moonx cli/gh` uses the newest version in your local package index.
Run `moonx cli/gh@latest --version` to refresh the index and print the latest version.

## Work in a repository

For GitHub Enterprise Server, set `GH_HOST` and `GH_ENTERPRISE_TOKEN`.
Use `GH_CONFIG_DIR` to keep accounts and aliases separate from other GitHub clients.

Run these commands in a Git checkout or set `GH_REPO=OWNER/REPO`.
The `api` command fills in `{owner}` and `{repo}` from the selected repository.

```sh
moonx cli/gh pr list --limit 5 --json number,title \
  --template '{{range .}}{{tablerow .number .title}}{{end}}{{tablerender}}'
moonx cli/gh run list --status failure --limit 5
moonx cli/gh api 'repos/{owner}/{repo}/issues' --jq '.[].title'
```

To target another repository once, use `moonx cli/gh pr list -R cli/cli`.
Add `--help` to any command to see its flags.

Use the arrow keys or type to filter menu choices. Press Esc to cancel.
Set `GH_PROMPT_DISABLED=1` in scripts. In a terminal, `issue create` and
`pr create` can prompt for missing fields and open your editor before submission.

## Branches and scripts

`repo sync` checks the working tree before updating the current branch.
Save staged, unstaged and untracked files first. `--force` can still move
a local branch past commits that exist only on that branch. Keep a backup
branch if you need those commits. `pr checkout --force` preserves current
edits when creating a branch and stops on conflicting files. To reset an
existing local branch for a fork, specify `--branch` explicitly.

For `pr create`, push your branch first or use `--head OWNER:BRANCH` to
select an existing branch. Interactive pushes and forks require a choice.
On a repository with a merge queue, `pr merge` can enqueue without a strategy.
Wait for the merge to complete before deleting the branch.

Like GitHub CLI 2.102.0, `run view --json conclusion --exit-status` returns
success when the export succeeds, even for a failed run. Inspect `conclusion`
in scripts. For `pr checks --json`, inspect the `bucket` values. Use plain
`pr checks` for the failed and pending exit codes.

`issue edit` accepts several issues in one repository. A partial failure
returns a nonzero exit code and lists the failed numbers. Check the reported
issues before retrying. Successful changes are already saved.

`release create TAG file.zip#label --notes TEXT` uploads to a draft before
publishing. If an upload fails, inspect the draft before resuming. File
downloads are staged beside their destination and renamed after completion.
The default terminal output path checks for escape sequences in memory and
retains a 32 MiB limit. Use a file for larger assets.

## Verify a release

```sh
moonx cli/gh release verify v2.102.0 -R cli/cli --format json
moonx cli/gh release verify-asset v2.102.0 gh_2.102.0_checksums.txt -R cli/cli
```

The second command expects the asset in the current directory.
Use `attestation verify FILE -R OWNER/REPO` for a build artifact. For a
container image, pass `oci://REGISTRY/NAME:TAG` and add `--bundle-from-oci`
to read the attestations from the registry.

Run `moonx cli/gh attestation trusted-root --verify-only` to refresh the
trust metadata. For offline file verification, save the output without
`--verify-only` and pass it to `--custom-trusted-root` along with `--bundle`.

## Extensions

Use `extension browse` to filter repositories and preview their READMEs.
Run `extension install OWNER/gh-NAME --pin TAG` for a precompiled release
or `extension install ./gh-NAME` for a local extension. Inspect updates with
`extension upgrade --all --dry-run`. On Apple Silicon, `codesign` applies
an ad-hoc signature to native binaries. This does not verify the publisher.
Only run extensions you trust. They can access your environment.

## Connect to a Codespace

Use a token with Codespaces access. SSH sessions and creation logs require
system `ssh`. File transfers also require `scp`. Connecting can start a stopped
Codespace. Use `-c NAME` to select one in a script.

```sh
moonx cli/gh cs list
moonx cli/gh cs ssh -c NAME -- pwd
moonx cli/gh cs cp -c NAME --expand README.md remote:/tmp/README.md
moonx cli/gh cs logs -c NAME --follow
moonx cli/gh cs ports forward -c NAME 8080:8080
```

The copy example uses `--expand` for OpenSSH installations that default to SFTP.
Use it only with trusted paths because it enables remote shell expansion.

`cs jupyter` opens JupyterLab in the browser. `cs rebuild` rebuilds the
container using cached layers unless you pass `--full`.

[Contributing](https://github.com/moonbit-community/gh/blob/master/CONTRIBUTING.md)
explains how to build and test the CLI locally.
