#!/bin/sh
# Builds one DocC archive per library for the website: .build/docs/<Module>.doccarchive
# The site build runs it in a checkout of the documented release.
set -eu
cd "$(dirname "$0")/../.."
DOCC="${DOCC:-$(command -v docc || xcrun --find docc)}"
rm -rf .build/docs/symbols
# The adapter libraries are empty without the trait.
swift package --traits SQLiteAdapter --scratch-path .build/docs/build dump-symbol-graph --minimum-access-level public --skip-synthesized-members
for MODULE in SQL SQLSQLiteAdapter SQLSQLiteResults; do
  rm -rf ".build/docs/$MODULE.doccarchive"
  mkdir -p ".build/docs/symbols/$MODULE"
  find .build/docs/build -path '*symbolgraph*' \( -name "$MODULE.symbols.json" -o -name "$MODULE@*.symbols.json" \) \
    -exec cp {} ".build/docs/symbols/$MODULE/" \;
  # The adapter libraries have no guides, only their API reference.
  set --
  if [ "$MODULE" = SQL ]; then set -- Sources/SQL/SQL.docc --warnings-as-errors; fi
  "$DOCC" convert "$@" \
    --fallback-display-name "$MODULE" \
    --fallback-bundle-identifier "com.github.thorfuchs.$MODULE" \
    --additional-symbol-graph-dir ".build/docs/symbols/$MODULE" \
    --output-path ".build/docs/$MODULE.doccarchive"
done
