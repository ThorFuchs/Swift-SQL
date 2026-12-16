# Engineering return — copy for each wave

**Wave:** H0 / F2A / F2B / F2C / F2D / F3A / F3B / F3C / G-EXT / F4 / F5
**Disposition:** PASS / PARTIAL / HOLD / FAIL (scope explicitly stated)
**Baseline commit/tree:**
**Tested candidate commit/tree or staged-tree + exact source hashes:**
**Remote branch/head and draft PR:**
**Host/toolchain/SDK/engine/provider exact identities:**
**Date:**

## Implementation delta

- Actual code/API changes, new/changed normative rule IDs.
- Subforms implemented, missing, profile-gated, rejected or deliberately
  out of scope. Identify ledger family IDs, not just a feature count.
- Decisions, canonical grammar/spelling and any experimental API migration.
- Resource/diagnostics and consumer-boundary changes; explain why invariant
  still holds.

## Qualification matrix

| Check | PASS/FAIL/HOLD/N/A | Counts/actual command and target | Receipt / evidence |
| --- | --- | --- | --- |
| Strict debug Swift | | | |
| Strict optimized Swift | | | |
| Intended-negative + positive control | | | |
| AST/SQL/bind equality & resource failure | | | |
| Native SQLite oracle, version/source ID and DQS | | | |
| Native mutation/schema/rollback probes (where relevant) | | | |
| Profile/version/signature/provider negative controls | | | |
| Root actual dependency graph and safety | | | |
| DocC/symbol docs/parameter docs/spec links | | | |
| Executed external examples | | | |
| External Linux consumer | | | |
| External WASI consumer actual runtime | | | |
| SQLiteSwift adapter exact revision/engine | | | |
| Apple SDK/deployment/consumer execution | | | |
| Builder runtime/allocations/code-size/IDE | | | |
| Optional macro/result/other dialect graph | | | |
| CI results for exact head, if run | | | |

Do not copy historical PASS into current-head cells unless source/inputs are
identical and the evidence explicitly establishes the current scope. Record
warning(s), elapsed/samples and actual target. Name environment/permission
blockers; identify meaningful failures and next experiment, not fabricated
results.

## Coverage ledger

- Review 132 original families without removing or renumbering historical IDs.
- Count by status and work package; enumerate partial/unreviewed/HOLD and
  named remaining subforms for each active wave.
- Every admitted profile cites exact grammar/signature source and executable
  tests; contextual native legality and feature discovery remain distinct.
- Scope-owned/excluded/deferred rows require rationale and ownership.
- Any additional family must have explicit identity and origin.

## Custody and next wave

- Commands to reproduce (portable; task-local installation material separate).
- Source and artifact SHA-256, commit/tree, remote verification; compact
  machine-readable receipts in Evidence/<wave>/; raw logs untracked.
- Known flaws, risks, failed experiments, open decisions and exact next steps.
- Release gates not proven; no merge/tag/publish without owner authorization.

## Final release-candidate return (F5)

Summarize implemented profiles with per-subform evidence, intentional scope
exclusions, API/ABI/semver and migration proposal, dependency and provenance
audit, documentation/spec version, platform/consumer matrix, independent test
review, remaining blockers and recommended owner action. If any indispensable
gate is HOLD/FAIL, return HOLD and a reproducible follow-up plan rather than
calling it a release.
