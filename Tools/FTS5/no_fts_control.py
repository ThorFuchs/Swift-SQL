#!/usr/bin/env python3
"""Run an actual emitted FTS5 statement against SQLite built without FTS5."""
import argparse
import hashlib
import json
from pathlib import Path
import sqlite3

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--fixtures', type=Path, required=True)
parser.add_argument('--library', type=Path, required=True)
args = parser.parse_args()
fixtures = json.loads(args.fixtures.read_text())['fixtures']
matches = [f for f in fixtures if f['id'] == 'f3c-fts5-columns']
if len(matches) != 1 or matches[0]['bindings']:
    raise SystemExit('missing, duplicate or bound FTS5 fixture')
connection = sqlite3.connect(':memory:')
if sqlite3.sqlite_version != '3.54.1' or connection.execute("SELECT sqlite_compileoption_used('ENABLE_FTS5')").fetchone() != (0,):
    raise SystemExit('expected SQLite 3.54.1 without ENABLE_FTS5')
paths = {Path(line.split()[-1]).resolve() for line in Path('/proc/self/maps').read_text().splitlines()
         if '/' in line and 'libsqlite3.so' in line.split()[-1]}
if paths != {args.library.resolve()}:
    raise SystemExit('actual loaded SQLite library differs from the requested library')
before = connection.execute('SELECT type,name,sql FROM sqlite_schema ORDER BY name').fetchall()
try:
    connection.execute(matches[0]['sql'])
except sqlite3.OperationalError as error:
    if 'no such module: fts5' not in str(error).lower():
        raise SystemExit(f'unexpected native error: {error}') from error
else:
    raise SystemExit('FTS5 unexpectedly available')
if connection.execute('SELECT type,name,sql FROM sqlite_schema ORDER BY name').fetchall() != before:
    raise SystemExit('failed module lookup changed schema')
print(json.dumps({'status': 'PASS_MISSING_FTS5', 'sqliteVersion': sqlite3.sqlite_version,
                  'sourceID': connection.execute('SELECT sqlite_source_id()').fetchone()[0],
                  'librarySHA256': hashlib.sha256(args.library.read_bytes()).hexdigest(),
                  'fixtureID': matches[0]['id'], 'fixtureSQL': matches[0]['sql'],
                  'nativeError': 'no such module: fts5', 'schemaUnchanged': True}, sort_keys=True))
