# cli/gh

A GitHub CLI written in MoonBit for the terminal and CI. Review pull
requests, find failed Actions runs, and query the GitHub API.

## Quick start

[MoonX](https://docs.moonbitlang.com/en/stable/toolchain/moon/moonx.html)
downloads and runs the Wasm package. Sign in first. Set
`GH_TOKEN` or `GITHUB_TOKEN` for GitHub.com. On macOS, you can also pipe a token
to `moonx cli/gh auth login --with-token` to store it in Keychain.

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
moonx cli/gh pr list --limit 5 --json number,title
moonx cli/gh run list --status failure --limit 5
moonx cli/gh api 'repos/{owner}/{repo}/issues' --jq '.[].title'
```

To target another repository once, use `moonx cli/gh pr list -R cli/cli`.
Add `--help` to any command to see its flags.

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
