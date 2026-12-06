# Architecture Decision Records

Short, dated records of decisions that shape the monorepo's infrastructure. Each ADR states the
context, the decision, and the consequences — including what would make us revisit it. App code
decisions are documented next to the code (for example
`tapmouse/Sources/TapMouseCore/STATE_MACHINE.md`); ADRs are for cross-cutting tooling.

| ADR | Title | Status | Date |
| --- | --- | --- | --- |
| [ADR-0001](ADR-0001-ci-split-and-hardware-tests.md) | CI split and hardware tests | Accepted | 2025-12-01 |
| [ADR-0002](ADR-0002-toolchain-pinning.md) | Toolchain pinning | Accepted | 2025-12-01 |
| [ADR-0003](ADR-0003-identity-and-privacy.md) | App identity, deployment target, privacy manifests, entitlements | Accepted | 2025-12-01 |

## Format

`docs/adr/ADR-NNNN-<slug>.md`, numbered sequentially:

```markdown
# ADR-NNNN: Title

- Status: Proposed | Accepted | Superseded by ADR-XXXX
- Date: YYYY-MM-DD

## Context
## Decision
## Consequences
## Revisit when
```

Rules of thumb: one decision per ADR, keep it under a page, never rewrite an accepted ADR — supersede
it with a new one and update the index row.
