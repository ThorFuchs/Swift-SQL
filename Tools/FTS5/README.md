# FTS5 missing-module control

`no_fts_control.py` executes the actual `f3c-fts5-columns` and `f3c-options-full-0` emitted fixtures on
SQLite 3.54.1 deliberately built without `SQLITE_ENABLE_FTS5`. It verifies the
loaded shared-library path, native version, absent compile option, the expected
`no such module: fts5` error and unchanged schema. This is a separate capability
negative, not a syntax-profile or authorization result.

Use the source whose SHA3-256 matches `Evidence/F1/sqlite-engine-provenance.json`
and build it locally without `-DSQLITE_ENABLE_FTS5`, then run in a fresh Python
process so its SQLite module loads that library:

```sh
# Use verified local paths; this writes only to the selected task workspace.
gcc -O2 -fPIC -shared -pthread -DSQLITE_THREADSAFE=1 -DSQLITE_DQS=0 \
  -Wl,-soname,libsqlite3.so.0 /path/to/verified/sqlite3.c \
  -o /path/to/no-fts/libsqlite3.so.0 -ldl -lm
LD_LIBRARY_PATH=/path/to/no-fts /usr/bin/python3 -B Tools/FTS5/no_fts_control.py \
  --library /path/to/no-fts/libsqlite3.so.0 \
  --fixtures /path/to/actual-swift-emitted-fixtures.json
```

The fixture can be produced using `swift run --quiet SQLOracleFixtures` with
Swift 6.4.2. Production SQL has no SQLite or C dependency.
