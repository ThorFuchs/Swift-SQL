# Swift-SQL language specification

The canonical F1 draft is [Swift-SQL-F1.html](Swift-SQL-F1.html). Open it in a
browser; it is a standalone HTML document, with local CSS, stable anchors,
accessible tables, a structural grammar and a conformance ledger. Its design
follows W3C editorial conventions but this is an independent project
Editor's Draft, not a W3C or ISO standard.

DocC describes the Swift API and practical authoring. The specification defines
the language boundary: change a normative rule & its witnesses together.
Future profiles add separate vocabulary and requirements rather than silently
changing existing meanings. No claim beyond explicitly qualified evidence.

[F1-FUNCTIONS.json](F1-FUNCTIONS.json) records the current F1 function-call
signatures. The qualification suite checks its registered cases against the
public Swift vocabulary and exercises argument counts and DISTINCT behavior.
It is a limited authoring-profile ledger, not a complete SQLite function
catalogue or proof of native function availability.

[F2A-FUNCTIONS.json](F2A-FUNCTIONS.json) records the separately admitted
F2A scalar-function subset and its checked arities. It is not a complete
SQLite signature catalogue or runtime capability probe.

The separate [F2A expression draft](Swift-SQL-F2A.html) specifies the explicitly
selected experimental profile. It does not alter F1 or complete F2A.

Later profile drafts follow the same pattern, each with a feature ledger checked
by the qualification suite: F2B to F2D (queries, analytics, JSON and FTS5
queries), F3A (DML), F3B (schema DDL) and the
[F3C virtual-table draft](Swift-SQL-F3C.html) with
[F3C-FEATURES.json](F3C-FEATURES.json), which admits typed FTS5 table DDL only.

The [G-EXT provider draft](Swift-SQL-GEXT.html) and
[GEXT-FEATURES.json](GEXT-FEATURES.json) admit the SQLite-Vector 1.2.0 scan
sources under the separate `sqliteVector` profile. Native qualification loads a
hash-pinned, test-only build of the provider (Tools/build_sqlite_vector_oracle.py)
on disposable oracle connections; without it the vector fixtures report HOLD.

The same draft admits the optional SQLite engine features under the
`engineExtensions` profile, which `sqliteVector` includes: math functions
(GEXT-E01), percentile aggregates (GEXT-E02) and rtree/rtree_i32 tables
(GEXT-E03). Their native fixtures need an oracle engine compiled with
`SQLITE_ENABLE_MATH_FUNCTIONS`, `SQLITE_ENABLE_PERCENTILE` and
`SQLITE_ENABLE_RTREE`; on an engine without them the fixtures report HOLD.
