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

## Later experimental profile drafts

The profile drafts build on their explicitly admitted predecessors; choosing a
profile is syntax admission and does not probe a runtime or provide execution
authority. Each draft and its feature ledger describe a partial subset:

| Profile | Specification | Exact feature/signature ledger |
| --- | --- | --- |
| F2A | [Expressions](Swift-SQL-F2A.html) | [Features](F2A-FEATURES.json), [functions](F2A-FUNCTIONS.json) |
| F2B | [Queries](Swift-SQL-F2B.html) | [Features](F2B-FEATURES.json) |
| F2C | [Aggregates and windows](Swift-SQL-F2C.html) | [Features](F2C-FEATURES.json) |
| F2D | [JSON and FTS5](Swift-SQL-F2D.html) | [Features](F2D-FEATURES.json) |
| F3A | [Mutations](Swift-SQL-F3A.html) | [Features](F3A-FEATURES.json) |
| F3B | [Schema](Swift-SQL-F3B.html) | [Features](F3B-FEATURES.json) |
| F3C | [FTS5 schema](Swift-SQL-F3C.html) | [Features](F3C-FEATURES.json) |

See the [capability audit](../Documentation/CAPABILITY-AUDIT.md) for the
current cross-profile overview, independent evidence and open gates.
