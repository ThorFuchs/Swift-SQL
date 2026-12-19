"""Execute emitted fixtures on an explicitly selected native SQLite library."""
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import sys

fixtures = json.loads(Path(sys.argv[1]).read_text())
if sqlite3.sqlite_version != '3.54.1':
    raise SystemExit(f'expected SQLite 3.54.1, got {sqlite3.sqlite_version}')
connection = sqlite3.connect(':memory:')
connection.setconfig(sqlite3.SQLITE_DBCONFIG_DQS_DML, False)
if connection.getconfig(sqlite3.SQLITE_DBCONFIG_DQS_DML):
    raise SystemExit('DQS remained enabled')
connection.execute('CREATE TABLE bench(n INTEGER NOT NULL)')
connection.executemany('INSERT INTO bench(n) VALUES (?)', [(0,), (1,), (2,), (7,), (10,)])
try:
    connection.execute('SELECT "missing-column" FROM bench').fetchall()
except sqlite3.OperationalError:
    pass
else:
    raise SystemExit('DQS negative control did not reject missing column')
# Independent constant reference and expected results, not derived from DSL SQL.
reference = connection.execute('SELECT (3 + n) * (9 - n) FROM bench WHERE (3 + n) * (9 - n) > 25 ORDER BY n').fetchall()
if reference != [(27,), (32,), (35,)]:
    raise SystemExit(f'independent native reference mismatch: {reference!r}')
expected_ids = {(v, n) for v in ('A-list', 'B-pack', 'C-partial') for n in (20, 100, 300)}
if len(fixtures) != 9 or {(f['variant'], f['children']) for f in fixtures} != expected_ids:
    raise SystemExit('fixture set is incomplete or duplicated')
for fixture in fixtures:
    count = fixture['children']
    if fixture['bindings'] != [3, 9] * (count + 1) + [25]:
        raise SystemExit('ordered bind mismatch')
    rows = connection.execute(fixture['sql'], fixture['bindings']).fetchall()
    if rows != [tuple([value] * count) for value in (27, 32, 35)]:
        raise SystemExit(f"native results differ for {fixture['variant']} {count}")
mapped = {os.path.realpath(line.split()[-1]) for line in Path('/proc/self/maps').read_text().splitlines()
          if '/' in line and 'libsqlite3.so' in line.split()[-1]}
if len(mapped) != 1:
    raise SystemExit(f'expected one mapped native SQLite library, found {len(mapped)}')
library_path = Path(mapped.pop())
library_sha = hashlib.sha256(library_path.read_bytes()).hexdigest()
print(json.dumps({'libraryPath': str(library_path), 'librarySHA256': library_sha, 'status': 'PASS_NATIVE_ORACLE', 'sqliteVersion': sqlite3.sqlite_version,
                  'sourceID': connection.execute('SELECT sqlite_source_id()').fetchone()[0],
                  'compileOptions': [x[0] for x in connection.execute('PRAGMA compile_options')],
                  'fixtures': len(fixtures), 'expectedRows': [27, 32, 35],
                  'dqsNegative': 'PASS', 'reference': 'PASS'}, sort_keys=True))
