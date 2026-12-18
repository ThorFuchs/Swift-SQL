# Apple qualification follow-up for Issue #2

**Status: HOLD.** These commands are a handoff for a real Apple host and have
not been executed or verified on Apple by the Linux qualification run. Do not
mark a platform gate as passed until its commands and assertions have actually
run there. Record the branch commit, machine/OS, compiler, Xcode, SDKs, target
triples, command lines, exit statuses and raw logs. Preserve existing receipts.

Use the current reviewed feature-branch head, Swift **6.4.2**, and an Xcode
installation whose SDKs support it. Do not replace the required Swift version or
change the package deployment floors. From the repository root in `bash`:

```sh
set -euo pipefail
mkdir -p .qualification/apple-followup
SWIFT_SQL_ARCH="$(uname -m)"
case "$SWIFT_SQL_ARCH" in arm64|x86_64) ;; *) echo 'Unsupported host architecture'; exit 1 ;; esac
SWIFT_SQL_MAC_SDK="$(xcrun --sdk macosx --show-sdk-path)"
SWIFT_SQL_IOS_SIM_SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
{
  git rev-parse HEAD
  git status --short --branch
  sw_vers
  uname -a
  xcodebuild -version
  xcode-select -p
  command -v swift
  swift --version
  swift -print-target-info
  xcrun --sdk macosx --show-sdk-version
  xcrun --sdk macosx --show-sdk-path
  xcrun --sdk iphonesimulator --show-sdk-version
  xcrun --sdk iphonesimulator --show-sdk-path
  xcrun simctl list runtimes
  xcrun simctl list devices available
} 2>&1 | tee .qualification/apple-followup/environment.log
```

Stop if the compiler is not exactly Swift 6.4.2, the selected SDKs are missing,
or the checkout is not the intended reviewed head. Record a HOLD instead of
substituting another compiler. SDK version, minimum deployment target, and
actual operating-system version are distinct facts.

## macOS floor and actual host execution

The following requests a macOS 15.0 deployment target for the host architecture
and runs on the actual host OS. A run on a newer host does not prove execution
on macOS 15 itself. Preserve both logs, including failures:

```sh
swift test -c debug --triple "${SWIFT_SQL_ARCH}-apple-macosx15.0" \
  --sdk "$SWIFT_SQL_MAC_SDK" --scratch-path .qualification/apple-followup/core-debug \
  -Xswiftc -strict-concurrency=complete -Xswiftc -strict-memory-safety \
  -Xswiftc -Werror -Xswiftc StrictMemorySafety \
  2>&1 | tee .qualification/apple-followup/core-debug.log
swift test -c release --triple "${SWIFT_SQL_ARCH}-apple-macosx15.0" \
  --sdk "$SWIFT_SQL_MAC_SDK" --scratch-path .qualification/apple-followup/core-release \
  -Xswiftc -strict-concurrency=complete -Xswiftc -strict-memory-safety \
  -Xswiftc -Werror -Xswiftc StrictMemorySafety \
  2>&1 | tee .qualification/apple-followup/core-release.log
swift run --package-path Tools/ConsumerWitness -c release \
  --triple "${SWIFT_SQL_ARCH}-apple-macosx15.0" --sdk "$SWIFT_SQL_MAC_SDK" \
  --scratch-path .qualification/apple-followup/mac-consumer \
  -Xswiftc -strict-concurrency=complete -Xswiftc -strict-memory-safety \
  -Xswiftc -Werror -Xswiftc StrictMemorySafety SQLConsumerWitness \
  2>&1 | tee .qualification/apple-followup/mac-consumer.log
```

## Apple system SQLite and the separate adapter

Probe the actual system SQLite; record errors and exit statuses for optional
capabilities rather than assuming Linux's engine version, JSON or FTS5 support.
The SQLite command-line probe is not a substitute for the adapter execution.

```sh
/usr/bin/sqlite3 --version 2>&1 | tee .qualification/apple-followup/sqlite-version.log
otool -L /usr/bin/sqlite3 2>&1 | tee .qualification/apple-followup/sqlite-linkage.log
/usr/bin/sqlite3 :memory: 'SELECT sqlite_version(), sqlite_source_id(); PRAGMA compile_options;' \
  2>&1 | tee .qualification/apple-followup/sqlite-capabilities.log
if /usr/bin/sqlite3 :memory: "SELECT json('[]');" > .qualification/apple-followup/sqlite-json.log 2>&1; then
  echo 'JSON probe: PASS' | tee -a .qualification/apple-followup/sqlite-json.log
else
  echo 'JSON probe: unavailable or failed; inspect log' | tee -a .qualification/apple-followup/sqlite-json.log
fi
if /usr/bin/sqlite3 :memory: "CREATE VIRTUAL TABLE docs USING fts5(body); INSERT INTO docs VALUES('red'); SELECT rowid FROM docs WHERE docs MATCH 'red';" > .qualification/apple-followup/sqlite-fts5.log 2>&1; then
  echo 'FTS5 probe: command succeeded; inspect result row' | tee -a .qualification/apple-followup/sqlite-fts5.log
else
  echo 'FTS5 probe: unavailable or failed; inspect log' | tee -a .qualification/apple-followup/sqlite-fts5.log
fi
swift test --package-path Adapters/SQLite -c debug \
  --triple "${SWIFT_SQL_ARCH}-apple-macosx15.0" --sdk "$SWIFT_SQL_MAC_SDK" \
  --scratch-path .qualification/apple-followup/adapter-debug \
  2>&1 | tee .qualification/apple-followup/adapter-debug.log
swift test --package-path Adapters/SQLite -c release \
  --triple "${SWIFT_SQL_ARCH}-apple-macosx15.0" --sdk "$SWIFT_SQL_MAC_SDK" \
  --scratch-path .qualification/apple-followup/adapter-release \
  2>&1 | tee .qualification/apple-followup/adapter-release.log
```

Verify the adapter's resolved Swift-SQLite revision is
`57e5063bb584c343d70843277741f6977acc59c3`, record the actual native engine
and test outcomes, and separately check DQS and connection configuration. Do
not change Swift-SQLite's shipping manifest or infer DQS settings from version.

## iOS 18 floor and actual execution

A candidate SwiftPM compile for the host-compatible simulator architecture is:

```sh
swift build --package-path Tools/ConsumerWitness -c release \
  --triple "${SWIFT_SQL_ARCH}-apple-ios18.0-simulator" --sdk "$SWIFT_SQL_IOS_SIM_SDK" \
  --scratch-path .qualification/apple-followup/ios-simulator-consumer \
  -Xswiftc -strict-concurrency=complete -Xswiftc -strict-memory-safety \
  -Xswiftc -Werror -Xswiftc StrictMemorySafety \
  2>&1 | tee .qualification/apple-followup/ios-simulator-build.log
```

This executable-target cross-build is unverified on Apple; record the actual
result. A successful build establishes neither iOS simulator nor device
execution. A minimal iOS host app or test bundle must execute the same public
consumer assertions on a recorded simulator or device, with its OS version,
architecture and logs. If a suitable host and environment are unavailable,
record the execution gate as HOLD. Repeat for actual floor OS versions when
floor runtime qualification is required.

## Receipt and closure

Hash the tested source files, exact logs and relevant build artifacts; retain raw
outputs outside tracked source. Record each result separately: toolchain/SDK,
macOS build and actual execution, adapter and Apple SQLite, iOS floor build,
iOS simulator/device execution, and any missing capability. Add evidence and
update Issue #2 only after review. Local Linux/WASI results do not fill any of
these Apple gates, and no merge, tag or release is implied.
