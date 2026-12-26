# What statements cost

`Tools/authoring_costs.py` measures the heap requests, memory and time that building and
emitting a statement needs, and what the compiler needs for long builder closures.

```bash
python3 -B Tools/authoring_costs.py --output .qualification/authoring-costs.json
```

[Experiments/AuthoringCosts](../Experiments/AuthoringCosts) counts every heap request of its
process and checks each statement against an equal one or its number of bindings. The numbers
up to the section on macOS are from one shared Linux x86_64 virtual machine with Swift 6.4.2 in release mode
([receipt](../Evidence/F1b/authoring-costs-linux.json)). They are samples, not a promise.
Times vary with the load; heap requests don't, except that an array can grow once more or less.

## Typical statements

| Statement | Build | Emit | Held by the value |
| --- | --- | --- | --- |
| Two columns by id | 13 requests, 1.6 µs | 9 requests, 1.7 µs | 0.5 KiB |
| Filter, order and limit | 32 requests, 4.0 µs | 12 requests, 3.2 µs | 1.3 KiB |
| CTE, grouping and window | 34 requests, 4.9 µs | 20 requests, 6.4 µs | 1.9 KiB |
| INSERT with 100 rows of 3 values | 402 requests, 25 µs | 21 requests, 45 µs | 23 KiB |

## Size

| Shape | 20 | 100 | 500 |
| --- | --- | --- | --- |
| Loop of `? + column`, build | 112 requests, 11 µs | 516 requests, 54 µs | 2,520 requests, 292 µs |
| The same, emit | 15 requests, 9 µs | 20 requests, 39 µs | 25 requests, 182 µs |
| `IN` list, build | 30 requests, 2.5 µs | 110 requests, 9 µs | 510 requests, 39 µs |

Both steps grow in proportion to the statement. Emission writes into a few growing buffers, so
its heap requests hardly grow. Deep expressions need more memory to emit, 90 KiB in total at
100 levels, because the emitter keeps its steps on the heap instead of the call stack.

## Reuse

An `Expression` is a value whose parts are shared. Using one condition 250 times takes 29 heap
requests and holds 13 KiB; building it again each time takes 2,768 and holds 132 KiB. Both emit
the same SQL, and each occurrence still gets its own binding.

## The three builders

B is the package's parameter pack. A collects arrays, C combines partial blocks; both exist
only as references in the tests. All three emit the same SQL.

| | A list | B pack | C partial |
| --- | --- | --- | --- |
| 20 columns in the source, build | 87 requests, 8.1 kB | 66 requests, 5.9 kB | 137 requests, 34 kB |
| Loop with 500 columns, build | 3,021 requests | 2,520 requests | 3,020 requests |
| Optimized compile, 20 columns | 0.4 s | 0.2 s | 0.4 s |
| Optimized compile, 100 columns | 1.9 s | 0.8 s | 2.3 s |
| Optimized compile, 500 columns | 28 s | 14 s | over 60 s |

There is no reason to change the builder: B needs the fewest heap requests and compiles fastest.

## On macOS

On a hosted Mac (virtual Apple M1, macOS 27.0.1, Swift 6.4.2;
[receipt](../Evidence/F1b/authoring-costs-macos.json)) every shape needs the same number of heap
requests as on Linux, give or take one. Only C with 20 columns differs more, 129 instead of 137.

| | Build | Emit |
| --- | --- | --- |
| Two columns by id | 1.7 µs | 1.6 µs |
| Filter, order and limit | 3.8 µs | 2.9 µs |
| CTE, grouping and window | 4.7 µs | 5.5 µs |
| Loop with 500 columns | 264 µs | 190 µs |

B compiles fastest there too: 0.6 s for 100 columns, next to 1.2 s for A and 1.5 s for C.
500 columns weren't compiled, and the memory held by a value is only known for Linux.

## Limits

- Compile time grows faster than the number of items written in one closure. For hundreds of
  columns use a loop or `Select([Selection])`; their compile time doesn't depend on the number.
- A statement over a limit is built completely before `emit` refuses it. The syntax ceilings
  bound that work, and a lower `SQLLimits` only shortens emission.
- Not measured: incremental builds, and diagnostics inside a graphical IDE.
