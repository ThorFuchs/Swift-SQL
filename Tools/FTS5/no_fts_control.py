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
ids = ('f3c-fts5-columns', 'f3c-options-full-0')
matches = [f for f in fixtures if f['id'] in ids]
if len(matches) != len(ids) or {f['id'] for f in matches} != set(ids) or any(f['bindings'] for f in matches):
    raise SystemExit('missing, duplicate or bound FTS5 fixtures')
connection = sqlite3.connect(':memory:')
if sqlite3.sqlite_version != '3.54.1' or connection.execute("SELECT sqlite_compileoption_used('ENABLE_FTS5')").fetchone() != (0,):
    raise SystemExit('expected SQLite 3.54.1 without ENABLE_FTS5')
paths = {Path(line.split()[-1]).resolve() for line in Path('/proc/self/maps').read_text().splitlines()
         if '/' in line and 'libsqlite3.so' in line.split()[-1]}
if paths != {args.library.resolve()}:
    raise SystemExit('actual loaded SQLite library differs from the requested library')
before = connection.execute('SELECT type,name,sql FROM sqlite_schema ORDER BY name').fetchall()
for fixture in matches:
    try:
        connection.execute(fixture['sql'])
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
                  'fixtures': [{'id': f['id'], 'sql': f['sql']} for f in matches],
                  'nativeError': 'no such module: fts5', 'schemaUnchanged': True}, sort_keys=True))
