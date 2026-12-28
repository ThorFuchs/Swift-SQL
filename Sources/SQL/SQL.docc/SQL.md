# ``SQL``

Compose SQL as Swift values, preserve native SQL semantics, and emit SQL with separate parameter bindings.

## Overview

Swift-SQL is an engine-independent language layer, not a database or ORM.
Write a query using typed field descriptors, explicit SQL expression methods
and Swift result builders. Normalize authoring values into concrete syntax,
then render the tree using an explicit dialect profile.

The experimental F1 profile includes a bounded SELECT grammar. The library
has no Foundation, database driver, macro plugin or package dependencies.
The compiler checks authoring roles and Swift names; native database
preparation still checks actual schema, affinity, extensions and permissions.

## Topics

### Learn

- <doc:GettingStarted>
- <doc:LanguageModel>
- <doc:QueryConstruction>
- <doc:ExpressionReference>
- <doc:NamesAndBindings>
- <doc:BuilderSemantics>
- <doc:LimitsAndDiagnostics>
- <doc:DialectsAndExecution>
- <doc:Conformance>

### Statement syntax

- ``Select``
- ``Selection``
- ``TableReference``
- ``Join``
- ``JoinKind``
- ``JoinConstraint``
- ``JoinGroup``
- ``RowLimit``
- ``OrderingTerm``
- ``OrderTarget``
- ``SortDirection``
- ``NullOrder``

### Expressions and values

- ``Expression``
- ``SQLExpressible``
- ``UnaryOperator``
- ``BinaryOperator``
- ``SQLFunction``
- ``SQLKeyword``
- ``SQLCastType``
- ``CaseArm``
- ``RowValue``
- ``RowComparison``
- ``SQLValue``
- ``Bind``
- ``Literal``
- ``Identifier``
- ``QualifiedName``

### Authoring

- ``Field``
- ``ColumnRef``
- ``Table``
- ``AllColumns``
- ``SQLBuilder``
- ``ProjectionContent``
- ``ExpressionContent``
- ``OrderingContent``
- ``SQLContent``
- ``SQLChoice``
- ``SQLOptional``
- ``SQLArray``

### Emission and diagnostics

- ``RenderedSQL``
- ``SQLiteProfile``
- ``SQLiteVersion``
- ``SQLiteFeature``
- ``DuckDBProfile``
- ``RenderedDuckDBSQL``
- ``DuckDBRestriction``
- ``SQLLimits``
- ``SyntaxLimits``
- ``SQLError``
- ``SQLLimitKind``
- ``SQLNameRole``
- ``SQLClause``
