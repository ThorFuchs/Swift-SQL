# Release candidate: proposal for 0.2.0

State of 2026-12-27, checked at commit `687b966`. This is a proposal. Nothing here is
released: `VERSION` still says 0.1.0.

**Recommendation:** release the current main as 0.2.0. Every check below passes, and no
defect is known. The version is a new minor one because the API changes,
which the [changelog](../CHANGELOG.md) allows before 1.0.

## What is new since 0.1.0

- Tables: constraints over several columns, `STRICT`, `WITHOUT ROWID`, `AUTOINCREMENT`,
  defaults from expressions, and new columns in existing tables.
- `WITH` before `INSERT`, `UPDATE` and `DELETE`.
- `EXPLAIN` and `EXPLAIN QUERY PLAN`.
- Query results read into Swift types, in the new optional product `SQLSQLiteResults`.

## What an update changes for existing code

- **SQL output:** nothing. All 279 checked statements of 0.1.0 still emit the same SQL and
  bindings.
- **Enums:** seven enums have new cases. A `switch` over one of them without a `default`
  no longer compiles until it handles them: `SQLiteFeature`, `SQLClause`, `SQLError`,
  `SchemaAlterOperation`, `SQLDeclaredType`, `SchemaColumnConstraint` and `SchemaDefault`.
- **`SchemaTable.init`:** has more parameters, all with defaults. Calls still compile. Code
  that passes the initializer itself as a function has to be adjusted.
- **Version range:** `from: "0.1.0"` also accepts 0.2.0, so a package update brings these
  changes in.

## What was checked

| Check | Result | Evidence |
| --- | --- | --- |
| Linux, macOS, iOS simulator | 140 core tests in debug and release on each, plus the adapter and result tests | [Platforms](../Evidence/Platforms/README.md) |
| Real SQLite 3.54.1 | all 315 statements behave like independently written SQL | [columns.json](../Evidence/F3B/columns.json) |
| WASI | the external package runs in WasmKit | [release-candidate.json](../Evidence/F5/release-candidate.json) |
| API compared with 0.1.0 | 11 new enum cases and 1 replaced initializer, as listed above | [release-candidate.json](../Evidence/F5/release-candidate.json) |
| Dependencies | none by default; Swift-SQLite only with the trait `SQLiteAdapter`, tested with 1.7.0 and 1.9.0 | [linux.json](../Evidence/Platforms/linux.json) |
| Documentation | builds without warnings, and every example runs | `Tools/build_documentation.py` |
| Licence | Apache 2.0; the package contains no third-party code | [LICENSE](../LICENSE) |

## Known limits

- Not run: a real iPhone or iPad, macOS 15 and iOS 18 (both only as build targets), and the
  comparison with real SQLite on Apple systems.
- Not included: triggers, several tables separated by commas in `FROM`, `UPDATE` and
  `DELETE` with `LIMIT`, typed custom functions and schema macros. The
  [family ledger](../Handoff/FAMILY-LEDGER.json) lists every missing form.
- Profiles above the baseline are called experimental in the API documentation.
- Compiler messages were checked on the command line, not in Xcode's editor (#2).

## Open decisions

1. **Named parameters.** Today every value gets its own number. Neither answer blocks 0.2.0:
   if values stay as they are, nothing changes, and names could be added in a later minor version.
2. **DataFusion.** A feasibility check is planned in #3. It concerns a second SQL engine,
   not this release, so it can follow later.
3. **1.0.** Not proposed yet. Before that, the experimental profiles need a stable meaning,
   and enums need a rule for new cases.

## How to release

1. In `CHANGELOG.md`, rename the section "Unreleased" to "0.2.0".
2. Write `0.2.0` into `VERSION`, and update the version in both README examples.
3. Merge that pull request once its checks are green. The workflow
   [release.yml](../.github/workflows/release.yml) then creates the tag and the GitHub release.

A tag can't be taken back once others use it, so the owner decides on this step.
