# glibc allocation-call witness

Run `Tools/runtime_benchmark.py` first to build and source-hash its optimized
external consumer. Then run:

```sh
python3 -B Tools/allocation_probe.py --output .qualification/allocation-probe/receipt.json
```

This isolated Linux/glibc probe counts calls routed through interposed
`malloc`, `calloc`, `realloc`, `free`, and `posix_memalign` from interposer
availability until its destructor. It delegates without adjusting the returned
pointer to glibc's private `__libc_*` entry points. The `posix_memalign` wrapper validates
alignment and delegates to `__libc_memalign`. Controls check known calls and
compare valid, invalid, zero-size, allocation-failure and `errno` behavior with
native glibc on the measured host. It runs the SQL measurement matrix with
the preload, checks a separate uninstrumented witness, and preserves raw counts.

It also records the sum of requested sizes for calls producing a non-null
pointer. These are observed calls and requested sizes, not total Swift
allocations, actual allocated bytes or live memory. For `realloc` the full new
requested size is counted; failed requests and null returns contribute no bytes.
The interposer does not cover other aligned APIs, internal libc calls, mmap,
custom allocators or calls that bypass these symbols. Counts include runtime
startup, correctness checks, warmup and part of teardown; earlier or later
calls are not observed. Counters are atomic individually, but their final
snapshot is not stop-the-world. The instrumented process has different
performance characteristics, so timings from it must not be used
as a speed comparison. The private glibc ABI and the actual toolchain make this
Linux x86_64 evidence non-portable. No shipping target links this probe.

## Windowed builder-loop witness

A separate test-only consumer narrows observation to the warmed construction/
emission loop (or emission of a reused query). Run with Swift 6.4.2 and a
writable SwiftPM/Clang cache:

```sh
python3 -B Tools/allocation_window.py --output .qualification/allocation-window/receipt.json
```

The harness builds the same `RuntimeBenchmark` query shapes under strict safety
flags with a C marker enabled only for this consumer. The marker reads the
interposer's counters immediately before and after the loop. A separate C
control checks exact known calls and sizes, excludes allocations outside the
window, rejects duplicate markers, and requires the interposer. Native and
instrumented alignment behavior are compared on the host. Each Swift process
checks exact reference SQL and bindings before measurement and the loop's
checksum afterward. Raw per-process results and source hashes are in the receipt.

This reduces startup/warmup contamination; it does not measure all allocations,
actual allocated sizes, live memory, or a stop-the-world snapshot. Marker reads
are sequential and other threads could contribute. The loop includes its own
local work and destruction, not only SQL rendering. The interposer alters the
process, so window timings are not performance evidence. Neither this Linux
witness nor the original process-wide witness qualifies Apple or closes full
allocation accounting. The markers and interposer are test-only, outside the
shipping SQL product.
