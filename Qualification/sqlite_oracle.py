#!/usr/bin/env python3
"""Independent SQLite oracle. Execute emitted SQL from the native Swift witness."""
import json, sqlite3, struct, subprocess
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
raw = subprocess.check_output(['swift', 'run', 'SQLWitness'], cwd=ROOT, text=True)
records = json.loads(raw)
db = sqlite3.connect(':memory:')
dqs = False
if hasattr(db, 'setconfig') and hasattr(sqlite3, 'SQLITE_DBCONFIG_DQS_DML'):
    db.setconfig(sqlite3.SQLITE_DBCONFIG_DQS_DML, False)
    db.setconfig(sqlite3.SQLITE_DBCONFIG_DQS_DDL, False)
    dqs = True
db.executescript('''CREATE TABLE docs(id INTEGER PRIMARY KEY, category TEXT, status TEXT, sz INTEGER);
INSERT INTO docs VALUES(1,'a','active',10),(2,'a','active',20),(3,'b',NULL,5),(4,'b','active',7);
CREATE TABLE notes(doc_id INTEGER, body TEXT);
INSERT INTO notes VALUES(1,'keep'),(1,'other'),(3,'other');
CREATE TABLE "a.b"("a""b" TEXT); INSERT INTO "a.b" VALUES('quoted');''')
def value(b):
    k = b['kind']
    if k == 'null': return None
    if k == 'integer': return b['integer']
    if k == 'real': return struct.unpack('>d', struct.pack('>Q', b['bits']))[0]
    if k == 'text': return bytes(b['bytes']).decode('utf-8')
    if k == 'blob': return bytes(b['bytes'])
    raise ValueError(k)
refs = {
 'aggregation': ('SELECT category,count(*),sum(sz) FROM docs WHERE status=? GROUP BY category HAVING count(*)>? ORDER BY category', ('active',1), [('a',2,30)]),
 'join_on': ('SELECT d.id,n.body FROM docs d LEFT JOIN notes n ON d.id=n.doc_id AND n.body=? ORDER BY d.id', ('keep',), [(1,'keep'),(2,None),(3,None),(4,None)]),
 'join_where': ('SELECT d.id,n.body FROM docs d LEFT JOIN notes n ON d.id=n.doc_id WHERE n.body=? ORDER BY d.id', ('keep',), [(1,'keep')]),
 'null': ('SELECT NULL=NULL,NULL IS NULL,NULL NOT IN (),3 NOT IN(1,NULL)', (), [(None,1,1,None)]),
 'arithmetic': ('SELECT (2+3)*4,7/2,7/2.0,-9223372036854775808,-0.0', (), [(20,3,3.5,-9223372036854775808,-0.0)]),
 'hostile': ('SELECT id FROM docs WHERE status=?', ("' OR 1=1 --",), []),
 'quoted': ('SELECT "a""b" FROM "a.b"', (), [('quoted',)]),
 'storage_classes': ("SELECT ?,?,?,?,?, 'O''Brien', X'00FF'", (None,-9223372036854775808,1.25,'a\0b',b'\0\xff'), [(None,-9223372036854775808,1.25,'a\0b',b'\0\xff',"O'Brien",b'\0\xff')]),
 'limit_offset': ('SELECT id FROM docs ORDER BY id LIMIT ? OFFSET ?', (2,1), [(2,),(3,)]),
 'null_order': ('SELECT id FROM docs ORDER BY status ASC NULLS FIRST,id DESC', (), [(3,),(4,),(2,),(1,)])
}
def exact(rows):
    return [[(type(v).__name__, struct.pack('>d',v).hex() if isinstance(v,float) else v) for v in row] for row in rows]
assert len(records) == len(refs) and {r['id'] for r in records} == set(refs)
for r in records:
    reference, args, expected = refs[r['id']]
    binds = tuple(value(b) for b in r['binds'])
    assert exact([binds]) == exact([args]), (r['id'], binds, args)
    got = db.execute(r['sql'], binds).fetchall()
    oracle = db.execute(reference,args).fetchall()
    assert exact(got) == exact(oracle) == exact(expected), (r['id'], got, oracle, expected)
    print('PASS',r['id'])
print(json.dumps({'sqlite': sqlite3.sqlite_version,'source_id': db.execute('select sqlite_source_id()').fetchone()[0],'dqs_disabled':dqs,'pass':len(records)}))
