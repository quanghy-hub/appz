# ADR-0002: Toolchain pinning

- Status: Accepted
- Date: 2026-12-01

## Context

Appz has no compile-time dependencies outside AppzKit, but it depends heavily on *codegen and lint*
tooling: XcodeGen turns `project.yml` into `.xcodeproj`, SwiftFormat and SwiftLint define what "clean"
means. None of that was pinned. CI did a bare `brew install xcodegen swiftlint swiftformat fd`, so a
Homebrew formula bump could:

- introduce new SwiftFormat rules → a previously green PR turns red with no code change;
- change SwiftLint's rule defaults → `--strict` findings appear out of nowhere;
- change XcodeGen's project output → a regenerated `.xcodeproj` differs from what contributors build;
- silently invalidate caches, because nothing keyed the caches on tool versions.

`project.yml` also asks for Swift 6 language mode (`SWIFT_VERSION: 6.0`), so the compiler major
version matters as much as the linters.

## Decision

1. **Pin the four tools with env vars in one obvious place per surface.**
   `.github/workflows/*.yml` declare `XCODEGEN_VERSION`, `SWIFTLINT_VERSION`, `SWIFTFORMAT_VERSION`,
   `FD_VERSION` in a workflow-level `env:` block; the root `Makefile` declares the same variables so
   `make doctor` and local scripts see identical pins. Both files carry a "keep in sync" comment.
2. **Install via `scripts/ci/install-tooling.sh`**, which for each tool:
   - probes `<formula>@<pinned-version>` on Homebrew and uses it only if that formula actually exists
     (true for e.g. `postgresql@16`, false for all four tools here);
   - otherwise installs the unversioned formula and, if the resolved version differs from the pin,
     emits a `::warning::` annotation instead of failing the job.

   Failing the build on drift would let Homebrew break CI independently of the code under review; the
   annotation plus the cache key below keeps the drift visible without that failure mode.
3. **Key the Homebrew cache on the pins**, not just the OS: a pin change invalidates the bottle cache,
   so "pinned in YAML, cached binary from last month" cannot happen.
4. **`make doctor` reports drift.** It prints every tool's installed version beside its pin and exits
   non-zero under `STRICT=1` (used by preflight workflows), 0 otherwise so the target is safe to run on
   a docs-only machine.
5. **`make hooks`** installs `scripts/pre-commit`, which runs the same SwiftFormat/SwiftLint versions as
   CI. Contributors who bypass Homebrew pins therefore find out locally, before CI does.
6. **Swift version is pinned separately** in `.swift-version` (`6.0`, matching `SWIFT_VERSION` and
   `--swiftversion` in `.swiftformat`) while CI selects the newest installed Xcode (`DEVELOPER_DIR`).
   `.swift-version` is the machine-readable pin for `swiftenv`/`mise`-style managers; `make doctor`
   only *informationalises* a newer local Swift, because upgrading Xcode is routine and should not look
   like a broken setup.

### Tested versions (the pins above)

| Tool | Pin | Used by | Verified on |
| --- | --- | --- | --- |
| XcodeGen | 2.49.0 | `make generate`, project generation | macOS 26.2 arm64, GitHub `macos-14` |
| SwiftLint | 0.65.1 | `lint-all`, `*-strict` targets, pre-commit | same |
| SwiftFormat | 0.64.7 | `format-all`, `--lint`, pre-commit | same |
| fd | 10.5.2 | `seek`'s bundled `fd` indexer, `make doctor` | same |
| Swift | 6.0 (language mode) | `SWIFT_VERSION`, `.swift-version` | Xcode 16 and newer |
| Xcode | newest installed (`DEVELOPER_DIR`) | `xcodebuild test`, `swift test` | 16.x / 26.x |

## Consequences

- A Homebrew bump can no longer change lint results or project output by surprise; the pin only moves
  when someone edits the `env:` block and the Makefile together and re-runs `static` + `make doctor`.
- Because Homebrew has no versioned formulae for these four tools, a fresh runner may still install a
  newer version; the `::warning::` annotation and cache key make that loud rather than silent.
- Two files must be kept in sync. Mitigation: the pins sit at the top of each file with a comment, and
  `static` fails on YAML that does not parse, so a typo surfaces immediately.
- Pinning blocks the "just upgrade everything" path; that is the point.

## Revisit when

- `mise`/`asdf` is adopted → generate `.tool-versions` from this ADR and delete the env-var duplication
  (the `brew` probe remains the CI fallback).
- Homebrew ships versioned formulae (or we vendor release binaries/bottles) → make the exact pin
  mandatory and turn the drift warning into a hard failure.
- The repo needs a second Swift language mode (e.g. app code on 6.0 while a tool stays on 5.10) →
  pin per-package with `swift-tools-version` and record it here.
