# ADR-0001: CI split and hardware tests

- Status: Accepted
- Date: 2026-12-01

## Context

Until now `.github/workflows/ci.yml` ran one job: `make lint-all` followed by `make test-all` on
`macos-14`, with a 60-minute timeout. That had four problems:

1. **Slow feedback for style nits.** A SwiftFormat finding cost the price of the whole test matrix,
   because lint ran inside the same serial job that builds every app.
2. **First failure aborts everything.** `make test-all` stopped at the first failing module, so a red
   monitor suite hid whether seek/translat-z were green.
3. **Hardware-dependent tests mixed in.** `make -C tapmouse test` boots the real app
   (`TapMouseAppTests`) and drives the `CGEvent.tapCreate` / `AXIsProcessTrusted` path. On a
   GitHub-hosted VM the Accessibility and Input Monitoring TCC grants cannot be persisted, so this
   suite is inherently flaky there and yet was gating every PR.
4. **No slow-signal jobs.** TSan and coverage were not run at all, because there was nowhere to put
   them that did not make the PR path even slower.

## Decision

Split CI into fast, independently-failing jobs, and move slow/hardware-bound signals off the PR
feedback path:

| Workflow | Job | Gate | Purpose |
| --- | --- | --- | --- |
| `ci.yml` | `static` | required | `swiftformat --lint` + `swiftlint --strict`, no compilation (~2 min) |
| `ci.yml` | `unit` | required, `fail-fast: false` matrix | AppzKit (SwiftPM), monitor, translat-z, seek (unhosted xcodebuild), tapmouse `CoreChecks` |
| `ci.yml` | `integration` | **advisory** (`continue-on-error: true`) | tapmouse full XCTest (`TapMouseCoreTests` + `TapMouseAppTests`) |
| `sanitizers.yml` | `appzkin-tsan` | **advisory** | `swift test --sanitize=thread --package-path shared/AppzKit`, weekly + on AppzKit PRs |
| `coverage.yml` | `module` matrix | informational, off the PR path | per-module `.xcresult` / `--enable-code-coverage` artifacts on `main`, nightly, on demand |

Gating rules, in order of priority:

- `static` must pass before anything else is worth waiting for; it is the cheapest signal and is the
  first required check.
- Every `unit` matrix entry is its own required check, so each module is gated independently and a
  single module's failure cannot mask the others.
- `integration` and TSan are **not** required checks yet. They are allowed to be red; their job is to
  produce evidence, not to block.
- Coverage has no threshold. Artifacts are uploaded for 14 days; a threshold is only added once a
  stable baseline exists.
- Every workflow declares an explicit `timeout-minutes` per job and a `concurrency` group per ref with
  `cancel-in-progress: true`, so a superseded push never queues behind a stale 40-minute run.

## Making `integration` required

The job currently runs on `macos-14` with `continue-on-error: true`. To promote it:

1. Register a self-hosted macOS runner on hardware that keeps the TCC grants, with the labels
   `self-hosted`, `macos`, `appz-hw` (i.e. `runs-on: [self-hosted, macos, appz-hw]`).
2. Provision Accessibility + Input Monitoring for the test host once (System Settings → Privacy &
   Security, or a signed test host with a stable bundle identity) and give the runner a real GUI
   session (`launchd`-started runner, not an SSH-only one).
3. Delete the `continue-on-error: true` line from the `integration` job and mark it required in the
   branch protection rules.

Treat the change as a promotion, not a rewrite: the command (`make -C tapmouse test`) stays the same.

Tool versions are pinned separately — see [ADR-0002 Toolchain pinning](ADR-0002-toolchain-pinning.md) —
so a Homebrew bump cannot turn a green PR red on its own.

## Consequences

- Style failures surface in ~2 minutes instead of after a full build; contributors get a `static` red
  before a test matrix is even scheduled.
- A flaky tapmouse UI suite can no longer block a merge, at the cost of real tapmouse regressions being
  detected by humans reading the advisory job until self-hosted hardware exists.
- Five parallel jobs consume more runner minutes than one serial job, mitigated by Homebrew,
  SwiftPM-dependency and per-module DerivedData caches keyed on `project.yml` / `Package.resolved`.
- TSan findings are visible in the Actions tab but do not gate; they must be triaged out of band.

## Revisit when

- A `self-hosted, macos, appz-hw` runner exists → promote `integration` (see above).
- TSan has been race-clean for two consecutive scheduled runs → drop `continue-on-error` and move the
  job into `ci.yml`.
- A coverage baseline has been reviewed for a month → add a per-module threshold that only fails on a
  regression, never on an absolute number.
- CI minutes become the bottleneck → fold `static` into a reusable workflow or run lint on Linux.
