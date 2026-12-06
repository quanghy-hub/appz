# Contributing to Appz

Appz is a monorepo of four macOS utilities (`monitor`, `tapmouse`, `translat-z`, `seek`) on top of one
shared Swift package (`shared/AppzKit`) and one XcodeGen spec per app. This file covers the mechanics:
how to set up, which gates to run, how parallel work is partitioned, and how commits read.

Architecture: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) ·
Infrastructure decisions: [`docs/adr/`](docs/adr/README.md) ·
Per-app detail: `AGENTS.md` in each app directory.

## 1. Setup

Requirements: macOS 14.4+, Xcode 16 or newer (Swift 6 language mode), Homebrew.

```bash
brew install xcodegen swiftlint swiftformat fd   # version pins: see docs/adr/ADR-0002-toolchain-pinning.md
make doctor        # versions vs pins, xcode-select, missing tools
make hooks         # install scripts/pre-commit into .git/hooks/pre-commit
make build-all     # generate every .xcodeproj and build
```

`make doctor` exits 0 by default and reports drift; `make doctor STRICT=1` fails on a missing or
mismatched tool (useful in a preflight script). Don't fight the toolchain pins: if `doctor` shows a
drift you did not intend, `brew install` the pinned version rather than bumping the pin.

## 2. Commands

Root (fan-out over all apps + AppzKit):

| Command | What it does |
| --- | --- |
| `make doctor` | Toolchain report (pins, versions, `xcode-select`, hook state) |
| `make format-all` | SwiftFormat everything |
| `make lint-all` | `swiftformat --lint` + `swiftlint --strict` everywhere (the CI `static` gate) |
| `make test-all` | Every suite; prints a per-module ✅/❌ summary and exits non-zero at the end |
| `make coverage-all` | Per-module coverage into `.build/coverage/` (no threshold) |
| `make tsan` | `swift test --sanitize=thread --package-path shared/AppzKit` |
| `make generate-all` / `make build-all` / `make clean-all` | XcodeGen, build, cleanup |
| `make hooks` / `make hooks-check` | Install / verify the pre-commit hook |

Per app (`make -C <app> <target>`): `format`, `format-check`, `lint`, `lint-strict`, `test`, `check`,
`coverage`, `build`, `build-verify`, `install`, `run`, `generate`, `clean`. Metadata lives in
`<app>/project.yml` — never edit a generated `.xcodeproj`.

## 3. Gates

Run the narrowest gate that covers your change, then the full one before opening a PR:

```bash
make -C seek lint-strict && make -C seek test     # app-scoped work
make lint-all && make test-all                    # repo-wide / shared/AppzKit work
```

CI mirror (`docs/adr/ADR-0001-ci-split-and-hardware-tests.md`):

| Job | Command | Blocking? |
| --- | --- | --- |
| `static` | `make lint-all` | yes |
| `unit` (matrix: AppzKit, monitor, translat-z, seek, tapmouse-core) | `swift test --package-path shared/AppzKit`, `make -C <app> test`, `make -C tapmouse test-fast` | yes, per module |
| `integration` (tapmouse full XCTest) | `make -C tapmouse test` | **no**, advisory until a `self-hosted, macos, appz-hw` runner exists |
| `appzkin-tsan` (weekly + AppzKit PRs) | `make tsan` | **no**, advisory |
| `Coverage` (main / nightly) | `make coverage-all` | no threshold; artifacts only |

Consequences for reviewers: do not merge on "only the tapmouse integration job is red" without checking
the log, and do not chase a red TSan job on someone else's PR — open an issue instead.

## 4. Parallel / sub-fleet work

Large changes are split across several agents or worktrees running concurrently in the same repo. To
keep that safe:

- **One owner per app directory.** While a module is owned by a task, nobody else edits its `Sources/`,
  `Tests/`, `project.yml` or `Makefile`. Infrastructure (`Makefile`, `.github/workflows/`, `scripts/`,
  `docs/`) is owned separately and must not touch app source.
- **Never run repo-wide gates mid-flight** (`make test-all`, `make lint-all`, `make build-all`) while
  other agents are editing app modules: results are non-deterministic and the noise is expensive.
  Scope gates to your module (`make -C <app> test`).
- **No destructive git.** No `git checkout --`, `git stash`, `git reset --hard`, `git clean` or branch
  switching in a shared working tree — it silently discards another agent's in-progress edits.
  Worktrees live under `.worktrees/` (gitignored) when isolation is needed.
- **No commits from agents.** Agents leave changes in the working tree; the caller reviews and commits.
- **Shared code is a coordination point.** A change in `shared/AppzKit` or `shared/Config` affects all
  four apps: run `make lint-all` and the AppzKit suite, and mention the fan-out in the PR description.

## 5. Commit style

[Conventional Commits](https://www.conventionalcommits.org), imperative mood, scope = app or area:

```text
feat(seek): rank results by recency before fuzzy score
fix(monitor): stop audio tap leak when a process exits
perf(tapmouse): skip re-normalising unmodified mouse events
docs(adr): record the CI split and hardware-test policy
chore(ci): pin SwiftLint to 0.65.1
```

Rules: one logical change per commit; `feat`/`fix`/`perf`/`refactor`/`docs`/`test`/`build`/`chore`;
scopes `monitor`, `tapmouse`, `translat-z`, `seek`, `appzkin`, `ci`, `docs`, `adr`, `repo`;
subject ≤ 72 chars, no trailing period; put the *why* in the body. Reference the ADR when a change
touches infra policy. Regenerated `.xcodeproj`/`.build` artefacts are never committed.

## 6. Pre-commit hook

`make hooks` installs `scripts/pre-commit`: `swiftformat --lint` per config root and
`swiftlint --strict` per changed module, on staged Swift files only. It is a fast approximation of the
`static` job — always run `make lint-all` before a PR because the hook only sees staged files.

Escape hatches: `git commit --no-verify` (one commit), `PRECOMMIT_SKIP=1` (hook stays installed),
`PRECOMMIT_STRICT=1` (fail if the tools are missing instead of skipping), and
`PRECOMMIT_FILES='monitor/Sources/Foo.swift' scripts/pre-commit` to try the hook without staging.

## 7. Changing infrastructure

Anything in `.github/workflows/`, the root `Makefile`, `scripts/` or `shared/make/` is infrastructure:
keep it app-agnostic, verify YAML parses (`ruby -ryaml -e 'Dir[".github/workflows/*.yml"].each { |f| YAML.load_file(f) }'`),
give every job an explicit `timeout-minutes`, and record policy changes as an ADR in `docs/adr/`
(see `docs/adr/README.md` for the template).
