# Specification and conformance

Read the stable rule identifiers, exact grammar and qualification boundary.

The [Swift-SQL F1 Language Specification](https://github.com/ThorFuchs/Swift-SQL/blob/work/f1-sql-core/Specification/Swift-SQL-F1.html)
is a project Editor's Draft in the style of W3C technical specifications.
It provides normative rules and informative examples. It is not a W3C
publication or an ISO SQL specification.

DocC is the practical authoring and API reference. The language specification
is authoritative for the admitted F1 contract, with rule identifiers linked to
executable tests. API examples in this catalog are extracted, compiled and run
by the documentation qualification tool. The native oracle compares emitted
statements to independent SQLite SQL, bindings and results.

A build, a successful emission, and successful native execution are different
claims. Qualification receipts identify the compiler, platform, engine,
source hashes and unadmitted features. The full historical SQL grammar
inventory remains a roadmap, not a conformance claim.

Separate experimental drafts specify bounded later subsets:
[F2A](https://github.com/ThorFuchs/Swift-SQL/blob/work/f1-sql-core/Specification/Swift-SQL-F2A.html),
[F2B](https://github.com/ThorFuchs/Swift-SQL/blob/work/f1-sql-core/Specification/Swift-SQL-F2B.html),
[F2C](https://github.com/ThorFuchs/Swift-SQL/blob/work/f1-sql-core/Specification/Swift-SQL-F2C.html),
[F2D](https://github.com/ThorFuchs/Swift-SQL/blob/work/f1-sql-core/Specification/Swift-SQL-F2D.html),
[F3A](https://github.com/ThorFuchs/Swift-SQL/blob/work/f1-sql-core/Specification/Swift-SQL-F3A.html) and
[F3B](https://github.com/ThorFuchs/Swift-SQL/blob/work/f1-sql-core/Specification/Swift-SQL-F3B.html) and
[F3C](https://github.com/ThorFuchs/Swift-SQL/blob/work/f1-sql-core/Specification/Swift-SQL-F3C.html).
Their syntax admission and native/provider qualification remain distinct.
