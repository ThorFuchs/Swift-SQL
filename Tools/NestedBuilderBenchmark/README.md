# Nested shared-expression builder witness

This standalone, test-only witness compares the list reference (A), production
pack (B) and partial-block reference (C) projection builders on the same query.
Each query reuses one bound, nested arithmetic expression 20, 100 or 300 times
in the projection and once in a WHERE predicate. It separately measures repeated
construction plus emission and emission of a reused query. Per process, exact
SQL and ordered bindings are checked before warmup; the measured loop checks a
checksum afterward. RSS is the fresh process's Linux `wait4` peak, not a
per-operation or allocator measurement.

With Swift 6.4.2, a Python sqlite3 module with DQS configuration APIs, and a
verified task-local SQLite 3.54.1 library:

```sh
python3 -B Tools/nested_builder_benchmark.py \
  --oracle-python /usr/bin/python3 \
  --sqlite-library-dir /path/to/verified/sqlite/lib \
  --output .qualification/nested-builder/receipt.json
```

The native oracle executes the actual SQL and binds from all nine combinations
against an in-memory table. Its independent handwritten query and fixed rows
are checked separately. It verifies the loaded library's hash, SQLite source ID,
version and compile options, disables DQS and requires a missing-column
negative. Changed-bind and changed-operator controls must fail. Raw generated
fixtures and output remain in `.qualification`; the compact evidence records
input hashes, one representative emitted fixture and the complete observations.

Measurements are local samples, not a builder ranking or a general throughput
claim. The single nested shape does not close the larger F4 authoring matrix,
full allocation accounting, actual graphical IDE, Apple or WASI gates. The
native oracle is separate from the measured loop and proves only the selected
SQLite engine and fixtures. No shipping API or dependency is added.
