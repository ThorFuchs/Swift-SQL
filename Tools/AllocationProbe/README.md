# glibc allocation-call witness

Run `Tools/runtime_benchmark.py` first to build and source-hash its optimized
external consumer. Then run:

```sh
python3 -B Tools/allocation_probe.py --output .qualification/allocation-probe/receipt.json
```

This isolated Linux/glibc probe counts calls routed through interposed
`malloc`, `calloc`, `realloc`, and `free` in the whole process. It delegates
without adjusting the returned pointer to glibc's private `__libc_*` entry
points and first checks its counters using known C calls. It runs each SQL
witness with and without the preload and preserves all raw counts.

These are observed calls, not total Swift allocations or bytes allocated.
The interposer does not cover every allocation API, internal libc calls, mmap,
custom allocators or calls that bypass these symbols. Counts include runtime
startup, correctness checks, warmup and teardown. The instrumented process has
different performance characteristics, so timings from it must not be used
as a speed comparison. The private glibc ABI and the actual toolchain make this
Linux x86_64 evidence non-portable. No shipping target links this probe.
