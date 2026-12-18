# Start a dedicated Codex session

Repository: https://github.com/ThorFuchs/Swift-SQL

Branch: work/f1-sql-core (existing draft PR #1). Start at its current remote
head, which contains this handoff. Do not start from main or reset newer work.
Read [Handoff/README.md](README.md) and [AGENTS.md](../AGENTS.md) in full.

## Paste into Codex

You are the implementation owner for Swift-SQL's next engineering waves. Take
over the existing verified F1 candidate and build the complete agreed forward
SQL DSL scope through qualification and release-candidate preparation. Use
Handoff/README.md as the controlling execution brief, Handoff/FAMILY-LEDGER.json
as the 132-family scope and coverage register, Handoff/QUALIFICATION.md for
reproducible gates, and Handoff/RETURN-TEMPLATE.md for checkpoints.

Continue work/f1-sql-core (draft PR #1), verify the remote head is a descendant
of the frozen tested F1b commit 7dc117815bebca2935e3be987ae00b82da47e415, run
the H0 baseline and coverage reconciliation first, then implement F2A–F2D,
F3A–F3C, gated extensions, F4 and F5 in coherent testable waves. Keep #2 open
until platform/consumer gates are actually closed. Make real code changes and
run actual strict Swift 6.4.2/native SQLite tests. Maintain DocC, formal language
specification, exact feature/signature ledger and executable evidence in each
wave. Do not stop at another design proposal. Distinguish verified native
support, profile admission, partial family coverage, unavailable capabilities,
consumer-owned operations and intentionally deferred features.

Preserve pure engine-independent SQL core, zero dependencies, immutable
bounded AST, deterministic separate SQL/binds and existing raw SQL/consumer
execution boundaries. No arbitrary raw-fragment callbacks, ORM, reverse parser
or dependency changes to shipping Swift-SQLite. Do not downgrade Swift to fit
a local environment. Record any HOLD and continue unaffected work. Do not
merge, tag, publish, change private visibility or mutate other repos without
authorization. Work on the feature branch, push reviewed passing checkpoints
fast-forward, leave a concise exact receipt per wave and update the tracking
issue. Complete the implementation and qualification as far as the actual
environment permits; return a release-candidate decision packet, not an
unverified release claim.
