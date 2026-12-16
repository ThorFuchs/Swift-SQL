#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --target SQL
module_dir="$(swift build --show-bin-path)/Modules"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
check() {
  local name=$1 source=$2 expected=$3
  printf 'import SQL\n%s\n' "$source" > "$work/$name.swift"
  if swiftc -swift-version 6 -I "$module_dir" -typecheck "$work/$name.swift" > "$work/$name.log" 2>&1; then
    echo "FAIL: $name compiled"; exit 1
  fi
  grep -Fq "$expected" "$work/$name.log" || { cat "$work/$name.log"; exit 1; }
  echo "PASS: $name rejected"
}
check projection 'let q = Select { Table("x").column("x").desc() }' 'ProjectionContent'
check ordering 'let q = Select { Bind(1) }.orderBy { Table("x") }' 'OrderingContent'
check hostBool 'let q = Select { Bind(1) }.where { true }' 'ExpressionContent'
check unknownField 'struct Fields: Sendable { let id = Field<Int64>("id") }; let t = TableRef(Table("x"), fields: Fields()); let _ = t.unknown' 'error:'
