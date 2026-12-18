# Static builder runtime witness

With Swift 6.4.2 on Linux x86_64, run from the repository root:

```sh
python3 -B Tools/static_builder_benchmark.py \
  --output .qualification/static-builder-new/receipt.json \
  --iterations 100 --repetitions 3
```

The command writes a separate SwiftPM executable for each of the A/list,
B/parameter-pack and C/partial reference builders with 20, 100 or 500
statically written contributions. All variants construct the same alternating
bound values and reused nested expression. Every executable checks independently
constructed SQL and ordered bindings, then measures construction with emission
and repeated emission of a reused query. It records individual samples, Linux
process peak RSS, executable sizes, build results and source hashes.

Each binary contains other consumer and SQL code; its size is not the isolated
builder contribution, and dynamically linked libraries are excluded. Sequential
builds share a compiler cache and their build times are not cold, comparable
compiler benchmarks. The command records failed or timed-out target builds as
partial holds and refuses to reuse an existing generated consumer or scratch
build directory. Its executable-path convention currently targets Linux x86_64.
Dynamic lists, limit controls and their separate measurements are covered by
`Tools/runtime_benchmark.py`; neither tool qualifies Apple, a graphical IDE,
or a native SQLite runtime.
