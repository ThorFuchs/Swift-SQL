# Optimized builder runtime witness

`python3 -B Tools/runtime_benchmark.py --output .qualification/runtime-builder/receipt.json`

This Linux witness builds the actual SQL module and the two independent test
reference builders in an external optimized SwiftPM consumer with complete
strict concurrency and strict memory safety. Each process checks independently
constructed SQL and ordered bindings, dynamic branches, a reused nested
expression before timing. Separate control processes check the one-over clause
limit and the admitted limit with an explicit binding budget. It measures both
construction plus emission and emission of a reused query. The harness records
raw warm samples, process peak RSS via `wait4`, binary bytes, and source hashes.
These are local observations; process RSS includes startup, validation, and
warmup and is not an allocation count. No SQLite execution or IDE performance
is measured. The installed glibc libmemusage probe crashed at Swift startup in the recorded
run, so allocator counts remain unqualified. Apple SDKs remain a separate hold.
