# Working on Swift-SQL

Read `Documentation/ARCHITECTURE.md`, `Documentation/F1-IMPLEMENTATION.md` and
`ROADMAP.md` before extending the surface. The API is experimental.

For the dedicated implementation session, start with [Handoff/README.md](Handoff/README.md),
then [Handoff/QUALIFICATION.md](Handoff/QUALIFICATION.md) and the original-family
coverage ledger. H0 fixes the tested baseline; later waves extend the language
and its evidence together. Follow the branch/release authority in this file.

## Boundaries

- SQL module is an engine-independent value syntax + emitter library. No database
  execution, authorization, ORM, implicit schema creation or reverse parser.
- Preserve native SQL structure. Never rewrite NULL, IN, ordering literals,
  collation, unary plus, arithmetic or parameter occurrences for convenience.
- No external package dependencies, Foundation/SwiftUI import, SwiftSyntax,
  macro plugin, unsafe APIs, unchecked Sendable or unsafe manifest flags in SQL.
- Add grammar roles and bounded concrete nodes. Do not add a public raw SQL
  fragment or serializer callback to make an unsupported family appear covered.
- Keep output SQL separate from bindings. Identifier/text identity is UTF-8 exact.
- Preserve the first construction diagnostic. Bound retention and teardown as
  well as rendering; use checked arithmetic before growing buffers.

## Verification

Use the actual Swift 6.4.2 toolchain for pinned qualification. Never lower the
shipping manifest to accommodate a different local compiler. Run:

```bash
python3 -B Tools/qualify.py --output-dir .qualification/f1
```

For core changes, native oracle results must come from emitted statements,
independent handwritten references and explicit expected rows. Report the
SQLite source/version actually tested. Target-version matching, Apple SDKs,
WASI and consumer adapters are separate gates, never inferred from Linux PASS.

Update coverage and qualification evidence when adding a language family;
do not treat the 132-family inventory as code. Compiler-time measurements are
local samples, not general performance claims. Keep raw logs/build products
outside tracked source; commit compact receipts with tested-input hashes.
Work on a feature branch; merge and release only when the user has authorized
that next step.
