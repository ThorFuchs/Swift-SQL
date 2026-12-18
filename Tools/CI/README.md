# Linux and WASI CI qualification

The workflow provisions Swift 6.4.2, its WASI SDK and SQLite 3.54.1 into a fresh
job-local directory. Archives are pinned to previously recorded SHA-256 values;
no sudo or global dependency installation is used. It records the actual
runner OS/image, tool versions and source receipts, then runs the handoff
validator, capability-matrix consistency check, strict core/native SQLite
qualification, DocC, and Linux/WASI external consumers. It checks the CI input
hashes again after the run.
Optional archive paths can be supplied through
`SWIFT_SQL_CI_SWIFT_ARCHIVE`, `SWIFT_SQL_CI_WASI_ARCHIVE` and
`SWIFT_SQL_CI_SQLITE_ARCHIVE` for offline reproduction; they are checked against
the same hashes. `SWIFT_SQL_CI_PYTHON` optionally selects an absolute Python
executable (default `/usr/bin/python3`); it must actually load the pinned
SQLite library and expose the required DQS configuration API. Run `bash Tools/CI/bootstrap-linux.sh /fresh/empty/path` then
`bash Tools/CI/run-linux.sh /fresh/empty/path` from the repository root.

The hosted `ubuntu-24.04` image itself is mutable, so its reported image
version is recorded and the runner is not claimed to be an immutable input.
Archive hashes identify the pinned inputs; the actual compiled SQLite library,
Python linkage and runtime probes are recorded by the qualification tools.
The workflow does not qualify Apple, a native WASI SQLite adapter, consumer
adapter execution or a release. A workflow definition is not evidence that a
hosted run occurred; inspect the run for the exact commit and record its result.
