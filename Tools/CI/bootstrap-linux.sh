#!/usr/bin/env bash
# Provision task-local, checksum-pinned Linux qualification inputs. No sudo.
set -euo pipefail
if [ "$#" -ne 1 ]; then echo 'Usage: bootstrap-linux.sh EMPTY_DIRECTORY' >&2; exit 2; fi
CI_ROOT="$1"
CI_PYTHON="${SWIFT_SQL_CI_PYTHON:-/usr/bin/python3}"
if [ ! -x "$CI_PYTHON" ]; then echo "Explicit Python executable unavailable" >&2; exit 2; fi
if [ -e "$CI_ROOT" ] && [ -n "$(ls -A "$CI_ROOT")" ]; then
  echo 'CI root exists and is not empty' >&2; exit 2
fi
mkdir -p "$CI_ROOT/downloads" "$CI_ROOT/swift" "$CI_ROOT/sdks" "$CI_ROOT/sqlite/lib" "$CI_ROOT/sqlite/source"
fetch() {
  local label="$1" source_path="$2" url="$3" dest="$4" expected="$5"
  if [ -n "$source_path" ]; then
    cp -- "$source_path" "$dest"
  else
    curl --fail --location --silent --show-error --retry 3 "$url" -o "$dest"
  fi
  printf '%s  %s\n' "$expected" "$dest" | sha256sum --check --status || { echo "$label checksum mismatch" >&2; exit 1; }
  echo "$label checksum PASS"
}
fetch swift "${SWIFT_SQL_CI_SWIFT_ARCHIVE:-}" \
  'https://download.swift.org/swift-6.4.2-release/ubuntu2404/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE-ubuntu24.04.tar.gz' \
  "$CI_ROOT/downloads/swift.tar.gz" '2e9ebec040ad459dd89a6d093a02d8314939135104850fae4d5c0f174fb3ba8c'
fetch wasi "${SWIFT_SQL_CI_WASI_ARCHIVE:-}" \
  'https://download.swift.org/swift-6.4.2-release/wasm-sdk/swift-6.4.2-RELEASE/swift-6.4.2-RELEASE_wasm.artifactbundle.tar.gz' \
  "$CI_ROOT/downloads/wasi.tar.gz" '83baca83553f8c443cda7b84800912e6e709c3acd2e7ebf277794ca5836c0da5'
fetch sqlite "${SWIFT_SQL_CI_SQLITE_ARCHIVE:-}" \
  'https://www.sqlite.org/2026/sqlite-amalgamation-3540100.zip' \
  "$CI_ROOT/downloads/sqlite.zip" '0a9c8e34352dad46006aa82836d5383bff9dc6bc9ce5a60553c05aa30e6ad1f9'
tar -xzf "$CI_ROOT/downloads/swift.tar.gz" --strip-components=1 -C "$CI_ROOT/swift"
tar -xzf "$CI_ROOT/downloads/wasi.tar.gz" -C "$CI_ROOT/sdks"
unzip -q "$CI_ROOT/downloads/sqlite.zip" -d "$CI_ROOT/sqlite/source"
cc -O2 -fPIC -shared -pthread -DSQLITE_THREADSAFE=1 -DSQLITE_DQS=0 -DSQLITE_ENABLE_FTS5=1 \
  -Wl,-soname,libsqlite3.so.0 "$CI_ROOT/sqlite/source/sqlite-amalgamation-3540100/sqlite3.c" \
  -o "$CI_ROOT/sqlite/lib/libsqlite3.so.0" -ldl -lm
ln -s libsqlite3.so.0 "$CI_ROOT/sqlite/lib/libsqlite3.so"
"$CI_ROOT/swift/usr/bin/swift" --version
"$CI_ROOT/swift/usr/bin/wasmkit" --version
LD_LIBRARY_PATH="$CI_ROOT/sqlite/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$CI_PYTHON" - <<'PY'
import sqlite3
assert sqlite3.sqlite_version == '3.54.1', sqlite3.sqlite_version
assert hasattr(sqlite3.Connection, 'setconfig')
assert hasattr(sqlite3, 'SQLITE_DBCONFIG_DQS_DML') and hasattr(sqlite3, 'SQLITE_DBCONFIG_DQS_DDL')
print('Python SQLite 3.54.1 and DQS configuration API PASS')
PY
