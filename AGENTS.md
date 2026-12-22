# Project Agents.md Guide

This is a [MoonBit](https://docs.moonbitlang.com) project.

## Project-specific architecture

The repository root is the single Wasm executable module `cli/gh`. Continue
GitHub work on `master`. Keep MoonHub work on `codex/moonhub-adapter`.

- `main.mbt` assembles the HTTP backend, process and file adapters, configuration
  store and cache. Keep application code in `internal/`.
- `internal/cli` owns command declarations, arguments, help and completion.
  `internal/application` coordinates commands, output and exit status.
- `internal/github` owns requests, origin checks, credentials on the wire and
  response handling. Typed operations live in `internal/github/operations`.
  Use GitHub REST and GraphQL. Keep credentials out of diagnostics.
- `internal/config` owns settings and accounts. `internal/host` defines the
  application I/O contract. File and process adapters live in its `wasm` and
  `process` subpackages.
- Exercise command behavior in `tests/commands` with injected services. Run
  `moon build --release --target wasm .` and `moonx tests/wasm_contract.mbtx`
  to check the real executable. Keep account and repository tests isolated.
- Prefer suitable community/upstream MoonBit packages before implementing a
  general capability. Keep project code focused on provider policy; record why
  an existing package is unsuitable before replacing it. Project sources and
  automation remain MoonBit (`.mbt`/`.mbtx`); upstream FFI is allowed.

See [README.md](README.md) and [CONTRIBUTING.md](CONTRIBUTING.md) for
usage, dependencies, package boundaries and the verification commands.

## Project Structure

- MoonBit packages are organized per directory; each directory contains a
  `moon.pkg` file listing its dependencies. Each package has its files and
  blackbox test files (ending in `_test.mbt`) and whitebox test files (ending in
  `_wbtest.mbt`).

- In the toplevel directory, there is a `moon.mod` file listing module
  metadata.

## Coding convention

- MoonBit code is organized in block style, each block is separated by `///|`,
  the order of each block is irrelevant. In some refactorings, you can process
  block by block independently.

## Tooling

- `moon fmt` is used to format your code properly.

- `moon ide` provides project navigation helpers like `peek-def`, `outline`, and
  `find-references`. See $moonbit-agent-guide for details.

- `moon info` is used to update the generated interface of the package, each
  package has a generated interface file `.mbti`, it is a brief formal
  description of the package. If nothing in `.mbti` changes, this means your
  change does not bring the visible changes to the external package users, it is
  typically a safe refactoring.

- In the last step, run `moon info && moon fmt` to update the interface and
  format the code. Check the diffs of `.mbti` file to see if the changes are
  expected.

- Run `moon test` to check tests pass. MoonBit supports snapshot testing; when
  changes affect outputs, run `moon test --update` to refresh snapshots.

- Prefer `assert_eq` or `assert_true(pattern is Pattern(...))` for results that
  are stable or very unlikely to change. For snapshot tests that record
  structured debugging output, derive `Debug` and use `debug_inspect`, rather
  than deriving `Show` for debugging. For solid, well-defined results (e.g.
  scientific computations), prefer assertion tests. You can use
  `moon coverage analyze > uncovered.log` to see which parts of your code are
  not covered by tests.
