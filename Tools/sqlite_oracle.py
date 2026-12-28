#!/usr/bin/env python3
"""Execute emitted Swift SQL against an independent, strict-DQS SQLite oracle.

Usage:
  swift run --quiet SQLOracleFixtures > /tmp/swift-sql-fixtures.json
  python3 Tools/sqlite_oracle.py --fixtures /tmp/swift-sql-fixtures.json
  python3 Tools/sqlite_oracle.py --swift /path/to/swift

The host engine version is always recorded. A host pass does not qualify the
shipping 3.54.1 profile. Use --require-sqlite-version 3.54.1 for that admission.
No third-party Python packages or database files are required.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
from pathlib import Path
import shutil
import sqlite3
import struct
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
PROFILE_SQLITE_VERSION = "3.54.1"


def reference_cases():
    """Handwritten source and expected rows; never derived from emitted SQL."""
    secret = "sensitive'); DROP TABLE documents; --"
    return {
        "f3a-update-query-tuple": (
            "UPDATE mut_items SET (id,label)=(SELECT ?,?) WHERE id=? RETURNING id,label", [2,'new',1],
            {"mutation": {"after": [(2,'new'),(5,'keep')], "returned": [(2,'new')]}},
        ),
        "f3a-update-query-correlated": (
            "UPDATE mut_items SET (id,label)=(SELECT s.id,s.newlabel FROM mut_source AS s WHERE s.id=mut_items.id)", [],
            {"mutation": {"after": [(1,'from-one'),(5,'from-five')], "returned": []}},
        ),
        "f3a-update-query-width": (
            "UPDATE mut_items SET (id,label)=(SELECT ?)", [2],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": "2 columns assigned 1 values", "inTransaction": True}},
        ),
        "f3a-update-query-single": (
            "UPDATE mut_items SET (label)=(SELECT ?) WHERE id=?", ['single',1],
            {"mutation": {"after": [(1,'single'),(5,'keep')], "returned": []}},
        ),
        "f3a-update-tuple": (
            "UPDATE mut_items SET label=?,(id,label)=(?,?) WHERE id=? RETURNING id,label", ['first',2,'new',1],
            {"mutation": {"after": [(2,'new'),(5,'keep')], "returned": [(2,'new')]}},
        ),
        "f3a-update-from": (
            "UPDATE mut_items AS m SET label=s.newlabel FROM mut_source AS s WHERE m.id=s.id AND m.id>? RETURNING id,label,?", [1,99],
            {"mutation": {"after": [(1,'existing'),(5,'from-five')], "returned": [(5,'from-five',99)]}},
        ),
        "f3a-update-from-index": (
            "UPDATE mut_items AS m SET label=s.newlabel FROM mut_source AS s INDEXED BY mut_source_idx WHERE m.id=s.id", [],
            {"mutation": {"after": [(1,'from-one'),(5,'from-five')], "returned": []}},
        ),
        "f3a-update-returning": (
            "UPDATE mut_items AS m SET label=? WHERE m.id=? RETURNING id,label", ['changed',1],
            {"mutation": {"after": [(1,'changed'),(5,'keep')], "returned": [(1,'changed')]}},
        ),
        "f3a-update-duplicate": (
            "UPDATE mut_items SET label=?,label=? WHERE id=?", ['first','last',1],
            {"mutation": {"after": [(1,'last'),(5,'keep')], "returned": []}},
        ),
        "f3a-update-ignore": (
            "UPDATE OR IGNORE mut_items SET label=NULL WHERE id=?", [1],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "returned": []}},
        ),
        "f3a-update-abort": (
            "UPDATE OR ABORT mut_items SET label=NULL WHERE id=?", [1],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": "NOT NULL constraint failed: mut_items.label", "inTransaction": True}},
        ),
        "f3a-update-fail": (
            "UPDATE OR FAIL mut_items SET label=NULL WHERE id=?", [1],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": "NOT NULL constraint failed: mut_items.label", "inTransaction": True}},
        ),
        "f3a-update-rollback": (
            "UPDATE OR ROLLBACK mut_items SET label=NULL WHERE id=?", [1],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": "NOT NULL constraint failed: mut_items.label", "inTransaction": False}},
        ),
        "f3a-update-replace": (
            "UPDATE OR REPLACE mut_items SET label=NULL WHERE id=?", [1],
            {"mutation": {"after": [(1,'default'),(5,'keep')], "returned": []}},
        ),
        "f3a-delete-returning": (
            "DELETE FROM mut_items AS m WHERE m.id=? RETURNING id,label", [5],
            {"mutation": {"after": [(1,'existing')], "returned": [(5,'keep')]}},
        ),
        "f3a-with-insert": (
            "WITH x(n,l) AS (VALUES (?,?)) INSERT INTO mut_items(id,label) SELECT n,l FROM x RETURNING id,?", [2,'a','last'],
            {"mutation": {"after": [(1,'existing'),(2,'a'),(5,'keep')], "returned": [(2,'last')]}},
        ),
        "f3a-with-insert-nested": (
            "WITH x(n,l) AS (VALUES (?,?)) INSERT INTO mut_items(id,label) WITH y AS (SELECT * FROM x) SELECT n,l FROM y", [2,'a'],
            {"mutation": {"after": [(1,'existing'),(2,'a'),(5,'keep')], "returned": []}},
        ),
        "f3a-with-upsert": (
            "WITH x(n,l) AS (VALUES (?,?)) INSERT INTO mut_items(id,label) SELECT n,l FROM x WHERE 1 ON CONFLICT(id) DO UPDATE SET label=excluded.label", [1,'a'],
            {"mutation": {"after": [(1,'a'),(5,'keep')], "returned": []}},
        ),
        "f3a-with-update-from": (
            "WITH x(n,l) AS (VALUES (?,?)) UPDATE mut_items SET label=l||? FROM x WHERE id=n", [5,'a','!'],
            {"mutation": {"after": [(1,'existing'),(5,'a!')], "returned": []}},
        ),
        "f3a-with-delete-recursive": (
            "WITH RECURSIVE c(n) AS (SELECT ? UNION ALL SELECT n+1 FROM c WHERE n<?) DELETE FROM mut_items WHERE id IN (SELECT n FROM c) RETURNING id", [1,4],
            {"mutation": {"after": [(5,'keep')], "returned": [(1,)]}},
        ),
        "f3a-with-returning": (
            "WITH x(n,l) AS (VALUES (?,?)) DELETE FROM mut_items WHERE id=5 RETURNING (SELECT l FROM x)", [5,'a'],
            {"mutation": {"after": [(1,'existing')], "returned": [('a',)]}},
        ),
        "f3a-with-target": (
            "WITH x(n,l) AS (VALUES (?,?)) DELETE FROM x", [5,'a'],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": "no such table: x"}},
        ),
        "f2b-explain-plan-index": ("EXPLAIN QUERY PLAN SELECT newlabel FROM mut_source WHERE newlabel=?", ['from-one'], {"explain": {"columns": ["id","parent","notused","detail"], "contains": "USING COVERING INDEX explain_label"}}),
        "f2b-explain-program": ("EXPLAIN SELECT label FROM mut_items", [], {"explain": {"columns": OPCODE_COLUMNS, "contains": "ResultRow"}}),
        "f2b-explain-insert": ("EXPLAIN INSERT INTO mut_items(id,label) VALUES (?,?)", [2,'a'], {"explain": {"columns": OPCODE_COLUMNS, "contains": "Insert"}}),
        "f2b-explain-update": ("EXPLAIN QUERY PLAN UPDATE mut_items SET label=? WHERE id=?", ['changed',1], {"explain": {"columns": ["id","parent","notused","detail"], "contains": "USING INTEGER PRIMARY KEY"}}),
        "f2b-explain-delete": ("EXPLAIN DELETE FROM mut_items", [], {"explain": {"columns": OPCODE_COLUMNS, "contains": "Clear"}}),
        "f2b-explain-missing-table": ("EXPLAIN QUERY PLAN SELECT n FROM missing", [], {"explain": {"error": "no such table: missing"}}),
        "f3a-delete-all": (
            "DELETE FROM mut_items", [], {"mutation": {"after": [], "returned": []}},
        ),
        "f3a-insert-select": (
            "INSERT INTO mut_items(id,label) SELECT ?,? RETURNING id,label", [2,'a'],
            {"mutation": {"after": [(1,'existing'),(2,'a'),(5,'keep')], "returned": [(2,'a')]}},
        ),
        "f3a-insert-compound": (
            "INSERT INTO mut_items(id,label) SELECT ?,? UNION ALL SELECT ?,?", [2,'a',3,'b'],
            {"mutation": {"after": [(1,'existing'),(2,'a'),(3,'b'),(5,'keep')], "returned": []}},
        ),
        "f3a-insert-select-width": (
            "INSERT INTO mut_items(id) SELECT ?,?", [2,'a'],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": "2 values for 1 columns", "inTransaction": True}},
        ),
        "f3a-insert-values-query": (
            "INSERT INTO mut_items(id,label) VALUES (?,?)", [2,'a'],
            {"mutation": {"after": [(1,'existing'),(2,'a'),(5,'keep')], "returned": []}},
        ),
        "f3a-insert-with-query": (
            "INSERT INTO mut_items(id,label) WITH x(n,label) AS (VALUES (?,?)) SELECT n,label FROM x", [2,'a'],
            {"mutation": {"after": [(1,'existing'),(2,'a'),(5,'keep')], "returned": []}},
        ),
        "gext-vector-full-topk": ("SELECT v.id,v.distance FROM vector_full_scan('vec_docs','emb',?,?) AS v ORDER BY v.distance", [VECTOR_QUERY, 2], {"vectorScan": {"rows": [(1, 0.0), (3, 1.0)]}}),
        "gext-vector-full-stream-join": ("SELECT d.label FROM vec_docs d INNER JOIN vector_full_scan('vec_docs','emb',?) v ON d.id=v.id WHERE v.distance<? ORDER BY d.id", [VECTOR_QUERY, 1.5], {"vectorScan": {"rows": [("a",), ("b",), ("c",)]}}),
        "gext-vector-full-stream": ("SELECT v.id,v.distance FROM vector_full_scan('vec_docs','emb',?) AS v ORDER BY v.id", [VECTOR_QUERY], {"vectorScan": {"rows": [(1, 0.0), (2, FLOAT32_SQRT2), (3, 1.0), (4, 2.0)]}}),
        "gext-vector-quantize-topk": ("SELECT v.id FROM vector_quantize_scan('vec_docs','emb',?,?) AS v ORDER BY v.distance", [VECTOR_QUERY, 2], {"vectorScan": {"quantize": True, "rows": [(1,), (3,)]}}),
        "gext-vector-quantize-missing": ("SELECT v.id FROM vector_quantize_scan('vec_docs','emb',?,?) AS v", [VECTOR_QUERY, 1], {"vectorScan": {"error": "vector_quantize() has been called"}}),
        "gext-vector-unprepared": ("SELECT v.id FROM vector_full_scan('vec_plain','emb',?,?) AS v", [VECTOR_QUERY, 1], {"vectorScan": {"error": "unable to retrieve context"}}),
        "gext-vector-dimension": ("SELECT v.id FROM vector_full_scan('vec_docs','emb',?,?) AS v", [VECTOR_WRONG_DIMENSION, 1], {"vectorScan": {"error": "input vector must be 8 bytes"}}),
        "gext-math-scalars": ("SELECT sqrt(?), pow(2,10), floor(-1.5), round(pi(),5), trunc(-2.7), mod(7,3)", [16.0], {"engineExtension": {"option": "ENABLE_MATH_FUNCTIONS", "rows": [(4.0, 1024.0, -2.0, 3.14159, -2.0, 1.0)]}}),
        "gext-math-logarithms": ("SELECT log(2,8), ln(1), log10(100), log2(8), log(1000)", [], {"engineExtension": {"option": "ENABLE_MATH_FUNCTIONS", "rows": [(3.0, 0.0, 2.0, 3.0, 3.0)]}}),
        "gext-math-domain": ("SELECT sqrt(-1), ln(0), acos(2)", [], {"engineExtension": {"option": "ENABLE_MATH_FUNCTIONS", "rows": [(None, None, None)]}}),
        "gext-percentile-group": ("SELECT grp, median(v), percentile(v,?), percentile_cont(v,0.25), percentile_disc(v,0.5) FROM ext_values GROUP BY grp ORDER BY grp", [25], {"engineExtension": {"option": "ENABLE_PERCENTILE", "rows": [("a", 2.5, 1.75, 1.75, 2.0), ("b", 10.0, 10.0, 10.0, 10.0)]}}),
        "gext-percentile-filter-window": ("SELECT id, (median(v) FILTER (WHERE id<4) OVER (PARTITION BY grp)) FROM ext_values WHERE grp='a' ORDER BY id", [], {"engineExtension": {"option": "ENABLE_PERCENTILE", "rows": [(1, 2.0), (2, 2.0), (3, 2.0), (4, 2.0)]}}),
        "gext-percentile-range": ("SELECT percentile(v,?) FROM ext_values", [101], {"engineExtension": {"option": "ENABLE_PERCENTILE", "error": "is not between 0.0 and 100.0"}}),
        "gext-percentile-varying": ("SELECT percentile_cont(v,id/10.0) FROM ext_values", [], {"engineExtension": {"option": "ENABLE_PERCENTILE", "error": "is not the same for all input rows"}}),
        "gext-rtree-real": ('CREATE VIRTUAL TABLE main.ext_boxes USING rtree(id, min_x, max_x, "min""y", max_y, +label)', [], {"engineExtension": {"option": "ENABLE_RTREE", "rtree": {
            "name": "ext_boxes", "columns": ["id", "min_x", "max_x", 'min"y', "max_y", "label"],
            "insert": [(1, 0.0, 2.0, 0.0, 1.0, "a"), (2, 5.0, 7.0, 0.0, 1.0, "b"), (3, 1.5, 6.0, 0.5, 2.0, "c")],
            "query": ("SELECT id, label FROM ext_boxes WHERE max_x>=? AND min_x<=? ORDER BY id", [1.0, 1.8], [(1, "a"), (3, "c")])}}}),
        "gext-rtree-int32": ("CREATE VIRTUAL TABLE ext_tiles USING rtree_i32(id, x0, x1)", [], {"engineExtension": {"option": "ENABLE_RTREE", "rtree": {
            "name": "ext_tiles", "columns": ["id", "x0", "x1"],
            "insert": [(1, 0, 10), (2, 20, 30)],
            "query": ("SELECT id, x1 FROM ext_tiles WHERE x0<=? ORDER BY id", [15.7], [(1, 10)])}}}),
        "gext-rtree-five-dimensions": ("CREATE VIRTUAL TABLE ext_space USING rtree(id, a0, a1, b0, b1, c0, c1, d0, d1, e0, e1)", [], {"engineExtension": {"option": "ENABLE_RTREE", "rtree": {
            "name": "ext_space", "columns": ["id", "a0", "a1", "b0", "b1", "c0", "c1", "d0", "d1", "e0", "e1"],
            "insert": [(1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1)],
            "query": ("SELECT id FROM ext_space WHERE e1>=?", [0.5], [(1,)])}}}),
        "gext-rtree-if-not-exists": ("CREATE VIRTUAL TABLE IF NOT EXISTS ext_existing USING rtree(id, y0, y1)", [], {"engineExtension": {"option": "ENABLE_RTREE", "rtree": {"name": "ext_existing", "existing": True}}}),
        "gext-rtree-duplicate": ("CREATE VIRTUAL TABLE ext_existing USING rtree(id, y0, y1)", [], {"engineExtension": {"option": "ENABLE_RTREE", "rtree": {"name": "ext_existing", "error": "already exists"}}}),
        "f3c-fts5-basic": ("CREATE VIRTUAL TABLE vt_basic USING fts5(title, body)", [], {"fts5Table": {
            "name": "vt_basic", "shadow": ["config", "content", "data", "docsize", "idx"],
            "populate": "INSERT INTO vt_basic(rowid,title,body) SELECT id,title,body FROM fts_src",
            "queries": [["walked", [2]], ["body : known", [1, 2]], ["hello OR path", [1, 3]]]}}),
        "f3c-fts5-porter-prefix": ("CREATE VIRTUAL TABLE main.vt_porter USING fts5(title, body, tokenize='porter unicode61 remove_diacritics 2 tokenchars ''-''', prefix='2 3')", [], {"fts5Table": {
            "name": "vt_porter", "shadow": ["config", "content", "data", "docsize", "idx"],
            "populate": "INSERT INTO vt_porter(rowid,title,body) SELECT id,title,body FROM fts_src",
            "queries": [["run", [1]], ["walk", [2]], ["cafe", [1]], ['"well-known"', [1]], ["known", [2]], ["wel*", [1]]]}}),
        "f3c-fts5-external-content": ("CREATE VIRTUAL TABLE vt_external USING fts5(\"ti\"\"tle\", body UNINDEXED, content='fts''src', content_rowid='id', columnsize=0, detail=columns)", [], {"fts5Table": {
            "name": "vt_external", "shadow": ["config", "data", "idx"],
            "populate": "INSERT INTO vt_external(vt_external) VALUES('rebuild')",
            "queries": [["hello", [3]], ["world OR walked", [2, 3]], ["path", []]],
            "content": ["SELECT body FROM vt_external WHERE vt_external MATCH 'hello'", [("other",)]],
            "queryError": ['"hello world"', "phrase queries are not supported"]}}),
        "f3c-fts5-contentless-trigram": ("CREATE VIRTUAL TABLE vt_trigram USING fts5(body, tokenize='trigram case_sensitive 0 remove_diacritics 1', content='', contentless_delete=1)", [], {"fts5Table": {
            "name": "vt_trigram", "shadow": ["config", "data", "docsize", "idx"],
            "populate": "INSERT INTO vt_trigram(rowid,body) SELECT id,title FROM fts_src",
            "queries": [["unn", [1]], ["CAF", [1]], ["ell", [3]]],
            "content": ["SELECT body FROM vt_trigram WHERE vt_trigram MATCH 'ell'", [(None,)]],
            "delete": [3, "ell"]}}),
        "f3c-fts5-ascii-locale": ("CREATE VIRTUAL TABLE IF NOT EXISTS vt_ascii USING fts5(body, tokenize='ascii separators ''.''', locale=1, tokendata=0)", [], {"fts5Table": {
            "name": "vt_ascii", "shadow": ["config", "content", "data", "docsize", "idx"],
            "populate": "INSERT INTO vt_ascii(rowid,body) SELECT id,body FROM fts_src",
            "queries": [["a", [2]], ["b", [2]], ["known", [1, 2]]],
            "content": ["SELECT fts5_get_locale(vt_ascii, 0) FROM vt_ascii WHERE vt_ascii MATCH 'a'", [(None,)]]}}),
        "f3c-fts5-if-not-exists": ("CREATE VIRTUAL TABLE IF NOT EXISTS fts_existing USING fts5(other)", [], {"fts5Table": {"name": "fts_existing", "existing": True}}),
        "f3c-fts5-duplicate": ("CREATE VIRTUAL TABLE fts_existing USING fts5(other)", [], {"fts5Table": {"name": "fts_existing", "error": "already exists"}}),
        "f3c-fts5-reserved-column": ("CREATE VIRTUAL TABLE vt_reserved USING fts5(rank)", [], {"fts5Table": {"name": "vt_reserved", "error": "reserved fts5 column name"}}),
        "f3c-fts5-contentless-delete-columnsize": ("CREATE VIRTUAL TABLE vt_bad_delete USING fts5(a, content='', contentless_delete=1, columnsize=0)", [], {"fts5Table": {"name": "vt_bad_delete", "error": "incompatible with columnsize=0"}}),
        "f3c-fts5-external-missing": ("CREATE VIRTUAL TABLE vt_missing USING fts5(a, content='fts_absent')", [], {"fts5Table": {"name": "vt_missing", "lazyError": ["SELECT * FROM vt_missing", "no such table"]}}),
        "f3b-alter-rename-table": ("ALTER TABLE main.alt_source RENAME TO alt_renamed", [], {"schemaAlter": {"kind": "rename-table"}}),
        "f3b-alter-rename-column": ("ALTER TABLE alt_source RENAME COLUMN label TO title", [], {"schemaAlter": {"kind": "rename-column"}}),
        "f3b-alter-drop-column": ("ALTER TABLE alt_source DROP COLUMN extra", [], {"schemaAlter": {"kind": "drop-column"}}),
        "f3b-alter-add-column": ("ALTER TABLE alt_source ADD COLUMN state TEXT DEFAULT 'new' NOT NULL", [], {"schemaAlter": {"kind": "add-column"}}),
        "f3b-alter-add-unique": ("ALTER TABLE alt_source ADD COLUMN state TEXT UNIQUE", [], {"schemaAlter": {"error": "Cannot add a UNIQUE column"}}),
        "f3b-alter-add-changing-default": ("ALTER TABLE alt_source ADD COLUMN made TEXT DEFAULT (CURRENT_TIMESTAMP)", [], {"schemaAlter": {"error": "Cannot add a column with non-constant default"}}),
        "f3b-alter-drop-primary": ("ALTER TABLE alt_source DROP COLUMN id", [], {"schemaAlter": {"error": "cannot drop PRIMARY KEY column"}}),
        "f3b-alter-missing-column": ("ALTER TABLE alt_source RENAME COLUMN missing TO x", [], {"schemaAlter": {"error": "no such column"}}),
        "f3b-alter-duplicate-name": ("ALTER TABLE alt_source RENAME TO alt_existing", [], {"schemaAlter": {"error": "already another table or index"}}),
        "f3b-index-json-partial": ("CREATE INDEX idx_positive ON idx_docs(json_extract(doc,'$.n') DESC) WHERE json_extract(doc,'$.n')>0", [], {"schemaIndex": {"name": "idx_positive", "created": True, "kind": "json"}}),
        "f3b-index-unique-collation": ("CREATE UNIQUE INDEX idx_labels ON idx_docs(label COLLATE NOCASE DESC)", [], {"schemaIndex": {"name": "idx_labels", "created": True, "kind": "unique"}}),
        "f3b-index-if-not-exists": ("CREATE INDEX IF NOT EXISTS idx_existing ON idx_docs(doc)", [], {"schemaIndex": {"name": "idx_existing", "created": False, "kind": "existing"}}),
        "f3b-index-duplicate": ("CREATE INDEX idx_existing ON idx_docs(doc)", [], {"schemaIndex": {"name": "idx_existing", "created": False, "error": "already exists", "errorPrefix": "index "}}),
        "f3b-index-subquery": ("CREATE INDEX idx_invalid ON idx_docs((SELECT 1))", [], {"schemaIndex": {"name": "idx_invalid", "created": False, "error": "subqueries prohibited in index expressions"}}),
        "f3b-index-nondeterministic": ("CREATE INDEX idx_invalid ON idx_docs(random())", [], {"schemaIndex": {"name": "idx_invalid", "created": False, "error": "non-deterministic functions prohibited in index expressions"}}),
        "f3b-index-where-subquery": ("CREATE INDEX idx_invalid ON idx_docs(label) WHERE (SELECT 1)", [], {"schemaIndex": {"name": "idx_invalid", "created": False, "error": "subqueries prohibited in partial index WHERE clauses"}}),
        "f3b-index-where-nondeterministic": ("CREATE INDEX idx_invalid ON idx_docs(label) WHERE random()>0", [], {"schemaIndex": {"name": "idx_invalid", "created": False, "error": "non-deterministic functions prohibited in partial index WHERE clauses"}}),
        "f3b-json-generated-virtual": ("CREATE TABLE st_json(doc TEXT, n INTEGER GENERATED ALWAYS AS (json_extract(doc,'$.n')) VIRTUAL)", [], {"schemaGeneratedJSON": {"hidden": 2}}),
        "f3b-json-generated-stored": ("CREATE TABLE st_json(doc TEXT, n INTEGER GENERATED ALWAYS AS (json_extract(doc,'$.n')) STORED)", [], {"schemaGeneratedJSON": {"hidden": 3}}),
        "f3b-generated-virtual": ("CREATE TABLE st_generated(n INTEGER, g INTEGER GENERATED ALWAYS AS (n*2) VIRTUAL)", [], {"schemaGenerated": {"hidden": 2}}),
        "f3b-generated-stored": ("CREATE TABLE st_generated(n INTEGER, g INTEGER GENERATED ALWAYS AS (n*2) STORED)", [], {"schemaGenerated": {"hidden": 3}}),
        "f3b-generated-subquery": ("CREATE TABLE st_generated(n, g GENERATED ALWAYS AS ((SELECT 1)) VIRTUAL)", [], {"schemaGenerated": {"error": "subqueries prohibited in generated columns"}}),
        "f3b-generated-nondeterministic": ("CREATE TABLE st_generated(n, g GENERATED ALWAYS AS (random()) STORED)", [], {"schemaGenerated": {"error": "non-deterministic functions prohibited in generated columns"}}),
        "f3b-generated-default": ("CREATE TABLE st_generated(n INTEGER, g INTEGER DEFAULT 0 GENERATED ALWAYS AS (n*2) STORED)", [], {"schemaGenerated": {"error": "error in generated column"}}),
        "f3b-generated-only": ("CREATE TABLE st_generated(g INTEGER GENERATED ALWAYS AS (1) VIRTUAL)", [], {"schemaGenerated": {"error": "must have at least one non-generated column"}}),
        "f3b-constraint-primary-key": ("CREATE TABLE tc(a INTEGER, b TEXT, PRIMARY KEY(a,b))", [], {"tableConstraint": {"steps": [("INSERT INTO tc VALUES(1,'x'),(1,'y')", None), ("INSERT INTO tc VALUES(1,'x')", "UNIQUE constraint failed")], "query": ("SELECT name,pk FROM pragma_table_info('tc')", [("a",1),("b",2)])}}),
        "f3b-constraint-unique": ("CREATE TABLE tc(a INTEGER, b TEXT, CONSTRAINT pair UNIQUE(a,b COLLATE NOCASE DESC))", [], {"tableConstraint": {"steps": [("INSERT INTO tc VALUES(1,'x'),(2,'X')", None), ("INSERT INTO tc VALUES(1,'X')", "UNIQUE constraint failed")], "query": ("SELECT i.name,x.\"desc\",x.coll FROM pragma_index_list('tc') l, pragma_index_xinfo(l.name) x JOIN pragma_table_info('tc') i ON i.cid=x.cid WHERE x.key ORDER BY x.seqno", [("a",0,"BINARY"),("b",1,"NOCASE")])}}),
        "f3b-constraint-check": ("CREATE TABLE tc(a INTEGER, b TEXT, CONSTRAINT shorter CHECK(a<length(b)))", [], {"tableConstraint": {"steps": [("INSERT INTO tc VALUES(1,'xy'),(5,NULL)", None), ("INSERT INTO tc VALUES(2,'xy')", "CHECK constraint failed: shorter")], "query": ("SELECT a,b FROM tc ORDER BY a", [(1,"xy"),(5,None)])}}),
        "f3b-constraint-check-subquery": ("CREATE TABLE tc(a INTEGER, b TEXT, CHECK((SELECT 1)))", [], {"tableConstraint": {"error": "subqueries prohibited in CHECK constraints"}}),
        "f3b-constraint-foreign-key": ("CREATE TABLE tc(a INTEGER, b TEXT, CONSTRAINT parent FOREIGN KEY(a,b) REFERENCES tc_parent(x,y) ON DELETE CASCADE ON UPDATE CASCADE)", [], {"tableConstraint": {"steps": [("INSERT INTO tc VALUES(1,'p'),(2,'q'),(3,NULL)", None), ("INSERT INTO tc VALUES(1,'q')", "FOREIGN KEY constraint failed"), ("UPDATE tc_parent SET y='r' WHERE x=1", None), ("DELETE FROM tc_parent WHERE x=2", None)], "query": ("SELECT a,b FROM tc ORDER BY a", [(1,"r"),(3,None)])}}),
        "f3b-constraint-foreign-key-implicit": ("CREATE TABLE tc(a INTEGER, b TEXT, FOREIGN KEY(a,b) REFERENCES tc_parent)", [], {"tableConstraint": {"steps": [("INSERT INTO tc VALUES(1,'p')", None), ("INSERT INTO tc VALUES(9,'p')", "FOREIGN KEY constraint failed"), ("DELETE FROM tc_parent WHERE x=1", "FOREIGN KEY constraint failed")], "query": ("SELECT a,b FROM tc", [(1,"p")])}}),
        "f3b-constraint-foreign-key-deferred": ("CREATE TABLE tc(a INTEGER, b TEXT, FOREIGN KEY(a,b) REFERENCES tc_parent DEFERRABLE INITIALLY DEFERRED)", [], {"tableConstraint": {"steps": [("BEGIN", None), ("INSERT INTO tc VALUES(9,'z')", None), ("COMMIT", "FOREIGN KEY constraint failed"), ("INSERT INTO tc_parent VALUES(9,'z')", None), ("COMMIT", None)], "query": ("SELECT a,b FROM tc", [(9,"z")])}}),
        "f3b-constraint-missing-column": ("CREATE TABLE tc(a INTEGER, b TEXT, PRIMARY KEY(missing))", [], {"tableConstraint": {"error": "no such column: "}}),
        "f3b-constraint-two-primary-keys": ("CREATE TABLE tc(a INTEGER, b TEXT, PRIMARY KEY(a), PRIMARY KEY(b))", [], {"tableConstraint": {"error": "more than one primary key"}}),
        "f3b-option-without-rowid": ("CREATE TABLE tc(a INTEGER, b TEXT, PRIMARY KEY(a,b)) WITHOUT ROWID", [], {"tableConstraint": {"steps": [("INSERT INTO tc VALUES(1,'x')", None), ("INSERT INTO tc VALUES(1,NULL)", "NOT NULL constraint failed"), ("SELECT rowid FROM tc", "no such column: rowid")], "query": ("SELECT wr,strict FROM pragma_table_list('tc')", [(1,0)])}}),
        "f3b-option-without-rowid-no-key": ("CREATE TABLE tc(a INTEGER, b TEXT) WITHOUT ROWID", [], {"tableConstraint": {"error": "PRIMARY KEY missing on table tc"}}),
        "f3b-option-strict": ("CREATE TABLE tc(a INTEGER, b ANY) STRICT", [], {"tableConstraint": {"steps": [("INSERT INTO tc VALUES('1','1')", None), ("INSERT INTO tc VALUES('x',1)", "cannot store TEXT value in INTEGER column")], "query": ("SELECT typeof(a),typeof(b),(SELECT strict FROM pragma_table_list('tc')) FROM tc", [("integer","text",1)])}}),
        "f3b-option-strict-untyped": ("CREATE TABLE tc(a INTEGER, b) STRICT", [], {"tableConstraint": {"error": "missing datatype for tc.b"}}),
        "f3b-option-strict-numeric": ("CREATE TABLE tc(a INTEGER, b NUMERIC) STRICT", [], {"tableConstraint": {"error": "unknown datatype for tc.b"}}),
        "f3b-option-both": ("CREATE TABLE tc(a INTEGER, b TEXT, PRIMARY KEY(a)) WITHOUT ROWID, STRICT", [], {"tableConstraint": {"steps": [("INSERT INTO tc VALUES(1,'x')", None)], "query": ("SELECT wr,strict FROM pragma_table_list('tc')", [(1,1)])}}),
        "f3b-option-any-not-strict": ("CREATE TABLE tc(a INTEGER, b ANY)", [], {"tableConstraint": {"steps": [("INSERT INTO tc VALUES(1,'1')", None)], "query": ("SELECT typeof(b) FROM tc", [("integer",)])}}),
        "f3b-check-named": ("CREATE TABLE st_checked(n INTEGER CONSTRAINT positive CHECK(n>0))", [], {"schemaCheck": {"name": "st_checked", "constraint": "positive"}}),
        "f3b-check-unnamed": ("CREATE TABLE st_unnamed(n INTEGER CHECK(n>0))", [], {"schemaCheck": {"name": "st_unnamed", "constraint": None}}),
        "f3b-check-subquery": ("CREATE TABLE st_check_subquery(n CHECK((SELECT 1)))", [], {"schemaCheck": {"name": "st_check_subquery", "error": "subqueries prohibited in CHECK constraints"}}),
        "f3b-reference-update-no-action": ("CREATE TABLE fk_child(parent_id INTEGER DEFAULT 9 REFERENCES fk_parent(id) ON UPDATE NO ACTION)", [], {"schemaReference": {"action": "NO ACTION", "implicit": False, "updateAction": "NO ACTION", "updateOutcome": "restricted"}}),
        "f3b-reference-update-restrict": ("CREATE TABLE fk_child(parent_id INTEGER DEFAULT 9 REFERENCES fk_parent(id) ON UPDATE RESTRICT)", [], {"schemaReference": {"action": "NO ACTION", "implicit": False, "updateAction": "RESTRICT", "updateOutcome": "restricted"}}),
        "f3b-reference-update-set-null": ("CREATE TABLE fk_child(parent_id INTEGER DEFAULT 9 REFERENCES fk_parent(id) ON UPDATE SET NULL)", [], {"schemaReference": {"action": "NO ACTION", "implicit": False, "updateAction": "SET NULL", "updateOutcome": "null"}}),
        "f3b-reference-update-set-default": ("CREATE TABLE fk_child(parent_id INTEGER DEFAULT 9 REFERENCES fk_parent(id) ON UPDATE SET DEFAULT)", [], {"schemaReference": {"action": "NO ACTION", "implicit": False, "updateAction": "SET DEFAULT", "updateOutcome": "default"}}),
        "f3b-reference-no-action": ("CREATE TABLE fk_child(parent_id INTEGER DEFAULT 9 REFERENCES fk_parent(id) ON DELETE NO ACTION ON UPDATE CASCADE)", [], {"schemaReference": {"action": "NO ACTION", "implicit": False, "outcome": "restricted"}}),
        "f3b-reference-restrict": ("CREATE TABLE fk_child(parent_id INTEGER DEFAULT 9 REFERENCES fk_parent(id) ON DELETE RESTRICT ON UPDATE CASCADE)", [], {"schemaReference": {"action": "RESTRICT", "implicit": False, "outcome": "restricted"}}),
        "f3b-reference-set-null": ("CREATE TABLE fk_child(parent_id INTEGER DEFAULT 9 REFERENCES fk_parent(id) ON DELETE SET NULL ON UPDATE CASCADE)", [], {"schemaReference": {"action": "SET NULL", "implicit": False, "outcome": "null"}}),
        "f3b-reference-set-default": ("CREATE TABLE fk_child(parent_id INTEGER DEFAULT 9 REFERENCES fk_parent(id) ON DELETE SET DEFAULT ON UPDATE CASCADE)", [], {"schemaReference": {"action": "SET DEFAULT", "implicit": False, "outcome": "default"}}),
        "f3b-reference-cascade": ("CREATE TABLE fk_child(parent_id INTEGER DEFAULT 9 REFERENCES fk_parent(id) ON DELETE CASCADE ON UPDATE CASCADE)", [], {"schemaReference": {"action": "CASCADE", "implicit": False, "outcome": "cascade"}}),
        "f3b-reference-implicit": ("CREATE TABLE fk_child(parent_id INTEGER DEFAULT 9 REFERENCES fk_parent ON DELETE CASCADE ON UPDATE CASCADE)", [], {"schemaReference": {"action": "CASCADE", "implicit": True, "outcome": "cascade"}}),
        "f3b-column-defaults": ("CREATE TABLE st_defaults(n INTEGER DEFAULT -7, r REAL DEFAULT 1.5, t TEXT DEFAULT 'O''Brien' COLLATE NOCASE UNIQUE, b BLOB DEFAULT X'00FF', z TEXT DEFAULT NULL)", [], {"schemaTable": {"name": "st_defaults", "schema": "main", "columns": [('n','INTEGER',0,'-7',0),('r','REAL',0,'1.5',0),('t','TEXT',0,"'O''Brien'",0),('b','BLOB',0,"X'00FF'",0),('z','TEXT',0,'NULL',0)], "created": True, "defaults": True}}),
        "f3b-column-default-expressions": ("CREATE TABLE st_clock(n INTEGER, made TEXT DEFAULT (CURRENT_TIMESTAMP) NOT NULL, total INTEGER DEFAULT ((1 + 2)))", [], {"schemaTable": {"name": "st_clock", "schema": "main", "columns": [('n','INTEGER',0,None,0),('made','TEXT',1,'CURRENT_TIMESTAMP',0),('total','INTEGER',0,'(1 + 2)',0)], "created": True, "expressionDefaults": True}}),
        "f3b-column-default-column": ("CREATE TABLE st_refused(a INTEGER, b INTEGER DEFAULT (a))", [], {"schemaTable": {"name": "st_refused", "schema": "main", "created": False, "error": "is not constant", "errorPrefix": "default value of column"}}),
        "f3b-column-autoincrement": ("CREATE TABLE st_sequence(id INTEGER PRIMARY KEY AUTOINCREMENT)", [], {"schemaTable": {"name": "st_sequence", "schema": "main", "columns": [('id','INTEGER',0,None,1)], "created": True, "autoincrement": True}}),
        "f3b-column-autoincrement-text": ("CREATE TABLE st_refused(id TEXT PRIMARY KEY AUTOINCREMENT)", [], {"schemaTable": {"name": "st_refused", "schema": "main", "created": False, "error": "AUTOINCREMENT is only allowed on an INTEGER PRIMARY KEY"}}),
        "f3b-column-collation-missing": ("CREATE TABLE st_unavailable(a TEXT COLLATE missing_collation)", [], {"schemaTable": {"name": "st_unavailable", "schema": "main", "created": False, "error": "missing_collation", "errorPrefix": "no such collation sequence:"}}),
        "f3b-table-constraints": ("CREATE TABLE st_created(id INTEGER PRIMARY KEY, label TEXT NOT NULL UNIQUE)", [], {"schemaTable": {"name": "st_created", "schema": "main", "columns": [('id','INTEGER',0,None,1),('label','TEXT',1,None,0)], "created": True, "constraints": True}}),
        "f3b-table-types": ("CREATE TABLE st_types(i INTEGER, r REAL, t TEXT, b BLOB, n NUMERIC, x)", [], {"schemaTable": {"name": "st_types", "schema": "main", "columns": [('i','INTEGER',0,None,0),('r','REAL',0,None,0),('t','TEXT',0,None,0),('b','BLOB',0,None,0),('n','NUMERIC',0,None,0),('x','',0,None,0)], "created": True}}),
        "f3b-table-temp": ("CREATE TEMP TABLE st_temp(data BLOB)", [], {"schemaTable": {"name": "st_temp", "schema": "temp", "columns": [('data','BLOB',0,None,0)], "created": True}}),
        "f3b-table-if-not-exists": ("CREATE TABLE IF NOT EXISTS st_existing(ignored TEXT)", [], {"schemaTable": {"name": "st_existing", "schema": "main", "columns": [('n','INT',0,None,0)], "created": False}}),
        "f3b-table-duplicate": ("CREATE TABLE st_existing(ignored TEXT)", [], {"schemaTable": {"name": "st_existing", "schema": "main", "created": False, "error": "already exists", "errorPrefix": "table "}}),
        "f3b-ctas-bound": ("CREATE TABLE ct_created AS SELECT CAST(? AS INTEGER) AS n, ? AS tag", ['42','x'], {"schemaTableAs": {"name": "ct_created", "schema": "main", "columns": [('n','INT',0,None,0),('tag','',0,None,0)], "rows": [(42,'x')], "created": True}}),
        "f3b-ctas-temp": ("CREATE TEMP TABLE ct_temp AS SELECT ? AS n", [7], {"schemaTableAs": {"name": "ct_temp", "schema": "temp", "columns": [('n','',0,None,0)], "rows": [(7,)], "created": True}}),
        "f3b-ctas-values": ("CREATE TABLE ct_values AS VALUES (?)", [8], {"schemaTableAs": {"name": "ct_values", "schema": "main", "columns": [('column1','',0,None,0)], "rows": [(8,)], "created": True}}),
        "f3b-ctas-if-not-exists": ("CREATE TABLE IF NOT EXISTS ct_existing AS SELECT ? AS n", [99], {"schemaTableAs": {"name": "ct_existing", "schema": "main", "columns": [('n','INT',0,None,0)], "rows": [(11,)], "created": False}}),
        "f3b-ctas-duplicate": ("CREATE TABLE ct_existing AS SELECT ? AS n", [99], {"schemaTableAs": {"name": "ct_existing", "schema": "main", "created": False, "error": "already exists", "errorPrefix": "table "}}),
        "f3b-create-view": ("CREATE VIEW view_created(answer) AS SELECT n FROM view_source", [], {"schemaView": {"name": "view_created", "schema": "main", "columns": ["answer"], "rows": [(1,), (2,)], "created": True}}),
        "f3b-create-temp-view": ("CREATE TEMP VIEW view_temp(x) AS SELECT 7", [], {"schemaView": {"name": "view_temp", "schema": "temp", "columns": ["x"], "rows": [(7,)], "created": True}}),
        "f3b-create-values-view": ("CREATE VIEW view_values(v) AS VALUES (7)", [], {"schemaView": {"name": "view_values", "schema": "main", "columns": ["v"], "rows": [(7,)], "created": True}}),
        "f3b-create-view-if-not-exists": ("CREATE VIEW IF NOT EXISTS view_existing AS SELECT 999", [], {"schemaView": {"name": "view_existing", "schema": "main", "columns": ["n"], "rows": [(1,), (2,)], "created": False}}),
        "f3b-create-view-duplicate": ("CREATE VIEW view_existing AS SELECT 999", [], {"schemaView": {"name": "view_existing", "schema": "main", "created": False, "error": "already exists", "errorPrefix": "view "}}),
        "f3b-drop-table": ("DROP TABLE main.drop_table", [], {"schema": {"removed": "drop_table"}}),
        "f3b-drop-index": ("DROP INDEX drop_index", [], {"schema": {"removed": "drop_index"}}),
        "f3b-drop-view": ("DROP VIEW drop_view", [], {"schema": {"removed": "drop_view"}}),
        "f3b-drop-trigger": ("DROP TRIGGER drop_trigger", [], {"schema": {"removed": "drop_trigger"}}),
        "f3b-drop-if-exists": ("DROP TABLE IF EXISTS missing", [], {"schema": {"removed": None}}),
        "f3b-drop-index-if-exists": ("DROP INDEX IF EXISTS missing", [], {"schema": {"removed": None}}),
        "f3b-drop-view-if-exists": ("DROP VIEW IF EXISTS missing", [], {"schema": {"removed": None}}),
        "f3b-drop-trigger-if-exists": ("DROP TRIGGER IF EXISTS missing", [], {"schema": {"removed": None}}),
        "f3b-drop-missing": ("DROP TABLE missing", [], {"schema": {"removed": None, "error": "no such table: missing"}}),
        "f3a-upsert-update-tuple": (
            "INSERT INTO mut_items(id,label) VALUES (?,?) ON CONFLICT(id) DO UPDATE SET label=?,(id,label)=(excluded.id,excluded.label) RETURNING id,label", [1,'new','first'],
            {"mutation": {"after": [(1,'new'),(5,'keep')], "returned": [(1,'new')]}},
        ),
        "f3a-upsert-update-query-tuple": (
            "INSERT INTO mut_items(id,label) VALUES (?,?) ON CONFLICT(id) DO UPDATE SET (id,label)=(SELECT excluded.id,excluded.label)", [1,'query'],
            {"mutation": {"after": [(1,'query'),(5,'keep')], "returned": []}},
        ),
        "f3a-upsert-update": (
            "INSERT INTO mut_items(id,label) VALUES (?,?),(?,?) ON CONFLICT(id) DO UPDATE SET label=excluded.label WHERE excluded.label=? RETURNING id,label", [1,'new',2,'insert','new'],
            {"mutation": {"after": [(1,'new'),(2,'insert'),(5,'keep')], "returned": [(1,'new'),(2,'insert')]}},
        ),
        "f3a-upsert-update-filtered": (
            "INSERT INTO mut_items(id,label) VALUES (?,?) ON CONFLICT DO UPDATE SET label=excluded.label WHERE excluded.label=?", [1,'new','different'],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "returned": []}},
        ),
        "f3a-upsert-update-abort": (
            "INSERT OR IGNORE INTO mut_items(id,label) VALUES (?,?),(?,?) ON CONFLICT(id) DO UPDATE SET label=NULL", [2,'insert',1,'new'],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": "NOT NULL constraint failed: mut_items.label", "inTransaction": True}},
        ),
        "f3a-upsert-nothing": (
            "INSERT INTO mut_items(id,label) VALUES (?,?),(?,?) ON CONFLICT DO NOTHING RETURNING id,label", [1,'dupe',2,'new'],
            {"mutation": {"after": [(1,'existing'),(2,'new'),(5,'keep')], "returned": [(2,'new')]}},
        ),
        "f3a-upsert-query": (
            "INSERT INTO mut_items(id,label) SELECT ?,? FROM mut_source AS s WHERE s.id=? ON CONFLICT DO NOTHING", [2,'query',1],
            {"mutation": {"after": [(1,'existing'),(2,'query'),(5,'keep')], "returned": []}},
        ),
        "f3a-upsert-query-ambiguous": (
            "INSERT INTO mut_items(id,label) SELECT ?,? FROM mut_source ON CONFLICT DO NOTHING", [2,'query'],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": 'near "DO": syntax error', "inTransaction": True}},
        ),
        "f3a-upsert-target": (
            "INSERT INTO mut_items(id,label) VALUES (?,?) ON CONFLICT(id) DO NOTHING", [1,'dupe'],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "returned": []}},
        ),
        "f3a-upsert-target-missing": (
            "INSERT INTO mut_items(id,label) VALUES (?,?) ON CONFLICT(label) DO NOTHING", [2,'new'],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": "ON CONFLICT clause does not match any PRIMARY KEY or UNIQUE constraint", "inTransaction": True}},
        ),
        "f3a-upsert-not-null": (
            "INSERT INTO mut_items(id,label) VALUES (?,NULL) ON CONFLICT DO NOTHING", [2],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": "NOT NULL constraint failed: mut_items.label", "inTransaction": True}},
        ),
        "f3a-insert-values": (
            "INSERT INTO mut_items(id,label) VALUES (?,?),(?,?)", [2,'a',3,'b'],
            {"mutation": {"after": [(1,'existing'),(2,'a'),(3,'b'),(5,'keep')], "returned": []}},
        ),
        "f3a-insert-returning": (
            "INSERT INTO mut_items(id,label) VALUES (?,?),(?,?) RETURNING id,label", [2,'a',3,'b'],
            {"mutation": {"after": [(1,'existing'),(2,'a'),(3,'b'),(5,'keep')], "returned": [(2,'a'),(3,'b')]}},
        ),
        "f3a-insert-default": (
            "INSERT INTO mut_items DEFAULT VALUES RETURNING *", [],
            {"mutation": {"after": [(1,'existing'),(5,'keep'),(6,'default')], "returned": [(6,'default')]}},
        ),
        "f3a-insert-duplicate-columns": (
            "INSERT INTO mut_items(id,label,label) VALUES (?,?,?)", [2,'first','second'],
            {"mutation": {"after": [(1,'existing'),(2,'first'),(5,'keep')], "returned": []}},
        ),
        "f3a-insert-ignore": (
            "INSERT OR IGNORE INTO mut_items(id,label) VALUES (?,?),(?,?),(?,?)", [2,'new',1,'dupe',3,'later'],
            {"mutation": {"after": [(1,'existing'),(2,'new'),(3,'later'),(5,'keep')], "returned": []}},
        ),
        "f3a-insert-replace": (
            "INSERT OR REPLACE INTO mut_items(id,label) VALUES (?,?)", [1,'new'],
            {"mutation": {"after": [(1,'new'),(5,'keep')], "returned": []}},
        ),
        "f3a-insert-abort": (
            "INSERT OR ABORT INTO mut_items(id,label) VALUES (?,?),(?,?)", [2,'new',1,'dupe'],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": "UNIQUE constraint failed: mut_items.id", "inTransaction": True}},
        ),
        "f3a-insert-fail": (
            "INSERT OR FAIL INTO mut_items(id,label) VALUES (?,?),(?,?)", [2,'new',1,'dupe'],
            {"mutation": {"after": [(1,'existing'),(2,'new'),(5,'keep')], "error": "UNIQUE constraint failed: mut_items.id", "inTransaction": True}},
        ),
        "f3a-insert-rollback": (
            "INSERT OR ROLLBACK INTO mut_items(id,label) VALUES (?,?),(?,?)", [2,'new',1,'dupe'],
            {"mutation": {"after": [(1,'existing'),(5,'keep')], "error": "UNIQUE constraint failed: mut_items.id", "inTransaction": False}},
        ),
        "f2d-fts5-table-query": ('SELECT f.body,bm25("docs_fts",?) FROM main.docs_fts(?) AS f ORDER BY f.rowid', [2.0,'red'], [('red apple',-1.375e-06)]),
        "f2d-fts5-table-join": ('SELECT t.n,f.body FROM sort_numbers AS t CROSS JOIN docs_fts(?) AS f ORDER BY t.n', ['red'], [(1,'red apple'),(2,'red apple')]),
        "f2d-fts5-equality": ('SELECT body FROM docs_fts WHERE docs_fts=?', ['red'], [('red apple',)]),
        "f2d-fts5-rank": ('SELECT rank FROM docs_fts(?) AS f', ['red'], [(-1e-06,)]),
        "f2d-fts5-query-invalid": ('SELECT f.body FROM docs_fts(?) AS f', ['red AND'], {"error": "fts5: syntax error"}),
        "f2d-fts5-auxiliary": (
            'SELECT rowid,bm25("docs_fts",?),highlight("docs_fts",0,?,?),snippet("docs_fts",0,?,?,?,5),fts5_get_locale("docs_fts",0) '
            'FROM docs_fts WHERE docs_fts MATCH ? ORDER BY rowid',
            [2.0,'[',']','<','>','...','red'], [(1,-1.375e-06,'[red] apple','<red> apple',None)],
        ),
        "f2d-fts5-auxiliary-missing": (
            'SELECT bm25("missing") FROM docs_fts', [], {"error": 'no such column: "missing"'},
        ),
        "f2d-json-each": ("SELECT j.key,j.type,j.value FROM json_each(?) AS j ORDER BY j.key", ['{"a":1,"b":[2,3]}'], [('a','integer',1),('b','array','[2,3]')]),
        "f2d-jsonb-each": ("SELECT j.key,j.type,j.value FROM jsonb_each(?) AS j ORDER BY j.key", ['{"a":1,"b":[2,3]}'], [('a','integer',1),('b','array',b'K\x132\x133')]),
        "f2d-json-tree": ("SELECT j.key,j.atom,j.fullkey FROM json_tree(?,?) AS j WHERE j.type='integer' ORDER BY j.key", ['{"a":1,"b":[2,3]}','$.b'], [(0,2,'$.b[0]'),(1,3,'$.b[1]')]),
        "f2d-jsonb-tree": ("SELECT j.key,j.type,j.value FROM jsonb_tree(?,?) AS j ORDER BY j.id", ['{"a":1,"b":[2,3]}','$.b'], [('b','array',b'K\x132\x133'),(0,'integer',2),(1,'integer',3)]),
        "f2d-json-each-join": ("SELECT t.n,j.value FROM sort_numbers AS t CROSS JOIN json_each(json_array(t.n,t.n+?)) AS j ORDER BY t.n,j.key", [10], [(1,1),(1,11),(2,2),(2,12)]),
        "f2d-json-table-invalid": ("SELECT j.value FROM json_each(?) AS j", ['{'], {"error": "malformed JSON"}),
        "f2d-json-aggregates": (
            "SELECT json_group_array(n ORDER BY n),jsonb_group_array(n ORDER BY n), "
            "json_group_object(CAST(n AS TEXT),n ORDER BY n),jsonb_group_object(CAST(n AS TEXT),n ORDER BY n) FROM sort_numbers",
            [], [('[1,2]',b'K\x131\x132','{"1":1,"2":2}',b'\x8c\x171\x131\x172\x132')],
        ),
        "f2d-json-aggregates-empty": (
            "SELECT json_group_array(n),jsonb_group_array(n),json_group_object('k',n),jsonb_group_object('k',n) FROM sort_numbers WHERE 0",
            [], [('[]',b'\x0b','{}',b'\x0c')],
        ),
        "f2d-json-aggregates-window": (
            "SELECT n,json_group_array(n) OVER (ORDER BY n),jsonb_group_array(n) OVER w FROM sort_numbers WINDOW w AS (ORDER BY n) ORDER BY n",
            [], [(1,'[1]',b'+\x131'),(2,'[1,2]',b'K\x131\x132')],
        ),
        "f2d-json-aggregates-provenance": (
            "SELECT json_group_array(?),json_group_array(json(?))", ['[1]','[1]'], [('["[1]"]','[[1]]')],
        ),
        "f2d-json-aggregates-distinct-filter": (
            "SELECT json_group_array(DISTINCT val ORDER BY val) FILTER (WHERE grp=?), "
            "json(jsonb_group_array(DISTINCT val ORDER BY val) FILTER (WHERE grp=?)) FROM window_data",
            ['a','a'], [('[10,20]','[10,20]')],
        ),
        "f2d-json-mutation-arity-boundaries": (
            "SELECT json_insert('{}'),json_set('{}'),json_replace('{}'),jsonb_insert('{}'),jsonb_set('{}'),jsonb_replace('{}'), "
            "json_remove('{}'),jsonb_remove('{}'),json_type('{}'),json_array_length('[]'),json_pretty('{}'),json_quote(NULL)",
            [], [('{}','{}','{}',b'\x0c',b'\x0c',b'\x0c','{}',b'\x0c','object',0,'{}','null')],
        ),
        "f2d-json-insert-set-replace": (
            "SELECT json_insert('{}',?,?),json_set('{\"a\":1}','$.a',2),json_replace('{\"a\":1}','$.a',2), "
            "jsonb_insert('{}','$.a',1),jsonb_set('{\"a\":1}','$.a',2),jsonb_replace('{\"a\":1}','$.a',2)",
            ['$.a',1], [('{"a":1}','{"a":2}','{"a":2}',b'L\x1aa\x131',b'L\x17a\x132',b'L\x17a\x132')],
        ),
        "f2d-json-remove-patch": (
            "SELECT json_remove('{\"a\":1,\"b\":2}','$.a'),jsonb_remove('{\"a\":1,\"b\":2}','$.a'), "
            "json_patch('{\"a\":1}','{\"b\":2}'),jsonb_patch('{\"a\":1}','{\"b\":2}')",
            [], [('{"b":2}',b'L\x17b\x132','{"a":1,"b":2}',b'\x8c\x17a\x131\x17b\x132')],
        ),
        "f2d-json-inspection": (
            "SELECT json_type('{\"a\":null}','$.a'),json_type('{}','$.a'),json_array_length('{\"a\":[1,2]}','$.a'),json_quote(?),json_pretty('{\"a\":1}','.')",
            ['[1]'], [('null',None,2,'"[1]"','{\n."a": 1\n}')],
        ),
        "f2d-json-value-provenance": (
            "SELECT json_set('{}','$.a',?),json_set('{}','$.a',json(?)),json_extract('{\"a.b\":3}',?)",
            ['[1]','[1]','$."a.b"'], [('{"a":"[1]"}','{"a":[1]}',3)],
        ),
        "f2d-json-conversion-validation": (
            "SELECT json(?),jsonb(?),json_valid(?,1),json_valid(?,2),json_error_position(?)",
            [' {"a":1} ','{"a":1}','{a:1}','{a:1}','{'], [('{"a":1}', b'L\x17a\x131', 0, 1, 2)],
        ),
        "f2d-json-arity-boundaries": (
            "SELECT json_valid('{}'),json_extract('{}'),jsonb_extract('{}'),json_array(),json_object(),jsonb_array(),jsonb_object()",
            [], [(1,None,None,'[]','{}',b'\x0b',b'\x0c')],
        ),
        "f2d-json-extraction": (
            "SELECT json_extract(?,?),json_extract(?,?),json_extract(?,?),json_extract(?),json_extract(?,?,?),jsonb_extract(?,?)",
            ['{"a":1,"n":null}','$.a','{"a":1,"n":null}','$.n','{"a":1,"n":null}','$.missing','{}','{"a":1}','$.a','$.missing','{"a":{"b":2}}','$.a'],
            [(1,None,None,None,'[1,null]',b'L\x17b\x132')],
        ),
        "f2d-json-constructors": (
            "SELECT json_array(?,json(?)),json_object(?,?),jsonb_array(1),jsonb_object(?,1)",
            ['[1]','[1]','k','[1]','a'], [('["[1]",[1]]','{"k":"[1]"}',b'+\x131',b'L\x17a\x131')],
        ),
        "f2d-json-invalid": ("SELECT json(?)", ['{'], {"error": "malformed JSON"}),
        "f2d-json-invalid-path": ("SELECT json_extract(?,?)", ['[1]','$['], {"error": "bad JSON path"}),
        "f2c-aggregate-ordering": (
            "SELECT group_concat(n ORDER BY n DESC), group_concat(n,? ORDER BY n DESC), "
            "string_agg(n,? ORDER BY n ASC), sum(n ORDER BY n), group_concat(DISTINCT n ORDER BY n DESC) FILTER (WHERE n>?) FROM sort_numbers",
            ["|","/",0], [("2,1","2|1","1/2",3,"2,1")],
        ),
        "f2c-aggregate-ordering-null": (
            "SELECT grp, group_concat(val,'|' ORDER BY val DESC NULLS LAST) FROM window_data GROUP BY grp ORDER BY grp",
            [], [("a","20|10|10"), ("b","5")],
        ),
        "f2c-string-aggregates": (
            "SELECT group_concat(n), group_concat(n,?), string_agg(n,?), group_concat(DISTINCT n), "
            "group_concat(n,?) FILTER (WHERE n>?) FROM (SELECT n FROM sort_numbers ORDER BY n) AS s",
            ["|","/","!",1], [("1,2","1|2","1/2","1,2","2")],
        ),
        "f2c-string-aggregate-windows": (
            "SELECT n, group_concat(n,'|') OVER (ORDER BY n), string_agg(n,'/') OVER (ORDER BY n), group_concat(n) OVER w "
            "FROM sort_numbers WINDOW w AS (ORDER BY n) ORDER BY n",
            [], [(1,"1","1","1"), (2,"1|2","1/2","1,2")],
        ),
        "f2c-named-windows": (
            "SELECT id, row_number() OVER ranked, lag(val,1,-1) OVER ranked, ntile(2) OVER ranked, count(*) OVER ranked, sum(val) FILTER (WHERE val>?) OVER running, "
            "sum(val) OVER (ranked ROWS BETWEEN ? PRECEDING AND CURRENT ROW) FROM window_data "
            "WINDOW base AS (PARTITION BY grp), ranked AS (base ORDER BY val,id), "
            "running AS (ranked ROWS BETWEEN ? PRECEDING AND CURRENT ROW) ORDER BY id",
            [10,1,1], [(1,1,-1,1,1,None,10), (2,2,10,1,2,None,20), (3,3,10,2,3,20,30),
                       (4,1,-1,1,1,None,None), (5,2,None,2,2,None,5)],
        ),
        "f2c-named-window-missing": ('SELECT row_number() OVER "missing"', [], {"error": 'no such window: "missing"'}),
        "f2c-named-window-override": ('SELECT row_number() OVER "ranked" WINDOW "base" AS (PARTITION BY 1), "ranked" AS ("base" PARTITION BY 2)', [], {"error": 'cannot override PARTITION clause of window: "base"'}),
        "f2c-window-frames": (
            "SELECT id, sum(val) OVER (PARTITION BY grp ORDER BY val,id ROWS BETWEEN ? PRECEDING AND ? FOLLOWING), "
            "sum(val) OVER (PARTITION BY grp ORDER BY val RANGE BETWEEN ? PRECEDING AND CURRENT ROW), "
            "sum(val) OVER (PARTITION BY grp ORDER BY val GROUPS BETWEEN CURRENT ROW AND CURRENT ROW EXCLUDE CURRENT ROW) "
            "FROM window_data ORDER BY id",
            [1,1,5], [(1,20,20,10), (2,40,20,10), (3,30,20,None), (4,5,None,None), (5,5,5,None)],
        ),
        "f2c-frame-exclusions": (
            "SELECT id, count(*) OVER (PARTITION BY grp ORDER BY val ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING EXCLUDE NO OTHERS), "
            "count(*) OVER (PARTITION BY grp ORDER BY val ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING EXCLUDE CURRENT ROW), "
            "count(*) OVER (PARTITION BY grp ORDER BY val ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING EXCLUDE GROUP), "
            "count(*) OVER (PARTITION BY grp ORDER BY val ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING EXCLUDE TIES) FROM window_data ORDER BY id",
            [], [(1,3,2,1,2), (2,3,2,1,2), (3,3,2,2,3), (4,2,1,1,2), (5,2,1,1,2)],
        ),
        "f2c-frame-invalid-offset": ("SELECT count(*) OVER (ORDER BY val ROWS -1 PRECEDING) FROM window_data", [], {"error": "frame starting offset must be a non-negative integer"}),
        "f2c-window-values": (
            "SELECT id, lag(val,?,?) OVER (PARTITION BY grp ORDER BY val,id), "
            "lead(val,1,-1) OVER (PARTITION BY grp ORDER BY val,id), "
            "first_value(val) OVER (PARTITION BY grp ORDER BY val,id), "
            "last_value(val) OVER (PARTITION BY grp ORDER BY val,id), "
            "nth_value(val,?) OVER (PARTITION BY grp ORDER BY val,id) FROM window_data ORDER BY id",
            [1,-1,2], [(1,-1,10,10,10,None), (2,10,20,10,10,10), (3,10,-1,10,20,10),
                       (4,-1,5,None,None,None), (5,None,-1,None,5,5)],
        ),
        "f2c-nth-invalid": ("SELECT nth_value(val,0) OVER () FROM window_data", [], {"error": "second argument to nth_value must be a positive integer"}),
        "f2c-window-offset-arities": (
            "SELECT id, lag(val) OVER (PARTITION BY grp ORDER BY val,id), lag(val,1) OVER (PARTITION BY grp ORDER BY val,id), "
            "lead(val) OVER (PARTITION BY grp ORDER BY val,id), lead(val,1) OVER (PARTITION BY grp ORDER BY val,id) FROM window_data ORDER BY id",
            [], [(1,None,None,10,10), (2,10,10,20,20), (3,10,10,None,None),
                 (4,None,None,5,5), (5,None,None,None,None)],
        ),
        "f2c-inline-windows": (
            "SELECT id, row_number() OVER (PARTITION BY grp ORDER BY val,id), "
            "rank() OVER (PARTITION BY grp ORDER BY val), dense_rank() OVER (PARTITION BY grp ORDER BY val), "
            "percent_rank() OVER (PARTITION BY grp ORDER BY val), cume_dist() OVER (PARTITION BY grp ORDER BY val), "
            "ntile(?) OVER (PARTITION BY grp ORDER BY val,id), "
            "sum(val) OVER (PARTITION BY grp ORDER BY val,id), "
            "sum(val) FILTER (WHERE val>?) OVER (PARTITION BY grp ORDER BY val,id) FROM window_data ORDER BY id",
            [2,10], [(1,1,1,1,0.0,2/3,1,10,None), (2,2,1,1,0.0,2/3,1,20,None), (3,3,3,2,1.0,1.0,2,40,20),
                     (4,1,1,1,0.0,0.5,1,None,None), (5,2,2,2,1.0,1.0,2,5,None)],
        ),
        "f2c-ntile-invalid": ("SELECT ntile(0) OVER () FROM window_data", [], {"error": "argument of ntile must be a positive integer"}),
        "f2c-aggregate-filter": (
            "SELECT count(*) FILTER (WHERE category=?), sum(size) FILTER (WHERE category=?), "
            "count(DISTINCT owner_id) FILTER (WHERE category=?), sum(size) FILTER (WHERE 0), count(*) FILTER (WHERE NULL) FROM documents",
            ["work", "work", "work"], [(4, 135, 2, None, 0)],
        ),
        "f2c-aggregate-filter-signatures": (
            "SELECT count(size) FILTER (WHERE category='work'), sum(size) FILTER (WHERE category='work'), "
            "total(size) FILTER (WHERE category='work'), avg(size) FILTER (WHERE category='work'), "
            "min(size) FILTER (WHERE category='work'), max(size) FILTER (WHERE category='work') FROM documents",
            [], [(4, 135, 135.0, 33.75, 5, 80)],
        ),
        "f2b-with-compound-main": ("WITH x(n) AS (VALUES (?)) SELECT n FROM x UNION ALL SELECT ? ORDER BY 1 DESC", [1, 2], [(2,), (1,)]),
        "f2b-with-values-main": ("WITH x(n) AS (VALUES (?)) VALUES (?)", [1, 2], [(2,)]),
        "f2b-nested-with-scalar": ("SELECT ?, (WITH x(n) AS (VALUES (?)) SELECT n FROM x)", [9, 7], [(9, 7)]),
        "f2b-nested-with-from": ("SELECT q.n FROM (WITH x(n) AS (VALUES (?)) SELECT n FROM x) AS q", [7], [(7,)]),
        "f2b-query-compound-in": ("SELECT ? IN (SELECT ? UNION SELECT ?), EXISTS (VALUES (1)), (?,?) IN (VALUES (?,?))", [2, 1, 2, 1, 2, 1, 2], [(1, 1, 1)]),
        "f2b-query-compound-scalar": ("SELECT (SELECT ? UNION ALL SELECT ?)", [7, 8], [(7,)]),
        "f2b-query-compound-from": ("SELECT q.n FROM (SELECT ? AS n UNION ALL SELECT ?) AS q ORDER BY q.n", [1, 2], [(1,), (2,)]),
        "f2b-query-compound-join": ("SELECT q.n FROM (SELECT 0) AS t CROSS JOIN (SELECT ? AS n UNION ALL SELECT ?) AS q ORDER BY q.n", [1, 2], [(1,), (2,)]),
        "f2b-recursive-cte": (
            "WITH RECURSIVE cnt(n) AS (SELECT ? UNION ALL SELECT n+1 FROM cnt WHERE n<?) SELECT n FROM cnt ORDER BY n",
            [1, 5], [(1,), (2,), (3,), (4,), (5,)],
        ),
        "f2b-cte-materialization": (
            "WITH numbers(n) AS MATERIALIZED (VALUES (?),(?)), filtered AS NOT MATERIALIZED "
            "(SELECT n FROM numbers WHERE n>?) SELECT n FROM filtered ORDER BY n", [1, 2, 1], [(2,)],
        ),
        "f2b-compound-values-first": ("VALUES(?),(?) UNION ALL SELECT ? ORDER BY 1 DESC LIMIT ?", [1, 2, 3, 2], [(3,), (2,)]),
        "f2b-compound-values-last": ("SELECT ? UNION ALL VALUES(?),(?)", [1, 2, 3], [(1,), (2,), (3,)]),
        "f2b-values-join": (
            "SELECT a.n, v.column1 FROM sort_numbers AS a LEFT JOIN (VALUES (?),(?)) AS v ON a.n=v.column1 ORDER BY a.n",
            [2, 3], [(1, None), (2, 2)],
        ),
        "f2b-values-from": (
            "SELECT ?, v.column1, v.column2 FROM (VALUES (?,?),(?,?)) AS v ORDER BY v.column1",
            [9, 1, "x", 2, "y"], [(9, 1, "x"), (9, 2, "y")],
        ),
        "f2b-values": ("VALUES (?,?),(?,?)", [1, "x", 2, "y"], [(1, "x"), (2, "y")]),
        "f2b-values-null": ("VALUES (NULL),(1)", [], [(None,), (1,)]),
        "f2b-compound-order-limit": ("SELECT ? UNION ALL SELECT ? ORDER BY 1 DESC LIMIT ? OFFSET ?", [1, 2, 1, 0], [(2,)]),
        "f2b-compound-invalid-order": ("SELECT 1 UNION ALL SELECT 2 ORDER BY 1+1", [], {"error": "does not match any column in the result set"}),
        "f2b-union": ("SELECT ? UNION SELECT ?", [1, 1], [(1,)]),
        "f2b-union-all": ("SELECT ? UNION ALL SELECT ?", [1, 1], [(1,), (1,)]),
        "f2b-intersect": ("SELECT ? INTERSECT SELECT ?", [1, 1], [(1,)]),
        "f2b-except": ("SELECT ? EXCEPT SELECT ?", [1, 2], [(1,)]),
        "f2b-compound-order": ("SELECT 1 UNION SELECT 2 EXCEPT SELECT 1", [], [(2,)]),
        "f2b-compound-null": ("SELECT NULL UNION SELECT NULL", [], [(None,)]),
        "f2b-compound-wrong-width": ("SELECT 1 UNION SELECT 1,2", [], {"error": "do not have the same number of result columns"}),
        "f2b-derived-join": (
            "SELECT ?, a.n, q.n FROM sort_numbers AS a LEFT JOIN (SELECT ? AS n) AS q ON a.n=q.n ORDER BY a.n",
            [9, 2], [(9, 1, None), (9, 2, 2)],
        ),
        "f2a-registered-scalar": ('SELECT "fixture""sum"(?,?), "fixture""sum"(NULL,3)', [2, 3], [(5, None)]),
        "f2a-registered-missing": ('SELECT "fixture_missing"()', [], {"error": "no such function: fixture_missing"}),
        "f2b-derived-source": (
            "SELECT ?, q.n FROM (SELECT ? AS n) AS q WHERE q.n > ?", [3, 7, 5], [(3, 7)],
        ),
        "f2b-row-in-subquery": (
            "SELECT (?,?) IN (SELECT ?,?), (1,NULL) IN (SELECT 1,2), "
            "(1,2) NOT IN (SELECT 1,3), (NULL,2) NOT IN (SELECT 1,2 WHERE 0)",
            [1, 2, 1, 2], [(1, None, 1, 1)],
        ),
        "f2b-row-in-wrong-width": ("SELECT (1,2) IN (SELECT 1)", [], {"error": "sub-select returns 1 columns"}),
        "f2b-row-in-wildcard": ("SELECT (1,2) IN (SELECT * FROM expression_data WHERE x=1)", [], [(1,)]),
        "f2b-in-subquery": (
            "SELECT ? IN (SELECT n FROM sort_numbers), ? NOT IN (SELECT n FROM sort_numbers), "
            "NULL IN (SELECT n FROM sort_numbers), 3 NOT IN (SELECT a FROM typed), "
            "NULL NOT IN (SELECT 1 WHERE 0)", [2, 3], [(1, 1, None, None, 1)],
        ),
        "f2b-in-wrong-width": ("SELECT 1 IN (SELECT 1,2)", [], {"error": "sub-select returns 2 columns"}),
        "f2b-scalar-subquery": (
            "SELECT ?, (SELECT ? WHERE ?=?), ?, (SELECT 42 WHERE 0), NOT EXISTS (SELECT 1 WHERE 0)",
            [3, 7, 1, 1, 9], [(3, 7, 9, None, 1)],
        ),
        "f2b-scalar-wrong-width": ("SELECT (SELECT 1,2)", [], {"error": "sub-select returns 2 columns"}),
        "f2b-correlated-exists": (
            "SELECT o.name, EXISTS (SELECT 1 FROM documents AS d WHERE d.owner_id=o.id AND d.size>?) "
            "FROM owners AS o ORDER BY o.id", [100], [("Ada", 0), ("Lin", 0), ("OneDoc", 1)],
        ),
        "f2b-correlated-scalar": (
            "SELECT o.name, (SELECT max(d.size) FROM documents AS d WHERE d.owner_id=o.id) "
            "FROM owners AS o ORDER BY o.id", [], [("Ada", 50), ("Lin", 100), ("OneDoc", 200)],
        ),
        "f2b-left-outer": (
            "SELECT l.n, r.n FROM sort_numbers AS l LEFT OUTER JOIN join_numbers AS r ON l.n=r.n ORDER BY l.n",
            [], [(1, None), (2, 2)],
        ),
        "f2b-natural-inner": (
            "SELECT n FROM sort_numbers NATURAL JOIN join_numbers ORDER BY n", [], [(2,)],
        ),
        "f2b-natural-left": (
            "SELECT n FROM sort_numbers NATURAL LEFT JOIN join_numbers ORDER BY n", [], [(1,), (2,)],
        ),
        "f2b-natural-right": (
            "SELECT n FROM sort_numbers NATURAL RIGHT JOIN join_numbers ORDER BY n", [], [(2,), (3,)],
        ),
        "f2b-right-join": (
            "SELECT l.n, r.n FROM sort_numbers AS l RIGHT OUTER JOIN join_numbers AS r ON l.n=r.n ORDER BY r.n",
            [], [(2, 2), (None, 3)],
        ),
        "f2b-full-using": (
            "SELECT n FROM sort_numbers FULL JOIN join_numbers USING(n) ORDER BY n",
            [], [(1,), (2,), (3,)],
        ),
        "f2b-natural-full": (
            "SELECT n FROM sort_numbers NATURAL FULL JOIN join_numbers ORDER BY n",
            [], [(1,), (2,), (3,)],
        ),
        "f2b-comma-from": (
            "SELECT l.n, r.n FROM sort_numbers l, join_numbers r WHERE l.n<r.n ORDER BY l.n, r.n",
            [], [(1, 2), (1, 3), (2, 3)],
        ),
        "f2b-comma-left-join": (
            "SELECT l.n, r.n, x.n FROM sort_numbers l, join_numbers r LEFT JOIN join_numbers x ON x.n=l.n ORDER BY l.n, r.n",
            [], [(1, 2, None), (1, 3, None), (2, 2, 2), (2, 3, 2)],
        ),
        "f2b-comma-right-join": (
            "SELECT l.n, r.n, x.n FROM sort_numbers l, join_numbers r RIGHT JOIN join_numbers x ON x.n=l.n ORDER BY x.n, r.n",
            [], [(2, 2, 2), (2, 3, 2), (None, None, 3)],
        ),
        "f2b-group-left-join": (
            "SELECT * FROM sort_numbers l LEFT JOIN (join_numbers r JOIN sort_numbers x ON x.n=r.n) ON r.n=l.n ORDER BY l.n",
            [], [(1, None, None), (2, 2, 2)],
        ),
        "f2b-group-comma": (
            "SELECT l.n, r.n, v.m FROM sort_numbers l LEFT JOIN ((SELECT ? AS m) v, join_numbers r) ON r.n=l.n ORDER BY l.n",
            [9], [(1, None, None), (2, 2, 9)],
        ),
        "f2b-group-nested": (
            "SELECT * FROM sort_numbers l FULL JOIN (join_numbers r RIGHT JOIN "
            "(sort_numbers x NATURAL JOIN sort_numbers y) USING (n)) USING (n) ORDER BY 1",
            [], [(1,), (2,)],
        ),
        "f2b-comma-derived": (
            "SELECT t.n, q.m FROM sort_numbers t, (SELECT ? AS m) q WHERE t.n=?", [9, 2], [(2, 9)],
        ),
        "f2b-comma-json-each": (
            "SELECT t.n, j.value FROM sort_numbers t, json_each(json_array(t.n, t.n+?)) j ORDER BY t.n, j.key",
            [10], [(1, 1), (1, 11), (2, 2), (2, 12)],
        ),
        "f2b-indexed-by": (
            "SELECT e.x FROM expression_data AS e INDEXED BY expression_xy WHERE e.x+e.y=? ORDER BY e.x",
            [3], [(1,), (2,)],
        ),
        "f2b-not-indexed": (
            "SELECT x FROM expression_data NOT INDEXED WHERE x+y=? ORDER BY x",
            [3], [(1,), (2,)],
        ),
        "f2b-missing-index": (
            "SELECT x FROM expression_data INDEXED BY missing_index", [], {"error": "no such index: missing_index"},
        ),
        "f2a-row-between": (
            "SELECT (?, ?) BETWEEN (?, ?) AND (?, ?), (1,NULL) BETWEEN (1,1) AND (1,3), "
            "(1,2) NOT BETWEEN (1,3) AND (1,4), (1,NULL) IS DISTINCT FROM (1,NULL), "
            "(1,NULL) IS NOT DISTINCT FROM (1,NULL)",
            [1, 2, 1, 1, 1, 3], [(1, None, 1, 0, 1)],
        ),
        "f2a-row-membership": (
            "SELECT (?, ?) IN ((?, ?), (?, ?)), (1,NULL) IN ((1,2)), (1,2) NOT IN ()",
            [1, 2, 1, 2, 3, 4], [(1, None, 1)],
        ),
        "f2a-row-comparisons": (
            "SELECT (?, ?) < (?, ?), (1,NULL)=(1,NULL), (1,NULL) IS (1,NULL), (2,1)>(1,9)",
            [1, 2, 1, 3], [(1, None, 1, 1)],
        ),
        "f2a-match-table": ("SELECT body FROM docs_fts WHERE docs_fts MATCH ?", ["apple"], [("red apple",)]),
        "f2a-match-column": ("SELECT body FROM docs_fts WHERE body MATCH ?", ["apple"], [("red apple",)]),
        "f2a-not-match-fts": (
            "SELECT body FROM docs_fts WHERE docs_fts NOT MATCH ?", ["apple"],
            {"error": "unable to use function MATCH in the requested context"},
        ),
        "f2a-match-invalid-context": (
            "SELECT ? MATCH ?", ["abc", "abc"],
            {"error": "unable to use function MATCH in the requested context"},
        ),
        "f2a-regexp": (
            "SELECT ? REGEXP ?, ? NOT REGEXP ?, NULL REGEXP ?",
            ["abc", "^a", "xyz", "^a", "^a"], [(1, 1, None)],
        ),
        "f2a-likelihood": (
            "SELECT likelihood(?,0.25), likely(NULL), unlikely(3)", [7], [(7, None, 3)],
        ),
        "f2a-date-time": (
            "SELECT date(?), time('2024-01-02 03:04:05'), datetime('2024-01-02 03:04:05'), "
            "julianday('2000-01-01'), unixepoch('1970-01-01'), strftime('%Y-%m-%d','2024-01-02'), "
            "timediff('2024-01-02','2024-01-01'), strftime()",
            ["2024-01-02 03:04:05"], [("2024-01-02", "03:04:05", "2024-01-02 03:04:05", 2451544.5, 0, "2024-01-02", "+0000-00-01 00:00:00.000", None)],
        ),
        "f2a-sqlite-utilities": (
            "SELECT typeof(random()), length(randomblob(?)), hex(zeroblob(2)), "
            "typeof(changes()), typeof(total_changes()), typeof(last_insert_rowid()), "
            "typeof(sqlite_version()), typeof(sqlite_source_id()), sqlite_compileoption_get(-1), sqlite_compileoption_used(NULL)",
            [4], [("integer", 4, "0000", "integer", "integer", "integer", "text", "text", None, None)],
        ),
        "f2a-numeric-conditional": (
            "SELECT round(?,2), sign(-5), sign('not-a-number'), iif(0,'first',1,?,'fallback'), "
            "if(0,'unused'), iif(1,7,abs(-9223372036854775808))",
            [2.345, "second"], [(2.35, -1, None, "second", None, 7)],
        ),
        "f2a-variadic-text": (
            "SELECT char(65,128512), char(), format('%s-%d',?,7), format(), "
            "concat('a',NULL,'b'), concat_ws('-', 'a',NULL,'b')",
            ["x"], [("A\U0001f600", "", "x-7", None, "ab", "a-b")],
        ),
        "f2a-text-functions": (
            "SELECT instr('abca','bc'), replace('a-b-a','-','/'), trim('..ab..','.'), "
            "ltrim('..ab..','.'), rtrim('..ab..','.'), unicode(?), unhex(?, ' '), unhex('GG'), quote('O''Reilly')",
            ["\u00e9", "41 42"], [(2, "a/b/a", "ab", "ab..", "..ab", 233, b"AB", None, "'O''Reilly'")],
        ),
        "f2a-scalar-functions": (
            "SELECT ifnull(NULL, ?), substr('abcdef', 2, 3), substr('abcdef', -2), octet_length(?), octet_length(NULL)",
            ["fallback", "\u00e9"], [("fallback", "bcd", "ef", 2, None)],
        ),
        "f2a-json-malformed": (
            "SELECT ? ->> ?", ["{", "a"], {"error": "malformed JSON"},
        ),
        "f2a-json-operators": (
            "SELECT ? -> ?, ? ->> ?, ? ->> ?, ? -> ?, ? -> ?",
            ['{"a":"x","n":null}', "a", '{"a":"x","n":null}', "a",
             '{"a":"x","n":null}', "n", '{"a":"x","n":null}', "missing",
             '{"a":"x","n":null}', "n"],
            [('"x"', "x", None, None, "null")],
        ),
        "f2a-cast": (
            "SELECT CAST(? AS INTEGER), CAST(? AS REAL), typeof(CAST(1 AS TEXT)), "
            "hex(CAST('abc' AS BLOB)), CAST('123' AS NUMERIC), CAST(NULL AS INTEGER), CAST('abc' AS INTEGER)",
            ["12.9", "7"], [(12, 7.0, "text", "616263", 123, None, 0)],
        ),
        "f2a-case": (
            "SELECT CASE ? WHEN ? THEN ? WHEN ? THEN ? ELSE ? END, "
            "CASE WHEN NULL THEN 10 WHEN 1 THEN 20 ELSE 30 END, "
            "CASE WHEN 1 THEN 7 ELSE abs(-9223372036854775808) END, CASE WHEN 0 THEN 4 END",
            [2, 1, "first", 2, "second", "fallback"], [("second", 20, 7, None)],
        ),
        "f2a-keywords": (
            "SELECT TRUE, FALSE, typeof(CURRENT_DATE), typeof(CURRENT_TIME), typeof(CURRENT_TIMESTAMP)",
            [], [(1, 0, "text", "text", "text")],
        ),
        "f2a-keyword-shadowing": (
            "SELECT TRUE, FALSE FROM keyword_shadow", [], [(7, 9)],
        ),
        "f2a-glob": (
            "SELECT ? GLOB ?, 'ABC' GLOB 'a*', 'abc' NOT GLOB 'a?c', NULL GLOB '*'",
            ["abc", "a*"], [(1, 0, 0, None)],
        ),
        "f2a-like-invalid-escape": (
            "SELECT ? LIKE ? ESCAPE ?", ["abc", "a%", "!!"],
            {"error": "ESCAPE expression must be a single character"},
        ),
        "f2a-like": (
            "SELECT ? LIKE ? ESCAPE ?, 'abc' NOT LIKE 'a%', NULL LIKE 'x%', 'ABC' LIKE 'abc'",
            ["a_b", "a!_b", "!"], [(1, 0, None, 1)],
        ),
        "f2a-distinct-comparisons": (
            "SELECT NULL IS DISTINCT FROM NULL, NULL IS NOT DISTINCT FROM NULL, "
            "NULL IS DISTINCT FROM 1, 1 IS NOT DISTINCT FROM 1, ? IS DISTINCT FROM 1",
            ["1"], [(0, 1, 1, 1, 1)],
        ),
        "f2a-bitwise": ("SELECT ? & ?, 6 | 3, 1 << 3, -8 >> 2, 8 << -1, NULL & 1", [6, 3], [(2, 7, 8, -2, 4, None)]),
        "scalar-functions": (
            "SELECT length('abc'), lower('ABC'), upper('abc'), abs(-7), "
            "coalesce(NULL, 4, 5), nullif(4,4), typeof(4), min(3,2), max(3,2)",
            [], [(3, "abc", "ABC", 7, 4, None, "integer", 2, 3)],
        ),
        "aggregate-functions": (
            "SELECT count(*), count(DISTINCT a), sum(a), total(a), avg(a), min(a), max(a) FROM typed",
            [], [(3, 2, 3, 3.0, 1.5, 1, 2)],
        ),
        "comparison-null-logic": (
            "SELECT 2=2, 2<>3, 2<3, 3<=3, 3>2, 3>=3, NULL IS NULL, NULL IS NOT NULL, "
            "NULL IS NOT NULL, NOT NULL, NULL AND 0, NULL OR 1",
            [], [(1, 1, 1, 1, 1, 1, 1, 0, 0, None, 0, 1)],
        ),
        "arithmetic-concatenation": (
            "SELECT 7+3, 7-3, 7*3, 7/3, 7%3, +7, -7, 'a'||'b'",
            [], [(10, 4, 21, 2, 1, 7, -7, "ab")],
        ),
        "bitwise-not": ("SELECT ~0, ~(-1), ~NULL", [], [(-1, 0, None)]),
        "cross-join": ("SELECT count(*) FROM sort_numbers CROSS JOIN typed", [], [(6,)]),
        "inner-using": ("SELECT count(*) FROM sort_numbers s INNER JOIN sort_numbers r USING(n)", [], [(2,)]),
        "left-using": ("SELECT count(*), count(r.n) FROM sort_numbers s LEFT JOIN join_numbers r USING(n)", [], [(2, 1)]),
        "null-membership": (
            "SELECT NULL=NULL, NULL IS NULL, 5 IN(NULL), 5 NOT IN(NULL), NULL IN(), NULL NOT IN()",
            [], [(None, 1, None, None, 0, 1)],
        ),
        "grouping": (
            "SELECT 9-(4-1), (9-4)-1, (1+2)*3, 1+(2*3)", [], [(6, 4, 9, 7)],
        ),
        "affinity": (
            "SELECT a=?, +a=? FROM typed WHERE a IS NOT NULL ORDER BY a",
            ["1", "1"], [(1, 0), (0, 0)],
        ),
        "ordinal-order": ("SELECT n FROM sort_numbers ORDER BY 1", [], [(1,), (2,)]),
        "parameter-order": (
            "SELECT n FROM sort_numbers ORDER BY ?, rowid", [1], [(2,), (1,)],
        ),
        "collation-order": (
            "SELECT ('a' COLLATE NOCASE)=('A' COLLATE BINARY), "
            "('A' COLLATE BINARY)=('a' COLLATE NOCASE)", [], [(1, 0)],
        ),
        "unicode-text": (
            "SELECT ?=?, hex(?), hex(?)", ["\u00e9", "e\u0301", "\u00e9", "e\u0301"],
            [(0, "C3A9", "65CC81")],
        ),
        "unicode-identifiers": (
            'SELECT "e\u0301", "\u00e9", "quote""column" FROM "odd.table"',
            [], [(10, 20, "rock'n'roll\\folder")],
        ),
        "qualified-quoted-names": (
            'SELECT o."quote""column" AS "alias"";--", o."semi;--", '
            "'rock''n''roll\\folder' FROM main.\"odd.table\" AS o",
            [], [("rock'n'roll\\folder", "safe", "rock'n'roll\\folder")],
        ),
        "qualified-wildcard": (
            "SELECT q.* FROM sort_numbers AS q ORDER BY q.n", [], [(1,), (2,)],
        ),
        "nul-bindings": (
            "SELECT hex(?), hex(?)", ["a\0b", b"a\0b"], [("610062", "610062")],
        ),
        "mixed-bindings": (
            "SELECT ?, ?, ?, ?, ?, ?, ?",
            [secret, -(2**63), 2**63 - 1, 1.25, secret, None, b"\x00\xff\x27\x22"],
            [(secret, -(2**63), 2**63 - 1, 1.25, secret, None, b"\x00\xff\x27\x22")],
        ),
        "index-canonical": (
            "SELECT x FROM expression_data WHERE x+y=? ORDER BY x", [3], [(1,), (2,)],
        ),
        "index-reversed": (
            "SELECT x FROM expression_data WHERE y+x=? ORDER BY x", [3], [(1,), (2,)],
        ),
        "join-group-having-limit": (
            "SELECT o.name AS owner, count(*) AS documents, sum(d.size) AS total_size "
            "FROM documents AS d INNER JOIN owners AS o ON d.owner_id=o.id "
            "WHERE d.size>? AND d.category IN (?, ?) GROUP BY o.name "
            "HAVING count(*)>=? ORDER BY total_size DESC, owner ASC LIMIT ? OFFSET ?",
            [10, "work", "personal", 2, 2, 0], [("Lin", 2, 110), ("Ada", 2, 70)],
        ),
        "nulls-last": ("SELECT a FROM typed ORDER BY a ASC NULLS LAST", [], [(1,), (2,), (None,)]),
        "duplicate-output-alias": ("SELECT 1 AS same, 2 AS same", [], [(1, 2)]),
        "empty-blob": ("SELECT typeof(X''), length(X''), hex(?)", [b""], [("blob", 0, "")]),
        "duckdb-null-sorting": ("SELECT a FROM typed ORDER BY a DESC", [], [(2,), (1,), (None,)]),
        "duckdb-real-literal": ("SELECT 0.1+0.2, 1e20, -0.00000025", [], [(0.1 + 0.2, 1e20, -2.5e-7)]),
        "duckdb-real-division": (
            "SELECT 1.0*x/y, 1.0*x/(x-1), ?/? FROM expression_data ORDER BY x", [7, 2.0],
            [(0.5, None, 3.5), (2.0, 2.0, 3.5), (0.75, 1.5, 3.5)],
        ),
        "duckdb-intersect-first": (
            "SELECT 2 AS n INTERSECT SELECT n FROM sort_numbers UNION SELECT n FROM join_numbers EXCEPT SELECT 9 ORDER BY 1",
            [], [(2,), (3,)],
        ),
        "duckdb-real-binding": ("SELECT n FROM sort_numbers WHERE n>?", [1.5], [(2,)]),
        "duckdb-bits": ("SELECT x&?, x|4, ~x FROM expression_data ORDER BY x", [1], [(1, 5, -2), (0, 6, -3), (1, 7, -4)]),
        "duckdb-aggregates": (
            "SELECT category, count(*), count(DISTINCT owner_id), sum(size), avg(size), min(title), max(size) "
            "FROM documents GROUP BY category ORDER BY category", [],
            [(None, 1, 1, 100, 100.0, "e", 100), ("personal", 2, 2, 250, 125.0, "b", 200), ("work", 4, 2, 135, 33.75, "a", 80)],
        ),
        "duckdb-aggregates-empty": (
            "SELECT count(*), sum(size), avg(size), max(size) FROM documents WHERE size>?", [999], [(0, None, None, None)],
        ),
        "duckdb-scalar-functions": (
            "SELECT length(?), abs(?), coalesce(NULL,n,0), nullif(n,2), ?||n||? FROM sort_numbers ORDER BY n",
            ["e\u0301\U0001F44B", -7, "a", "\u00E9"], [(3, 7, 1, 1, "a1\u00E9"), (3, 7, 2, None, "a2\u00E9")],
        ),
        "duckdb-text-sorting": ("SELECT name FROM owners WHERE name<? ORDER BY name DESC", ["b"], [("OneDoc",), ("Lin",), ("Ada",)]),
        "duckdb-values-source": ("SELECT * FROM (VALUES (?,?),(NULL,?)) AS v", [1, "a", "b"], [(1, "a"), (None, "b")]),
        "duckdb-condition-as-number": ("SELECT sum(n>1) FROM sort_numbers", [], [(1,)]),
        "duckdb-like": (
            "SELECT column1, column1 LIKE ?, column1 LIKE ?, column1 LIKE 'a!%B%' ESCAPE '!', column1 NOT LIKE '%s%' FROM (VALUES (?),(?),(?),(?),(?),(NULL)) AS v",
            ["S%", "%\u00c9_", "Swift", "\u00c9\u00e9", "A%b", " aB ", ""],
            [('Swift', 1, 0, 0, 0), ('\xc9\xe9', 0, 1, 0, 1), ('A%b', 0, 0, 1, 1), (' aB ', 0, 0, 0, 1), ('', 0, 0, 0, 1), (None, None, None, None, None)],
        ),
        "duckdb-text-functions": (
            "SELECT lower(column1), upper(column1), trim(column1), ltrim(column1), rtrim(column1,?), unicode(column1), octet_length(column1), instr(column1,?), replace(column1,?,?), substr(column1,-2), substr(column1,2,1) FROM (VALUES (?),(?),(?),(?),(?),(NULL)) AS v",
            ["eB ", "b", "a", "-", "Swift", "\u00c9\u00e9", "A%b", " aB ", ""],
            [('swift', 'SWIFT', 'Swift', 'Swift', 'Swift', 83, 5, 0, 'Swift', 'ft', 'w'), ('\xc9\xe9', '\xc9\xe9', '\xc9\xe9', '\xc9\xe9', '\xc9\xe9', 201, 4, 0, '\xc9\xe9', '\xc9\xe9', '\xe9'), ('a%b', 'A%B', 'A%b', 'A%b', 'A%b', 65, 3, 3, 'A%b', '%b', '%'), (' ab ', ' AB ', 'aB', 'aB ', ' a', 32, 4, 0, ' -B ', 'B ', 'a'), ('', '', '', '', '', None, 0, 0, '', '', ''), (None, None, None, None, None, None, None, None, None, None, None)],
        ),
        "duckdb-concat": (
            "SELECT concat(n,NULL,?), concat_ws(?,n,NULL,?) FROM sort_numbers ORDER BY n",
            ["x", "-", "x"],
            [('1x', '1-x'), ('2x', '2-x')],
        ),
        "duckdb-cast": (
            "SELECT CAST(column1 AS REAL)/4, CAST(column1 AS TEXT), CAST(column1*0.75 AS INTEGER) FROM (VALUES (?),(?),(?),(?),(?),(NULL)) AS v",
            [5, -7, 0, 1, 9007199254740993],
            [(1.25, '5', 3), (-1.75, '-7', -5), (0.0, '0', 0), (0.25, '1', 0), (2251799813685248.0, '9007199254740993', 6755399441055744), (None, None, None)],
        ),
        "duckdb-integers": (
            "SELECT column1%3, column1%0, -7%?, column1>>40, 1<<40, column1 IS NULL, column1 IS NOT 5 FROM (VALUES (?),(?),(?),(?),(?),(NULL)) AS v",
            [3, 5, -7, 0, 1, 9007199254740993],
            [(2, None, -1, 0, 1099511627776, 0, 0), (-1, None, -1, -1, 1099511627776, 0, 1), (0, None, -1, 0, 1099511627776, 0, 1), (1, None, -1, 0, 1099511627776, 0, 1), (0, None, -1, 8192, 1099511627776, 0, 1), (None, None, -1, None, 1099511627776, 1, 1)],
        ),
        "duckdb-rounding": (
            "SELECT round(column1), round(column1*1.115,2), sign(column1), CASE WHEN column1<0 THEN ? WHEN column1=5 THEN ? ELSE ? END, CASE WHEN column1<0 THEN 1 END FROM (VALUES (?),(?),(?),(?),(?),(NULL)) AS v",
            ["low", "five", "other", 5, -7, 0, 1, 9007199254740993],
            [(5.0, 5.58, 1, 'five', None), (-7.0, -7.8, -1, 'low', 1), (0.0, 0.0, 0, 'other', None), (1.0, 1.11, 1, 'other', None), (9007199254740992.0, 1.0043027169036206e+16, 1, 'other', None), (None, None, None, 'other', None)],
        ),
        "duckdb-dates": (
            "SELECT date(column1), time(column1), datetime(column1), unixepoch(column1), strftime('%Y-%m %j %W',column1), date(column1,'start of month'), datetime(column1,'start of year','-36 hours','+1 day') FROM (VALUES (?),(?),(?),(?),(?),(NULL)) AS v",
            ["2024-01-31", "2024-02-29 23:59", "1999-12-31T23:59:59.999", "1969-12-31 00:00:01", "2024-01-01 12:30:00"],
            [('2024-01-31', '00:00:00', '2024-01-31 00:00:00', 1706659200, '2024-01 031 05', '2024-01-01', '2023-12-31 12:00:00'), ('2024-02-29', '23:59:00', '2024-02-29 23:59:00', 1709251140, '2024-02 060 09', '2024-02-01', '2023-12-31 12:00:00'), ('1999-12-31', '23:59:59', '1999-12-31 23:59:59', 946684799, '1999-12 365 52', '1999-12-01', '1998-12-31 12:00:00'), ('1969-12-31', '00:00:01', '1969-12-31 00:00:01', -86399, '1969-12 365 52', '1969-12-01', '1968-12-31 12:00:00'), ('2024-01-01', '12:30:00', '2024-01-01 12:30:00', 1704112200, '2024-01 001 01', '2024-01-01', '2023-12-31 12:00:00'), (None, None, None, None, None, None, None)],
        ),
        "duckdb-date-groups": (
            "SELECT strftime('%Y-%m',column1) AS month, count(*) FROM (VALUES (?),(?),(?),(?),(?),(NULL)) AS v GROUP BY month ORDER BY 1",
            ["2024-01-31", "2024-02-29 23:59", "1999-12-31T23:59:59.999", "1969-12-31 00:00:01", "2024-01-01 12:30:00"],
            [(None, 1), ('1969-12', 1), ('1999-12', 1), ('2024-01', 2), ('2024-02', 1)],
        ),
        "duckdb-text-aggregates": (
            "SELECT category, group_concat(title ORDER BY title DESC), string_agg(size,'/' ORDER BY size) FROM documents GROUP BY category ORDER BY category",
            [],
            [(None, 'e', '100'), ('personal', 'g,b', '50/200'), ('work', 'f,d,c,a', '5/20/30/80')],
        ),
        "duckdb-math": (
            "SELECT sqrt(column1), ln(column1), log10(column1), acos(column1), pow(column1,0.5), floor(column1/2.0), pi() FROM (VALUES (?),(?),(?),(?),(?),(NULL)) AS v",
            [5, -7, 0, 1, 9007199254740993],
            [(2.23606797749979, 1.6094379124341003, 0.6989700043360189, None, 2.23606797749979, 2.0, 3.141592653589793), (None, None, None, None, None, -4.0, 3.141592653589793), (0.0, None, None, 1.5707963267948966, 0.0, 0.0, 3.141592653589793), (1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 3.141592653589793), (94906265.62425156, 36.7368005696771, 15.954589770191003, None, 94906265.62425156, 4503599627370496.0, 3.141592653589793), (None, None, None, None, None, None, 3.141592653589793)],
        ),
        "duckdb-percentiles": (
            "SELECT category, median(size), percentile(size,25), percentile_cont(size,0.75) FROM documents GROUP BY category ORDER BY category",
            [],
            [(None, 100.0, 100.0, 100.0), ('personal', 125.0, 87.5, 162.5), ('work', 25.0, 16.25, 42.5)],
        ),
        "duckdb-remainder": ("SELECT x%2 FROM expression_data ORDER BY x", [], [(1,), (0,), (1,)]),
        "zero-limit": ("SELECT n FROM sort_numbers LIMIT ?", [0], []),
        "between": ("SELECT ? BETWEEN 1 AND 3, NULL NOT BETWEEN 1 AND 3", [2], [(1, None)]),
    }


def setup(connection):
    connection.executescript('''
        CREATE TABLE typed(a INTEGER);
        CREATE TABLE window_data(grp TEXT, val INTEGER, id INTEGER);
        INSERT INTO window_data VALUES('a',10,1),('a',10,2),('a',20,3),('b',NULL,4),('b',5,5);
        CREATE TABLE keyword_shadow("TRUE" INTEGER, "FALSE" INTEGER);
        INSERT INTO keyword_shadow VALUES(7,9);
        INSERT INTO typed VALUES(2),(1),(NULL);
        CREATE TABLE sort_numbers(n INTEGER);
        INSERT INTO sort_numbers VALUES(2),(1);
        CREATE TABLE join_numbers(n INTEGER);
        INSERT INTO join_numbers VALUES(2),(3);
        CREATE TABLE "odd.table"("é" INTEGER, "é" INTEGER, "quote""column" TEXT, "semi;--" TEXT);
        CREATE TABLE expression_data(x INTEGER, y INTEGER);
        INSERT INTO expression_data VALUES(1,2),(2,1),(3,4);
        CREATE INDEX expression_xy ON expression_data(x+y);
        CREATE TABLE owners(id INTEGER PRIMARY KEY, name TEXT);
        INSERT INTO owners VALUES(1,'Ada'),(2,'Lin'),(3,'OneDoc');
        CREATE TABLE documents(id INTEGER PRIMARY KEY, title TEXT, category TEXT, owner_id INTEGER, size INTEGER);
        INSERT INTO documents VALUES
          (1,'a','work',1,20),(2,'b','personal',1,50),
          (3,'c','work',2,30),(4,'d','work',2,80),
          (5,'e',NULL,2,100),(6,'f','work',1,5),(7,'g','personal',3,200);
    ''')
    connection.execute('INSERT INTO "odd.table" VALUES(10,20,?,?)', ("rock'n'roll\\folder", "safe"))


def decode_binding(binding):
    kind = binding["kind"]
    if kind == "null":
        return None
    if kind == "integer":
        value = int(binding["integer"])
        if not -(2**63) <= value < 2**63:
            raise ValueError("binding outside signed Int64 domain")
        return value
    if kind == "real":
        bits = int(binding["realBits"], 16)
        value = struct.unpack(">d", bits.to_bytes(8, "big"))[0]
        if not math.isfinite(value):
            raise ValueError("non-finite binding outside initial domain")
        return value
    if kind == "text":
        return binding["text"]
    if kind == "blob":
        return bytes(binding["bytes"])
    raise ValueError(f"unknown binding type {kind!r}")


def exact(value):
    """Preserve storage class, text UTF-8 bytes and binary64 bits in comparison."""
    if value is None:
        return ("null",)
    if isinstance(value, bool):
        raise TypeError("Bool is not an admitted SQLite storage class here")
    if isinstance(value, int):
        return ("integer", str(value))
    if isinstance(value, float):
        return ("real", struct.pack(">d", value).hex())
    if isinstance(value, str):
        return ("text", value.encode("utf-8").hex())
    if isinstance(value, bytes):
        return ("blob", value.hex())
    if isinstance(value, (tuple, list)):
        return tuple(exact(child) for child in value)
    raise TypeError(f"unexpected SQLite result type {type(value)}")


def parameter_slots(sql):
    """Inspect ?NNN tokens while skipping SQL string/identifier quoted content."""
    slots, index = [], 0
    while index < len(sql):
        character = sql[index]
        if character in ("'", '"'):
            quote = character
            index += 1
            while index < len(sql):
                if sql[index] == quote:
                    index += 1
                    if index < len(sql) and sql[index] == quote:
                        index += 1
                        continue
                    break
                index += 1
            continue
        if character == "?":
            end = index + 1
            while end < len(sql) and sql[end].isascii() and sql[end].isdigit():
                end += 1
            if end == index + 1:
                raise ValueError("emitter contract requires numbered parameters")
            slots.append(int(sql[index + 1:end]))
            index = end
            continue
        index += 1
    return slots


VECTOR_QUERY = struct.pack("<2f", 1.0, 0.0)
VECTOR_WRONG_DIMENSION = struct.pack("<3f", 1.0, 0.0, 0.0)
FLOAT32_SQRT2 = struct.unpack("<f", struct.pack("<f", math.sqrt(2.0)))[0]
SQLITE_VECTOR_EXTENSION = None


def verify_vector_scan(sql, bindings, expected):
    """Run a SQLite-Vector scan on a disposable connection with the test-only
    extension: absence before loading, prepared columns, rows and errors."""
    if SQLITE_VECTOR_EXTENSION is None:
        raise VectorProviderHold("SQLite-Vector extension not supplied")
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        connection.execute("CREATE TABLE vec_docs(id INTEGER PRIMARY KEY, label TEXT, emb BLOB)")
        connection.execute("CREATE TABLE vec_plain(id INTEGER PRIMARY KEY, emb BLOB)")
        for row in [(1, "a", (1.0, 0.0)), (2, "b", (0.0, 1.0)), (3, "c", (2.0, 0.0)), (4, "d", (1.0, 2.0))]:
            connection.execute("INSERT INTO vec_docs VALUES (?,?,?)", (row[0], row[1], struct.pack("<2f", *row[2])))
        connection.execute("INSERT INTO vec_plain VALUES (1, ?)", (VECTOR_QUERY,))
        try:
            connection.execute(sql, bindings).fetchall()
        except sqlite3.OperationalError as error:
            if "no such table: vector_" not in str(error):
                raise AssertionError("unexpected scan error before provider registration") from error
        else:
            raise AssertionError("vector scan available before provider registration")
        connection.enable_load_extension(True)
        connection.load_extension(str(SQLITE_VECTOR_EXTENSION), entrypoint="sqlite3_vector_init")
        connection.enable_load_extension(False)
        if connection.execute("SELECT vector_version()").fetchone() != ("1.2.0",):
            raise AssertionError("unexpected SQLite-Vector version")
        connection.execute("SELECT vector_init('vec_docs','emb','type=FLOAT32,dimension=2,distance=L2')").fetchall()
        if expected.get("quantize"):
            connection.execute("SELECT vector_quantize('vec_docs','emb')").fetchall()
        try:
            rows = connection.execute(sql, bindings).fetchall()
        except sqlite3.Error as error:
            if "error" not in expected or expected["error"] not in str(error):
                raise AssertionError("unexpected native vector scan error") from error
            return
        if "error" in expected:
            raise AssertionError("expected native vector scan error was not raised")
        if exact(rows) != exact(expected["rows"]):
            raise AssertionError(f"vector scan rows differ: {rows}")
    finally:
        connection.close()


class VectorProviderHold(RuntimeError):
    pass


class EngineOptionHold(RuntimeError):
    pass


def verify_engine_extension(sql, bindings, expected):
    """Run an optional-engine-feature case on a disposable connection. The
    compile option must be present (HOLD otherwise); rows, native errors and,
    for RTree tables, declared columns, range queries and rollback are checked."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        option = expected["option"]
        if connection.execute("SELECT sqlite_compileoption_used(?)", (option,)).fetchone() != (1,):
            raise EngineOptionHold(f"oracle engine lacks SQLITE_{option}")
        connection.execute("CREATE TABLE ext_values(id INTEGER PRIMARY KEY, grp TEXT, v REAL)")
        connection.executemany("INSERT INTO ext_values VALUES (?,?,?)",
                               [(1, "a", 1.0), (2, "a", 2.0), (3, "a", 3.0), (4, "a", 4.0), (5, "b", 10.0), (6, "b", None)])
        connection.execute("CREATE VIRTUAL TABLE ext_existing USING rtree(id, x0, x1)")
        connection.commit()
        if "rtree" in expected:
            verify_rtree(connection, sql, bindings, expected["rtree"])
            return
        try:
            rows = connection.execute(sql, bindings).fetchall()
        except sqlite3.Error as error:
            if "error" not in expected or expected["error"] not in str(error):
                raise AssertionError("unexpected native engine-extension error") from error
            return
        if "error" in expected:
            raise AssertionError("expected native engine-extension error was not raised")
        if exact(rows) != exact(expected["rows"]):
            raise AssertionError(f"engine-extension rows differ: {rows}")
    finally:
        connection.close()


def verify_rtree(connection, sql, bindings, expected):
    def snapshot():
        return connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema ORDER BY name").fetchall()
    before = snapshot()
    name = expected["name"]
    connection.execute("BEGIN")
    try:
        connection.execute(sql, bindings)
    except sqlite3.Error as error:
        if "error" not in expected or expected["error"] not in str(error):
            raise AssertionError("unexpected native CREATE VIRTUAL TABLE error") from error
        if exact(snapshot()) != exact(before):
            raise AssertionError("failed CREATE VIRTUAL TABLE changed schema")
    else:
        if "error" in expected:
            raise AssertionError("expected native CREATE VIRTUAL TABLE error was not raised")
        if expected.get("existing"):
            if exact(snapshot()) != exact(before):
                raise AssertionError("IF NOT EXISTS changed an existing virtual table")
        else:
            columns = [row[1] for row in connection.execute(f'PRAGMA table_info("{name}")')]
            if columns != expected["columns"]:
                raise AssertionError(f"RTree columns differ: {columns}")
            shadow = sorted(row[0][len(name) + 1:] for row in connection.execute(
                "SELECT name FROM sqlite_schema WHERE type='table' AND name GLOB ?", (name + "_*",)))
            if shadow != ["node", "parent", "rowid"]:
                raise AssertionError(f"RTree shadow tables differ: {shadow}")
            placeholders = ",".join("?" * len(columns))
            connection.executemany(f'INSERT INTO "{name}" VALUES ({placeholders})', expected["insert"])
            query, query_bindings, rows = expected["query"]
            if exact(connection.execute(query, query_bindings).fetchall()) != exact(rows):
                raise AssertionError("RTree range query differs")
            if connection.execute(f"SELECT rtreecheck(?)", (name,)).fetchone() != ("ok",):
                raise AssertionError("rtreecheck reported a malformed tree")
    if not connection.in_transaction:
        raise AssertionError("CREATE VIRTUAL TABLE unexpectedly ended transaction")
    connection.rollback()
    if exact(snapshot()) != exact(before):
        raise AssertionError("CREATE VIRTUAL TABLE rollback failed to restore schema")


def verify_fts5_table(sql, bindings, expected):
    """Check FTS5 virtual-table metadata, shadow tables, tokenizer and option
    behavior through MATCH queries, native errors and rollback."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        rows = [(1, "Running café", "well-known path"), (2, "walked home", "a.b known"), (3, "Hello world", "other")]
        connection.execute("CREATE TABLE fts_src(id INTEGER PRIMARY KEY, title TEXT, body TEXT)")
        connection.execute('CREATE TABLE "fts\'src"(id INTEGER PRIMARY KEY, "ti""tle" TEXT, body TEXT)')
        connection.executemany("INSERT INTO fts_src VALUES (?,?,?)", rows)
        connection.executemany('INSERT INTO "fts\'src" VALUES (?,?,?)', rows)
        connection.execute("CREATE VIRTUAL TABLE fts_existing USING fts5(x)")
        connection.commit()
        def snapshot():
            return connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema ORDER BY name").fetchall()
        before = snapshot()
        name = expected["name"]
        connection.execute("BEGIN")
        try:
            connection.execute(sql, bindings)
        except sqlite3.Error as error:
            if "error" not in expected or expected["error"] not in str(error):
                raise AssertionError("unexpected native CREATE VIRTUAL TABLE error") from error
            if exact(snapshot()) != exact(before):
                raise AssertionError("failed CREATE VIRTUAL TABLE changed schema")
        else:
            if "error" in expected:
                raise AssertionError("expected native CREATE VIRTUAL TABLE error was not raised")
            if expected.get("existing"):
                if exact(snapshot()) != exact(before):
                    raise AssertionError("IF NOT EXISTS changed an existing virtual table")
            else:
                entry = connection.execute("SELECT sql FROM sqlite_schema WHERE type='table' AND name=?", (name,)).fetchone()
                if entry is None or not entry[0].upper().startswith("CREATE VIRTUAL TABLE"):
                    raise AssertionError("virtual table metadata missing")
                if "lazyError" in expected:
                    query, message = expected["lazyError"]
                    try:
                        connection.execute(query).fetchall()
                    except sqlite3.Error as error:
                        if message not in str(error):
                            raise AssertionError("unexpected lazy FTS5 error") from error
                    else:
                        raise AssertionError("expected lazy FTS5 error was not raised")
                else:
                    shadow = sorted(row[0][len(name) + 1:] for row in connection.execute(
                        "SELECT name FROM sqlite_schema WHERE type='table' AND name GLOB ?", (name + "_*",)))
                    if shadow != expected["shadow"]:
                        raise AssertionError(f"FTS5 shadow tables differ: {shadow}")
                    connection.execute(expected["populate"])
                    def matches(query):
                        return sorted(row[0] for row in connection.execute(f'SELECT rowid FROM "{name}" WHERE "{name}" MATCH ?', (query,)))
                    for query, rowids in expected["queries"]:
                        if matches(query) != rowids:
                            raise AssertionError(f"FTS5 MATCH result differs for {query!r}")
                    if "content" in expected:
                        query, result = expected["content"]
                        if connection.execute(query).fetchall() != result:
                            raise AssertionError("FTS5 content mode result differs")
                    if "queryError" in expected:
                        query, message = expected["queryError"]
                        try:
                            matches(query)
                        except sqlite3.Error as error:
                            if message not in str(error):
                                raise AssertionError("unexpected FTS5 query error") from error
                        else:
                            raise AssertionError("expected FTS5 query error was not raised")
                    if "delete" in expected:
                        rowid, query = expected["delete"]
                        connection.execute(f'DELETE FROM "{name}" WHERE rowid=?', (rowid,))
                        if matches(query):
                            raise AssertionError("contentless delete did not remove the row")
        if not connection.in_transaction:
            raise AssertionError("CREATE VIRTUAL TABLE unexpectedly ended transaction")
        connection.rollback()
        if exact(snapshot()) != exact(before):
            raise AssertionError("CREATE VIRTUAL TABLE rollback failed to restore schema")
    finally:
        connection.close()


def verify_schema_alter(sql, bindings, expected):
    """Check ALTER metadata, dependent view, rows, errors and rollback."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        connection.execute("PRAGMA legacy_alter_table=OFF")
        if connection.execute("PRAGMA legacy_alter_table").fetchone() != (0,):
            raise AssertionError("ALTER dependency-rewrite mode could not be selected")
        connection.executescript("CREATE TABLE alt_source(id INTEGER PRIMARY KEY,label TEXT,extra TEXT); "
                                 "INSERT INTO alt_source VALUES(1,'one','extra'); "
                                 "CREATE VIEW alt_view AS SELECT label FROM alt_source; CREATE TABLE alt_existing(id INTEGER);")
        def snapshot():
            return connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema WHERE name GLOB 'alt_*' ORDER BY name").fetchall()
        before = snapshot()
        connection.execute("BEGIN")
        try:
            connection.execute(sql, bindings)
        except sqlite3.Error as error:
            if "error" not in expected or expected["error"] not in str(error):
                raise AssertionError("unexpected native ALTER TABLE error") from error
        else:
            if "error" in expected:
                raise AssertionError("expected native ALTER TABLE error was not raised")
            kind = expected["kind"]
            table = 'alt_renamed' if kind == 'rename-table' else 'alt_source'
            columns = [row[1] for row in connection.execute(f'PRAGMA table_info("{table}")').fetchall()]
            expected_columns = {'rename-table': ['id','label','extra'], 'rename-column': ['id','title','extra'], 'drop-column': ['id','label'], 'add-column': ['id','label','extra','state']}[kind]
            if columns != expected_columns:
                raise AssertionError("ALTER TABLE column metadata differs")
            rows = connection.execute(f'SELECT * FROM "{table}" ORDER BY id').fetchall()
            expected_rows = {'drop-column': [(1,'one')], 'add-column': [(1,'one','extra','new')]}.get(kind, [(1,'one','extra')])
            if rows != expected_rows or connection.execute("SELECT * FROM alt_view").fetchall() != [('one',)]:
                raise AssertionError("ALTER TABLE rows or dependent view differ")
            view_sql = connection.execute("SELECT sql FROM sqlite_schema WHERE type='view' AND name='alt_view'").fetchone()[0]
            if kind == 'rename-table' and 'alt_renamed' not in view_sql:
                raise AssertionError("table rename did not update dependent view")
            if kind == 'rename-column' and 'title' not in view_sql:
                raise AssertionError("column rename did not update dependent view")
        if "error" in expected and exact(snapshot()) != exact(before):
            raise AssertionError("failed ALTER changed schema")
        if not connection.in_transaction:
            raise AssertionError("ALTER TABLE unexpectedly ended transaction")
        connection.rollback()
        if exact(snapshot()) != exact(before) or connection.execute("SELECT * FROM alt_source").fetchall() != [(1,'one','extra')]:
            raise AssertionError("ALTER TABLE rollback failed to restore schema and rows")
    finally:
        connection.close()


def verify_schema_index(sql, bindings, expected):
    """Check native index metadata, plan, effects, errors and rollback."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        connection.executescript("CREATE TABLE idx_docs(doc TEXT,label TEXT); CREATE INDEX idx_existing ON idx_docs(label);")
        initial = [('{"n":1}', 'Alpha'), ('{"n":2}', 'Beta'), ('{"n":-1}', 'Gamma')]
        connection.executemany("INSERT INTO idx_docs(doc,label) VALUES(?,?)", initial)
        connection.commit()
        def snapshot():
            return connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema WHERE name GLOB 'idx_*' ORDER BY name").fetchall()
        before = snapshot()
        connection.execute("BEGIN")
        try:
            connection.execute(sql, bindings)
        except sqlite3.Error as error:
            if ("error" not in expected or expected["error"] not in str(error)
                    or not str(error).startswith(expected.get("errorPrefix", ""))):
                raise AssertionError("unexpected native CREATE INDEX error") from error
        else:
            if "error" in expected:
                raise AssertionError("expected native CREATE INDEX error was not raised")
        after = snapshot()
        if expected["created"]:
            added = [row for row in after if row not in before]
            if len(added) != 1 or added[0][:3] != ('index', expected["name"], 'idx_docs') or not added[0][3]:
                raise AssertionError("created index metadata differs")
            if [row for row in after if row != added[0]] != before:
                raise AssertionError("CREATE INDEX changed existing schema metadata")
        elif exact(after) != exact(before):
            raise AssertionError("existing index metadata unexpectedly changed")
        if "error" not in expected:
            indexes = connection.execute('PRAGMA index_list("idx_docs")').fetchall()
            selected = [r for r in indexes if r[1] == expected["name"]]
            if len(selected) != 1:
                raise AssertionError("index_list did not expose expected index")
            info = connection.execute('PRAGMA index_xinfo("' + expected["name"] + '")').fetchall()
            if not info:
                raise AssertionError("index_xinfo returned no terms")
            if expected["kind"] == "json":
                if selected[0][2] != 0 or selected[0][4] != 1 or info[0][1] != -2 or info[0][3] != 1:
                    raise AssertionError("JSON partial expression index metadata differs")
                query = "SELECT json_extract(doc,'$.n') FROM idx_docs WHERE json_extract(doc,'$.n')>0 ORDER BY json_extract(doc,'$.n') DESC"
                plan = " ".join(row[3] for row in connection.execute("EXPLAIN QUERY PLAN " + query))
                if "idx_positive" not in plan or "INDEX" not in plan or connection.execute(query).fetchall() != [(2,), (1,)]:
                    raise AssertionError("JSON partial index plan or rows differ")
                try:
                    connection.execute("INSERT INTO idx_docs VALUES(?,?)", ('bad', 'Delta'))
                except sqlite3.OperationalError as error:
                    if "malformed JSON" not in str(error):
                        raise AssertionError("unexpected JSON index error") from error
                else:
                    raise AssertionError("JSON index accepted malformed JSON")
            elif expected["kind"] == "unique":
                if selected[0][2] != 1 or selected[0][4] != 0 or info[0][1] != 1 or info[0][3] != 1 or info[0][4] != 'NOCASE':
                    raise AssertionError("unique collation index metadata differs")
                try:
                    connection.execute("INSERT INTO idx_docs VALUES(?,?)", ('{"n":4}', 'alpha'))
                except sqlite3.IntegrityError as error:
                    if "UNIQUE constraint failed" not in str(error):
                        raise AssertionError("unexpected unique index error") from error
                else:
                    raise AssertionError("NOCASE unique index accepted duplicate value")
            elif info[0][1] != 1:
                raise AssertionError("IF NOT EXISTS changed existing index definition")
        if connection.execute("SELECT doc,label FROM idx_docs ORDER BY rowid").fetchall() != initial or not connection.in_transaction:
            raise AssertionError("index fixture rows or transaction state differ")
        connection.rollback()
        if exact(snapshot()) != exact(before) or connection.execute("SELECT doc,label FROM idx_docs ORDER BY rowid").fetchall() != initial:
            raise AssertionError("index rollback failed to restore schema and rows")
    finally:
        connection.close()


def verify_schema_generated_json(sql, bindings, expected):
    """Check JSON-derived generated values, invalid input and rollback on native SQLite."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        before = connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema ORDER BY name").fetchall()
        connection.execute("BEGIN")
        connection.execute(sql, bindings)
        info = connection.execute('PRAGMA table_xinfo("st_json")').fetchall()
        if len(info) != 2 or info[0][1:3] != ('doc','TEXT') or info[0][6] != 0 or info[1][1:3] != ('n','INTEGER') or info[1][6] != expected["hidden"]:
            raise AssertionError("JSON generated-column metadata differs")
        connection.execute("INSERT INTO st_json(doc) VALUES(?)", ('{"n":4}',))
        if connection.execute("SELECT n,typeof(n) FROM st_json").fetchall() != [(4,'integer')]:
            raise AssertionError("JSON generated insert result differs")
        connection.execute("UPDATE st_json SET doc=?", ('{"n":9}',))
        if connection.execute("SELECT n,typeof(n) FROM st_json").fetchall() != [(9,'integer')]:
            raise AssertionError("JSON generated update result differs")
        try:
            connection.execute("INSERT INTO st_json(doc) VALUES(?)", ('bad',))
        except sqlite3.OperationalError as error:
            if "malformed JSON" not in str(error):
                raise AssertionError("unexpected JSON generated-column error") from error
        else:
            raise AssertionError("malformed JSON was unexpectedly accepted")
        if connection.execute("SELECT n FROM st_json").fetchall() != [(9,)]:
            raise AssertionError("malformed JSON changed prior generated rows")
        if not connection.in_transaction:
            raise AssertionError("JSON generated statement ended transaction")
        connection.rollback()
        if exact(connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema ORDER BY name").fetchall()) != exact(before):
            raise AssertionError("JSON generated rollback failed to restore schema")
    finally:
        connection.close()


def verify_schema_generated(sql, bindings, expected):
    """Check generated-column metadata, recomputation, errors and rollback."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        before = connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema ORDER BY name").fetchall()
        connection.execute("BEGIN")
        try:
            connection.execute(sql, bindings)
        except sqlite3.Error as error:
            if "error" not in expected or expected["error"] not in str(error):
                raise AssertionError("unexpected native generated-column schema error") from error
        else:
            if "error" in expected:
                raise AssertionError("expected generated-column schema error was not raised")
            info = connection.execute('PRAGMA table_xinfo("st_generated")').fetchall()
            if len(info) != 2 or info[0][1:3] != ('n','INTEGER') or info[0][6] != 0 or info[1][1:3] != ('g','INTEGER') or info[1][6] != expected["hidden"]:
                raise AssertionError("generated-column metadata differs")
            connection.execute("INSERT INTO st_generated(n) VALUES(3)")
            if connection.execute("SELECT n,g FROM st_generated").fetchall() != [(3,6)]:
                raise AssertionError("generated-column insert result differs")
            connection.execute("UPDATE st_generated SET n=4")
            if connection.execute("SELECT n,g FROM st_generated").fetchall() != [(4,8)]:
                raise AssertionError("generated-column update result differs")
            try:
                connection.execute("INSERT INTO st_generated(n,g) VALUES(1,2)")
            except sqlite3.OperationalError as error:
                if "cannot INSERT into generated column" not in str(error):
                    raise AssertionError("unexpected generated-column write error") from error
            else:
                raise AssertionError("native SQLite accepted a direct generated-column write")
        if not connection.in_transaction:
            raise AssertionError("generated-column statement ended transaction")
        connection.rollback()
        if exact(connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema ORDER BY name").fetchall()) != exact(before):
            raise AssertionError("generated-column rollback failed to restore schema")
    finally:
        connection.close()


def verify_schema_check(sql, bindings, expected):
    """Check actual CHECK behavior, NULL semantics and rollback in a fresh database."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        before = connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema ORDER BY name").fetchall()
        connection.execute("BEGIN")
        try:
            connection.execute(sql, bindings)
        except sqlite3.Error as error:
            if "error" not in expected or expected["error"] not in str(error):
                raise AssertionError("unexpected native CHECK schema error") from error
        else:
            if "error" in expected:
                raise AssertionError("expected native CHECK schema error was not raised")
            # The object name is a fixed independent fixture reference, not SQL input.
            name = expected["name"]
            rows = connection.execute("SELECT sql FROM sqlite_schema WHERE type='table' AND name=?", (name,)).fetchall()
            if len(rows) != 1 or "CHECK" not in rows[0][0].upper() or (expected["constraint"] and expected["constraint"] not in rows[0][0]):
                raise AssertionError("CHECK schema metadata differs")
            connection.execute(f'INSERT INTO "{name}"(n) VALUES(3)')
            connection.execute(f'INSERT INTO "{name}"(n) VALUES(NULL)')
            for value in (0, -1):
                try:
                    connection.execute(f'INSERT INTO "{name}"(n) VALUES(?)', (value,))
                except sqlite3.IntegrityError as error:
                    if "CHECK constraint failed" not in str(error) or (expected["constraint"] and expected["constraint"] not in str(error)):
                        raise AssertionError("unexpected CHECK constraint error") from error
                else:
                    raise AssertionError("CHECK accepted a false condition")
            if connection.execute(f'SELECT n FROM "{name}" ORDER BY n').fetchall() != [(None,), (3,)]:
                raise AssertionError("CHECK rows or NULL semantics differ")
        if not connection.in_transaction:
            raise AssertionError("CHECK schema statement ended transaction")
        connection.rollback()
        if exact(connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema ORDER BY name").fetchall()) != exact(before):
            raise AssertionError("CHECK rollback failed to restore schema")
    finally:
        connection.close()


def verify_schema_reference(sql, bindings, expected):
    """Check FK metadata and actions with enforcement enabled in a disposable database."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        connection.execute("PRAGMA foreign_keys=ON")
        if connection.execute("PRAGMA foreign_keys").fetchone() != (1,):
            raise AssertionError("foreign-key enforcement could not be enabled")
        connection.executescript("CREATE TABLE fk_parent(id INTEGER PRIMARY KEY); INSERT INTO fk_parent VALUES(1),(9);")
        def snapshot():
            return connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema WHERE name GLOB 'fk_*' ORDER BY name").fetchall()
        before = snapshot()
        connection.execute("BEGIN")
        connection.execute(sql, bindings)
        after = snapshot()
        added = [row for row in after if row not in before]
        if len(added) != 1 or added[0][:3] != ("table", "fk_child", "fk_child"):
            raise AssertionError("foreign-key table metadata differs")
        if [row for row in after if row != added[0]] != before:
            raise AssertionError("foreign-key table altered prior schema")
        links = connection.execute('PRAGMA foreign_key_list("fk_child")').fetchall()
        target_column = None if expected["implicit"] else "id"
        if len(links) != 1 or links[0][2:] != ("fk_parent", "parent_id", target_column, expected.get("updateAction", "CASCADE"), expected["action"], "NONE"):
            raise AssertionError("foreign-key metadata differs")
        try:
            connection.execute("INSERT INTO fk_child VALUES(123)")
        except sqlite3.IntegrityError as error:
            if "FOREIGN KEY constraint failed" not in str(error):
                raise AssertionError("unexpected invalid-reference error") from error
        else:
            raise AssertionError("foreign-key enforcement accepted a missing parent")
        connection.execute("INSERT INTO fk_child VALUES(1)")
        if "updateOutcome" in expected:
            try:
                connection.execute("UPDATE fk_parent SET id=2 WHERE id=1")
            except sqlite3.IntegrityError as error:
                if expected["updateOutcome"] != "restricted" or "FOREIGN KEY constraint failed" not in str(error):
                    raise AssertionError("unexpected ON UPDATE error") from error
            else:
                if expected["updateOutcome"] == "restricted":
                    raise AssertionError("restricted update unexpectedly succeeded")
            expected_children = {"restricted": [(1,)], "null": [(None,)], "default": [(9,)]}[expected["updateOutcome"]]
            if connection.execute("SELECT parent_id FROM fk_child").fetchall() != expected_children:
                raise AssertionError("ON UPDATE action produced unexpected rows")
            expected_parents = [(1,), (9,)] if expected["updateOutcome"] == "restricted" else [(2,), (9,)]
            if connection.execute("SELECT id FROM fk_parent ORDER BY id").fetchall() != expected_parents:
                raise AssertionError("ON UPDATE action produced unexpected parent rows")
            if connection.execute("PRAGMA foreign_key_check").fetchall() or not connection.in_transaction:
                raise AssertionError("foreign-key check or transaction state differs")
            connection.rollback()
            if exact(snapshot()) != exact(before) or connection.execute("SELECT id FROM fk_parent ORDER BY id").fetchall() != [(1,), (9,)]:
                raise AssertionError("foreign-key update rollback failed to restore schema and rows")
            return
        connection.execute("UPDATE fk_parent SET id=2 WHERE id=1")
        if connection.execute("SELECT parent_id FROM fk_child").fetchall() != [(2,)]:
            raise AssertionError("ON UPDATE CASCADE failed")
        try:
            connection.execute("DELETE FROM fk_parent WHERE id=2")
        except sqlite3.IntegrityError as error:
            if expected["outcome"] != "restricted" or "FOREIGN KEY constraint failed" not in str(error):
                raise AssertionError("unexpected ON DELETE error") from error
        else:
            if expected["outcome"] == "restricted":
                raise AssertionError("restricted deletion unexpectedly succeeded")
        expected_children = {"restricted": [(2,)], "null": [(None,)], "default": [(9,)], "cascade": []}[expected["outcome"]]
        if connection.execute("SELECT parent_id FROM fk_child").fetchall() != expected_children:
            raise AssertionError("ON DELETE action produced unexpected rows")
        if connection.execute("PRAGMA foreign_key_check").fetchall() or not connection.in_transaction:
            raise AssertionError("foreign-key check or transaction state differs")
        connection.rollback()
        if exact(snapshot()) != exact(before) or connection.execute("SELECT id FROM fk_parent ORDER BY id").fetchall() != [(1,), (9,)]:
            raise AssertionError("foreign-key rollback failed to restore schema and rows")
    finally:
        connection.close()


def verify_table_constraint(sql, bindings, expected):
    """Check rollback of the definition, then its effect on rows in a fresh database."""
    connection = sqlite3.connect(":memory:", isolation_level=None)
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        connection.executescript("PRAGMA foreign_keys=ON; CREATE TABLE tc_parent(x INTEGER, y TEXT, PRIMARY KEY(x,y)); INSERT INTO tc_parent VALUES(1,'p'),(2,'q');")
        snapshot = "SELECT type,name,tbl_name,sql FROM sqlite_schema ORDER BY name"
        before = connection.execute(snapshot).fetchall()

        def step(statement, error_fragment, parameters=()):
            try:
                connection.execute(statement, parameters).fetchall()
            except sqlite3.Error as error:
                if error_fragment is None or error_fragment not in str(error):
                    raise AssertionError(f"unexpected native table constraint error: {error}") from error
            else:
                if error_fragment is not None:
                    raise AssertionError("expected native table constraint error was not raised")

        connection.execute("BEGIN")
        step(sql, expected.get("error"), bindings)
        if not connection.in_transaction:
            raise AssertionError("CREATE TABLE unexpectedly ended transaction")
        connection.execute("ROLLBACK")
        if exact(connection.execute(snapshot).fetchall()) != exact(before):
            raise AssertionError("CREATE TABLE rollback failed to restore metadata")
        if "error" in expected:
            return
        connection.execute(sql, bindings)
        for statement, error_fragment in expected["steps"]:
            step(statement, error_fragment)
        query, rows = expected["query"]
        if exact(connection.execute(query).fetchall()) != exact(rows):
            raise AssertionError("table constraint effect differs")
        if connection.in_transaction or connection.execute("PRAGMA foreign_key_check").fetchall():
            raise AssertionError("table constraint fixture left an open transaction or a broken key")
    finally:
        connection.close()


def verify_schema_table(sql, bindings, expected):
    """Check column metadata, constraint behavior and rollback in a fresh database."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        connection.executescript("CREATE TABLE st_existing(n INT); INSERT INTO st_existing VALUES(11);")
        def snapshot():
            result = []
            for schema in ("main", "temp"):
                result += [(schema, *row) for row in connection.execute(
                    f"SELECT type,name,tbl_name,sql FROM {schema}.sqlite_schema WHERE name GLOB 'st_*' ORDER BY name").fetchall()]
            return result
        before = snapshot()
        connection.execute("BEGIN")
        try:
            connection.execute(sql, bindings)
        except sqlite3.Error as error:
            if ("error" not in expected or expected["error"] not in str(error)
                    or not str(error).startswith(expected.get("errorPrefix", ""))):
                raise AssertionError("unexpected native CREATE TABLE error") from error
        else:
            if "error" in expected:
                raise AssertionError("expected native CREATE TABLE error was not raised")
        after = snapshot()
        if expected["created"]:
            added = [row for row in after if row not in before]
            if len(added) != 1 or added[0][:4] != (expected["schema"], "table", expected["name"], expected["name"]) or not added[0][4]:
                raise AssertionError("created table metadata differs")
            if [row for row in after if row != added[0]] != before:
                raise AssertionError("CREATE TABLE unexpectedly changed existing metadata")
        elif exact(after) != exact(before):
            raise AssertionError("existing schema unexpectedly changed")
        if "error" not in expected:
            # Names are fixed independent fixture references, not SQL input.
            schema = expected["schema"]; name = expected["name"]
            info = connection.execute(f'PRAGMA {schema}.table_info("{name}")').fetchall()
            columns = [(r[1], r[2], r[3], r[4], r[5]) for r in info]
            if exact(columns) != exact(expected["columns"]):
                raise AssertionError("CREATE TABLE column metadata differs")
            if expected.get("constraints"):
                indexes = connection.execute('PRAGMA main.index_list("st_created")').fetchall()
                if len(indexes) != 1 or indexes[0][2] != 1 or indexes[0][3] != 'u':
                    raise AssertionError("native unique constraint index differs")
                connection.execute("INSERT INTO st_created(id,label) VALUES(1,'value')")
                for statement, fragment in (("INSERT INTO st_created(id,label) VALUES(2,NULL)", "NOT NULL constraint failed"),
                                            ("INSERT INTO st_created(id,label) VALUES(2,'value')", "UNIQUE constraint failed")):
                    try:
                        connection.execute(statement)
                    except sqlite3.IntegrityError as error:
                        if fragment not in str(error):
                            raise AssertionError("unexpected native column constraint error") from error
                    else:
                        raise AssertionError("expected native column constraint error was not raised")
                if connection.execute("SELECT id,label FROM st_created").fetchall() != [(1,'value')]:
                    raise AssertionError("column constraint failure changed prior row")
            if expected.get("expressionDefaults"):
                connection.execute("INSERT INTO st_clock(n) VALUES(1)")
                row = connection.execute("SELECT total, made GLOB '????-??-?? ??:??:??', abs(julianday(made)-julianday('now')) < 1 FROM st_clock").fetchone()
                if exact(row) != exact((3, 1, 1)):
                    raise AssertionError("native expression defaults differ")
            if expected.get("autoincrement"):
                connection.execute("INSERT INTO st_sequence(id) VALUES(5)")
                connection.execute("DELETE FROM st_sequence")
                connection.execute("INSERT INTO st_sequence DEFAULT VALUES")
                if connection.execute("SELECT id FROM st_sequence").fetchall() != [(6,)]:
                    raise AssertionError("AUTOINCREMENT reused the key of a deleted row")
            if expected.get("defaults"):
                connection.execute("INSERT INTO st_defaults DEFAULT VALUES")
                row = connection.execute("SELECT n,r,t,b,z,t='o''brien' FROM st_defaults").fetchone()
                if exact(row) != exact((-7,1.5,"O'Brien",bytes([0,255]),None,1)):
                    raise AssertionError("native literal defaults or NOCASE comparison differ")
                try:
                    connection.execute("INSERT INTO st_defaults(t) VALUES(?)", ("o'BRIEN",))
                except sqlite3.IntegrityError as error:
                    if "UNIQUE constraint failed" not in str(error):
                        raise AssertionError("unexpected collation uniqueness error") from error
                else:
                    raise AssertionError("NOCASE unique constraint was not enforced")
                if connection.execute("SELECT count(*) FROM st_defaults").fetchone() != (1,):
                    raise AssertionError("collation uniqueness failure changed prior rows")
        if not connection.in_transaction:
            raise AssertionError("CREATE TABLE unexpectedly ended transaction")
        connection.rollback()
        if exact(snapshot()) != exact(before):
            raise AssertionError("CREATE TABLE rollback failed to restore metadata")
        if expected["created"] and connection.execute(
                f"SELECT name FROM {expected['schema']}.sqlite_schema WHERE tbl_name=?", (expected["name"],)).fetchall():
            raise AssertionError("CREATE TABLE rollback left associated schema objects")
    finally:
        connection.close()


def verify_schema_table_as(sql, bindings, expected):
    """Check CTAS schema, affinity, rows and rollback in a fresh database."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        connection.executescript("CREATE TABLE ct_existing(n INT); INSERT INTO ct_existing VALUES(11);")
        def snapshot():
            result = []
            for schema in ("main", "temp"):
                result += [(schema, *row) for row in connection.execute(
                    f"SELECT type,name,tbl_name,sql FROM {schema}.sqlite_schema WHERE name GLOB 'ct_*' ORDER BY name").fetchall()]
            return result
        before = snapshot()
        connection.execute("BEGIN")
        try:
            connection.execute(sql, bindings)
        except sqlite3.Error as error:
            if ("error" not in expected or expected["error"] not in str(error)
                    or not str(error).startswith(expected.get("errorPrefix", ""))):
                raise AssertionError("unexpected native CTAS error") from error
        else:
            if "error" in expected:
                raise AssertionError("expected native CTAS error was not raised")
        after = snapshot()
        if expected["created"]:
            added = [row for row in after if row not in before]
            if len(added) != 1 or added[0][:4] != (expected["schema"], "table", expected["name"], expected["name"]) or not added[0][4] or '?' in added[0][4]:
                raise AssertionError("created table metadata differs")
            if [row for row in after if row != added[0]] != before:
                raise AssertionError("CTAS unexpectedly changed existing metadata")
        elif exact(after) != exact(before):
            raise AssertionError("existing schema unexpectedly changed")
        if "error" not in expected:
            # Names are fixed independent fixture references, not SQL input.
            schema = expected["schema"]; name = expected["name"]
            info = connection.execute(f'PRAGMA {schema}.table_info("{name}")').fetchall()
            columns = [(r[1], r[2], r[3], r[4], r[5]) for r in info]
            rows = connection.execute(f'SELECT * FROM {schema}."{name}" ORDER BY 1').fetchall()
            if exact(columns) != exact(expected["columns"]) or exact(rows) != exact(expected["rows"]):
                raise AssertionError("CTAS columns, affinity or rows differ")
        if not connection.in_transaction:
            raise AssertionError("CTAS unexpectedly ended transaction")
        connection.rollback()
        if exact(snapshot()) != exact(before):
            raise AssertionError("CTAS rollback failed to restore metadata")
    finally:
        connection.close()


def verify_schema_view(sql, bindings, expected):
    """Check native view metadata, results and rollback against an independent database."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        connection.executescript("CREATE TABLE view_source(n INTEGER); INSERT INTO view_source VALUES(1),(2); "
                                 "CREATE VIEW view_existing AS SELECT n FROM view_source;")
        def snapshot():
            result = []
            for schema in ("main", "temp"):
                result += [(schema, *row) for row in connection.execute(
                    f"SELECT type,name,tbl_name,sql FROM {schema}.sqlite_schema WHERE name GLOB 'view_*' ORDER BY name").fetchall()]
            return result
        before = snapshot()
        connection.execute("BEGIN")
        try:
            connection.execute(sql, bindings)
        except sqlite3.Error as error:
            if ("error" not in expected or expected["error"] not in str(error)
                    or not str(error).startswith(expected.get("errorPrefix", ""))):
                raise AssertionError("unexpected native CREATE VIEW error") from error
        else:
            if "error" in expected:
                raise AssertionError("expected native CREATE VIEW error was not raised")
        after = snapshot()
        if expected["created"]:
            added = [row for row in after if row not in before]
            if len(added) != 1 or added[0][:4] != (expected["schema"], "view", expected["name"], expected["name"]) or not added[0][4]:
                raise AssertionError("created view metadata differs")
            if [row for row in after if row != added[0]] != before:
                raise AssertionError("CREATE VIEW unexpectedly changed existing metadata")
        elif exact(after) != exact(before):
            raise AssertionError("existing schema unexpectedly changed")
        if "error" not in expected:
            # The fixture's name is a fixed independent reference, not SQL input.
            cursor = connection.execute('SELECT * FROM "' + expected["name"] + '" ORDER BY 1')
            if [item[0] for item in cursor.description] != expected["columns"] or exact(cursor.fetchall()) != exact(expected["rows"]):
                raise AssertionError("created view columns or rows differ")
        if not connection.in_transaction:
            raise AssertionError("CREATE VIEW unexpectedly ended transaction")
        connection.rollback()
        if exact(snapshot()) != exact(before):
            raise AssertionError("view rollback failed to restore metadata")
    finally:
        connection.close()


def verify_schema_drop(sql, bindings, expected):
    """Compare SQLite schema metadata before, after and after rollback on a disposable connection."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        connection.executescript("CREATE TABLE drop_table(id INTEGER); CREATE TABLE drop_base(id INTEGER); "
                                 "CREATE INDEX drop_index ON drop_base(id); "
                                 "CREATE VIEW drop_view AS SELECT id FROM drop_base; "
                                 "CREATE TRIGGER drop_trigger AFTER INSERT ON drop_base BEGIN UPDATE drop_base SET id=id; END;")
        snapshot = lambda: connection.execute("SELECT type,name,tbl_name,sql FROM sqlite_schema WHERE name GLOB 'drop_*' ORDER BY name").fetchall()
        before = snapshot()
        if [row[1] for row in before] != ['drop_base', 'drop_index', 'drop_table', 'drop_trigger', 'drop_view']:
            raise AssertionError("schema fixture baseline differs")
        connection.execute("BEGIN")
        try:
            connection.execute(sql, bindings)
        except sqlite3.Error as error:
            if "error" not in expected or expected["error"] not in str(error):
                raise AssertionError("unexpected native schema error") from error
        else:
            if "error" in expected:
                raise AssertionError("expected native schema error was not raised")
        after = [row for row in before if row[1] != expected["removed"]]
        if exact(snapshot()) != exact(after) or not connection.in_transaction:
            raise AssertionError("schema after-state or transaction differs")
        connection.rollback()
        if exact(snapshot()) != exact(before):
            raise AssertionError("schema rollback failed to restore metadata")
    finally:
        connection.close()


OPCODE_COLUMNS = ["addr", "opcode", "p1", "p2", "p3", "p4", "p5", "comment"]


def verify_explain(sql, bindings, expected):
    """Check the shape of the report and that the explained statement never ran."""
    connection = sqlite3.connect(":memory:", isolation_level=None)
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        connection.executescript("CREATE TABLE mut_items(id INTEGER PRIMARY KEY, label TEXT NOT NULL); INSERT INTO mut_items VALUES(1,'existing'),(5,'keep'); "
                                 "CREATE TABLE mut_source(id INTEGER PRIMARY KEY, newlabel TEXT); CREATE INDEX explain_label ON mut_source(newlabel);")
        changes = connection.total_changes
        try:
            cursor = connection.execute(sql, bindings)
            rows = cursor.fetchall()
        except sqlite3.Error as error:
            if "error" not in expected or expected["error"] not in str(error):
                raise AssertionError("unexpected native EXPLAIN error") from error
            return
        if "error" in expected:
            raise AssertionError("expected native EXPLAIN error was not raised")
        if [column[0] for column in cursor.description] != expected["columns"]:
            raise AssertionError("EXPLAIN result columns differ")
        if not any(isinstance(value, str) and expected["contains"] in value for row in rows for value in row):
            raise AssertionError("EXPLAIN report lacks the expected step")
        if (connection.total_changes != changes
                or connection.execute("SELECT id,label FROM mut_items ORDER BY id").fetchall() != [(1, 'existing'), (5, 'keep')]):
            raise AssertionError("EXPLAIN changed the data")
    finally:
        connection.close()


def verify_mutation(sql, bindings, expected):
    """Use a fresh disposable database, compare before/after and explicit rollback."""
    connection = sqlite3.connect(":memory:")
    try:
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
        connection.executescript("CREATE TABLE mut_items(id INTEGER PRIMARY KEY, label TEXT NOT NULL DEFAULT 'default'); "
                                 "INSERT INTO mut_items VALUES(1,'existing'),(5,'keep'); "
                                 "CREATE TABLE mut_source(id INTEGER PRIMARY KEY, newlabel TEXT); "
                                 "CREATE INDEX mut_source_idx ON mut_source(id); "
                                 "INSERT INTO mut_source VALUES(1,'from-one'),(5,'from-five');")
        before = [(1, 'existing'), (5, 'keep')]
        snapshot = lambda: connection.execute("SELECT id,label FROM mut_items ORDER BY id").fetchall()
        if exact(snapshot()) != exact(before):
            raise AssertionError("mutation fixture baseline differs")
        connection.execute("BEGIN")
        try:
            returned = connection.execute(sql, bindings).fetchall()
        except sqlite3.Error as error:
            if "error" not in expected or expected["error"] not in str(error):
                raise AssertionError("unexpected native mutation error") from error
        else:
            if "error" in expected:
                raise AssertionError("expected native mutation error was not raised")
            if exact(returned) != exact(expected["returned"]):
                raise AssertionError("mutation RETURNING rows differ")
        if exact(snapshot()) != exact(expected["after"]):
            raise AssertionError("mutation after-state differs")
        if "inTransaction" in expected and connection.in_transaction != expected["inTransaction"]:
            raise AssertionError("native conflict transaction state differs")
        connection.rollback()
        if exact(snapshot()) != exact(before):
            raise AssertionError("mutation rollback failed to restore before-state")
    finally:
        connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixtures", type=Path, help="JSON from SQLOracleFixtures; otherwise run producer")
    parser.add_argument("--swift", default=shutil.which("swift"), help="Swift executable for producer")
    parser.add_argument("--require-sqlite-version", help="fail admission if actual engine differs")
    parser.add_argument("--output", type=Path, help="also save this machine-readable receipt")
    parser.add_argument("--sqlite-vector-extension", type=Path, help="test-only SQLite-Vector 1.2.0 loadable extension (Tools/build_sqlite_vector_oracle.py)")
    arguments = parser.parse_args()
    global SQLITE_VECTOR_EXTENSION
    SQLITE_VECTOR_EXTENSION = arguments.sqlite_vector_extension.resolve() if arguments.sqlite_vector_extension else None
    report = {
        "format": "swift-sql-native-oracle-receipt-v1",
        "sqliteVersion": sqlite3.sqlite_version,
        "consumerProfileVersion": PROFILE_SQLITE_VERSION,
        "consumerProfileVersionMatched": sqlite3.sqlite_version == PROFILE_SQLITE_VERSION,
        "admission": "host semantic evidence; consumer backend qualification is separate",
        "dqsDisabled": False,
        "fixtures": [],
    }
    exit_code = 1
    try:
        if arguments.require_sqlite_version and sqlite3.sqlite_version != arguments.require_sqlite_version:
            raise RuntimeError(f"required SQLite {arguments.require_sqlite_version}; actual {sqlite3.sqlite_version}")
        if arguments.fixtures:
            payload = arguments.fixtures.read_bytes()
            report["producer"] = "supplied emitted fixture file; compiler version not inferred"
        else:
            if not arguments.swift:
                raise RuntimeError("Swift unavailable; pass --swift or --fixtures")
            version = subprocess.run([arguments.swift, "--version"], capture_output=True, text=True, check=True)
            report["swiftVersion"] = version.stdout.strip()
            producer = subprocess.run(
                [arguments.swift, "run", "--quiet", "SQLOracleFixtures"],
                cwd=ROOT, capture_output=True, check=True, timeout=300,
            )
            payload = producer.stdout
            report["producer"] = "swift run --quiet SQLOracleFixtures"
        report["fixtureSHA256"] = hashlib.sha256(payload).hexdigest()
        document = json.loads(payload)
        if document.get("format") != "swift-sql-native-oracle-v1":
            raise ValueError("unexpected emitted fixture format")
        reference = reference_cases()
        identifiers = [fixture["id"] for fixture in document["fixtures"]]
        if len(identifiers) != len(set(identifiers)) or set(identifiers) != set(reference):
            raise ValueError("fixture identifiers must match the independent catalog exactly")

        connection = sqlite3.connect(":memory:")
        if not hasattr(connection, "setconfig") or not hasattr(sqlite3, "SQLITE_DBCONFIG_DQS_DML"):
            raise RuntimeError("strict DQS oracle requires Python sqlite3 Connection.setconfig support")
        for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
            connection.setconfig(option, False)
            if connection.getconfig(option):
                raise RuntimeError("SQLite refused strict DQS configuration")
        report["dqsDisabled"] = True
        report["sqliteSourceID"] = connection.execute("SELECT sqlite_source_id()").fetchone()[0]
        try:
            connection.execute('SELECT "certainly_missing_column"')
        except sqlite3.OperationalError:
            report["dqsNegativeControl"] = "PASS"
        else:
            raise RuntimeError("unknown quoted identifier was accepted; oracle is invalid")
        setup(connection)
        # Verify the native instruction budget can interrupt a runaway CTE.
        connection.set_progress_handler(lambda: 1, 1000)
        try:
            connection.execute("WITH RECURSIVE c(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM c) SELECT sum(n) FROM c").fetchall()
        except sqlite3.OperationalError as error:
            if "interrupted" not in str(error).lower():
                raise RuntimeError("unexpected recursive CTE budget control") from error
        else:
            raise RuntimeError("recursive CTE budget control did not interrupt")
        finally:
            connection.set_progress_handler(None, 0)
        report["recursiveCTEBudgetControl"] = "PASS: SQLite progress handler interrupted an unbounded recursive control"
        # Test-only provider, registered on this disposable connection. Its
        # presence does not establish any production provider availability.
        try:
            connection.execute('SELECT "fixture""sum"(2,3)').fetchall()
        except sqlite3.OperationalError as error:
            if 'no such function: fixture"sum' not in str(error):
                raise RuntimeError("unexpected missing registered-function control") from error
        else:
            raise RuntimeError("fixture function unexpectedly available before registration")
        connection.create_function('fixture"sum', 2, lambda a, b: None if a is None or b is None else a + b)
        report["registeredScalarProvider"] = "Python fixture callback registered only on disposable connection; absence before registration verified"
        report["fts5CompileOption"] = connection.execute("SELECT sqlite_compileoption_used('ENABLE_FTS5')").fetchone()[0]
        try:
            connection.execute("CREATE VIRTUAL TABLE docs_fts USING fts5(body)")
            connection.executemany("INSERT INTO docs_fts(body) VALUES (?)", [("red apple",), ("blue pear",)])
        except sqlite3.Error as error:
            if "no such module: fts5" in str(error).lower():
                report["fts5Capability"] = "HOLD: native FTS5 module unavailable"
                raise RuntimeError("native FTS5 module unavailable") from error
            raise
        report["fts5Capability"] = "PASS: disposable FTS5 table created; MATCH cases require native execution"

        try:
            connection.execute("SELECT 'x' REGEXP 'x'").fetchall()
        except sqlite3.OperationalError as error:
            if "no such function: REGEXP" not in str(error):
                raise RuntimeError("unexpected missing-REGEXP control error") from error
        else:
            raise RuntimeError("REGEXP unexpectedly available before fixture provider registration")
        def fixture_regexp(pattern, value):
            if pattern is None or value is None:
                return None
            return int(re.search(pattern, value) is not None)
        connection.create_function("regexp", 2, fixture_regexp)
        report["regexpProvider"] = "Python re callback registered only in disposable oracle connection; default absence verified"

        # Native preparation requires a REAL probability literal, not an integer
        # token or a bound parameter, even when their values are in range.
        for control_sql, control_bindings in (("SELECT likelihood(5, 1)", ()),
                                              ("SELECT likelihood(5, ?)", (0.5,))):
            try:
                connection.execute(control_sql, control_bindings).fetchall()
            except sqlite3.OperationalError as error:
                if "second argument to likelihood() must be a constant" not in str(error):
                    raise RuntimeError("unexpected likelihood negative-control error") from error
            else:
                raise RuntimeError("likelihood negative control unexpectedly succeeded")
        report["likelihoodNegativeControls"] = "PASS: integer token and bound probability rejected natively"

        for view_sql in ("CREATE VIEW prohibited_parameter AS SELECT ?", "CREATE TEMP VIEW prohibited_parameter AS SELECT ?"):
            try:
                connection.execute(view_sql, (7,))
            except sqlite3.OperationalError as error:
                if "parameters are not allowed in views" not in str(error):
                    raise RuntimeError("unexpected CREATE VIEW parameter control error") from error
            else:
                raise RuntimeError("CREATE VIEW parameter control unexpectedly succeeded")
        report["schemaViewBindingNegativeControl"] = "PASS: native SQLite rejects bind parameters in main and temporary views"

        foreign_key_off = sqlite3.connect(":memory:")
        try:
            for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
                foreign_key_off.setconfig(option, False)
            foreign_key_off.execute("PRAGMA foreign_keys=OFF")
            foreign_key_off.executescript("CREATE TABLE parent(id INTEGER PRIMARY KEY); CREATE TABLE child(p INTEGER REFERENCES parent(id));")
            foreign_key_off.execute("INSERT INTO child VALUES(123)")
            if foreign_key_off.execute("PRAGMA foreign_keys").fetchone() != (0,) or foreign_key_off.execute("SELECT p FROM child").fetchall() != [(123,)]:
                raise RuntimeError("foreign-key OFF control differs")
        finally:
            foreign_key_off.close()
        report["foreignKeySwitchControl"] = "PASS: explicit OFF permits a missing parent; ON action fixtures enforce references"

        try:
            connection.execute("CREATE TABLE prohibited_check(n INTEGER CHECK(n > ?))", (1,))
        except sqlite3.OperationalError as error:
            if "parameters prohibited in CHECK constraints" not in str(error):
                raise RuntimeError("unexpected CHECK parameter control error") from error
        else:
            raise RuntimeError("CHECK parameter control unexpectedly succeeded")
        report["schemaCheckBindingNegativeControl"] = "PASS: native SQLite rejects bind parameters in CHECK constraints"

        try:
            connection.execute("CREATE TABLE prohibited_generated(n INTEGER, g INTEGER GENERATED ALWAYS AS (n * ?) STORED)", (2,))
        except sqlite3.OperationalError as error:
            if "parameters prohibited in generated columns" not in str(error):
                raise RuntimeError("unexpected generated-column parameter control error") from error
        else:
            raise RuntimeError("generated-column parameter control unexpectedly succeeded")
        report["schemaGeneratedBindingNegativeControl"] = "PASS: native SQLite rejects bind parameters in generated columns"

        index_control = sqlite3.connect(":memory:")
        try:
            for option in (sqlite3.SQLITE_DBCONFIG_DQS_DML, sqlite3.SQLITE_DBCONFIG_DQS_DDL):
                index_control.setconfig(option, False)
            index_control.execute("CREATE TABLE t(x TEXT)")
            for statement, fragment in (("CREATE INDEX i ON t(x || ?)", "parameters prohibited in index expressions"),
                                        ("CREATE INDEX i ON t(x) WHERE x > ?", "parameters prohibited in partial index WHERE clauses")):
                try:
                    index_control.execute(statement, ('a',))
                except sqlite3.OperationalError as error:
                    if fragment not in str(error):
                        raise RuntimeError("unexpected index parameter control error") from error
                else:
                    raise RuntimeError("index parameter control unexpectedly succeeded")
        finally:
            index_control.close()
        report["schemaIndexBindingNegativeControl"] = "PASS: native SQLite rejects parameters in index terms and partial predicates"

        for fixture in document["fixtures"]:
            result = {"id": fixture["id"], "status": "FAIL"}
            try:
                sql = fixture["sql"]
                bindings = [decode_binding(value) for value in fixture["bindings"]]
                if "\0" in sql:
                    raise AssertionError("emitted SQL contains NUL")
                if parameter_slots(sql) != list(range(1, len(bindings) + 1)):
                    raise AssertionError("parameter slots are not ordered, contiguous occurrences")
                reference_sql, reference_bindings, expected = reference[fixture["id"]]
                # This also verifies occurrence order and exact transport, not
                # merely equal-looking query results after SQLite coercion.
                if exact(bindings) != exact(reference_bindings):
                    raise AssertionError("typed bindings differ from independent expected sequence")
                if fixture["id"] in ("f2b-indexed-by", "f2b-not-indexed"):
                    plan = " ".join(row[3] for row in connection.execute("EXPLAIN QUERY PLAN " + sql, bindings))
                    if ("expression_xy" in plan) != (fixture["id"] == "f2b-indexed-by"):
                        raise AssertionError("native query plan contradicts the explicit index requirement")
                if isinstance(expected, dict) and "vectorScan" in expected:
                    try:
                        verify_vector_scan(reference_sql, reference_bindings, expected["vectorScan"])
                        verify_vector_scan(sql, bindings, expected["vectorScan"])
                    except VectorProviderHold as hold:
                        result.update(status="HOLD", outcome=str(hold))
                        report["fixtures"].append(result)
                        continue
                    outcome = "expected-native-error" if "error" in expected["vectorScan"] else "provider-rows"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "engineExtension" in expected:
                    try:
                        verify_engine_extension(reference_sql, reference_bindings, expected["engineExtension"])
                        verify_engine_extension(sql, bindings, expected["engineExtension"])
                    except EngineOptionHold as hold:
                        result.update(status="HOLD", outcome=str(hold))
                        report["fixtures"].append(result)
                        continue
                    extension = expected["engineExtension"]
                    detail = extension.get("rtree", extension)
                    outcome = "expected-native-error" if "error" in detail else ("schema-queries-and-rollback" if "rtree" in extension else "native-rows")
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "fts5Table" in expected:
                    verify_fts5_table(reference_sql, reference_bindings, expected["fts5Table"])
                    verify_fts5_table(sql, bindings, expected["fts5Table"])
                    table = expected["fts5Table"]
                    outcome = "expected-native-error" if "error" in table else ("expected-lazy-native-error" if "lazyError" in table else "schema-queries-and-rollback")
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "schemaAlter" in expected:
                    verify_schema_alter(reference_sql, reference_bindings, expected["schemaAlter"])
                    verify_schema_alter(sql, bindings, expected["schemaAlter"])
                    outcome = "expected-native-error" if "error" in expected["schemaAlter"] else "schema-and-rollback"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "schemaIndex" in expected:
                    verify_schema_index(reference_sql, reference_bindings, expected["schemaIndex"])
                    verify_schema_index(sql, bindings, expected["schemaIndex"])
                    outcome = "expected-native-error" if "error" in expected["schemaIndex"] else "schema-and-rollback"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "schemaGeneratedJSON" in expected:
                    verify_schema_generated_json(reference_sql, reference_bindings, expected["schemaGeneratedJSON"])
                    verify_schema_generated_json(sql, bindings, expected["schemaGeneratedJSON"])
                    result.update(status="PASS", outcome="schema-and-rollback", bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "schemaGenerated" in expected:
                    verify_schema_generated(reference_sql, reference_bindings, expected["schemaGenerated"])
                    verify_schema_generated(sql, bindings, expected["schemaGenerated"])
                    outcome = "expected-native-error" if "error" in expected["schemaGenerated"] else "schema-and-rollback"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "schemaCheck" in expected:
                    verify_schema_check(reference_sql, reference_bindings, expected["schemaCheck"])
                    verify_schema_check(sql, bindings, expected["schemaCheck"])
                    outcome = "expected-native-error" if "error" in expected["schemaCheck"] else "schema-and-rollback"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "schemaReference" in expected:
                    verify_schema_reference(reference_sql, reference_bindings, expected["schemaReference"])
                    verify_schema_reference(sql, bindings, expected["schemaReference"])
                    result.update(status="PASS", outcome="schema-and-rollback", bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "tableConstraint" in expected:
                    verify_table_constraint(reference_sql, reference_bindings, expected["tableConstraint"])
                    verify_table_constraint(sql, bindings, expected["tableConstraint"])
                    outcome = "expected-native-error" if "error" in expected["tableConstraint"] else "schema-rows-and-rollback"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "schemaTable" in expected:
                    verify_schema_table(reference_sql, reference_bindings, expected["schemaTable"])
                    verify_schema_table(sql, bindings, expected["schemaTable"])
                    outcome = "expected-native-error" if "error" in expected["schemaTable"] else "schema-and-rollback"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "schemaTableAs" in expected:
                    verify_schema_table_as(reference_sql, reference_bindings, expected["schemaTableAs"])
                    verify_schema_table_as(sql, bindings, expected["schemaTableAs"])
                    outcome = "expected-native-error" if "error" in expected["schemaTableAs"] else "schema-and-rollback"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "schemaView" in expected:
                    verify_schema_view(reference_sql, reference_bindings, expected["schemaView"])
                    verify_schema_view(sql, bindings, expected["schemaView"])
                    outcome = "expected-native-error" if "error" in expected["schemaView"] else "schema-and-rollback"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "schema" in expected:
                    verify_schema_drop(reference_sql, reference_bindings, expected["schema"])
                    verify_schema_drop(sql, bindings, expected["schema"])
                    outcome = "expected-native-error" if "error" in expected["schema"] else "schema-and-rollback"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "explain" in expected:
                    verify_explain(reference_sql, reference_bindings, expected["explain"])
                    verify_explain(sql, bindings, expected["explain"])
                    outcome = "expected-native-error" if "error" in expected["explain"] else "report-without-effect"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict) and "mutation" in expected:
                    verify_mutation(reference_sql, reference_bindings, expected["mutation"])
                    verify_mutation(sql, bindings, expected["mutation"])
                    outcome = "expected-native-error" if "error" in expected["mutation"] else "mutation-and-rollback"
                    result.update(status="PASS", outcome=outcome, bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if isinstance(expected, dict):
                    for candidate_sql, candidate_bindings in ((reference_sql, reference_bindings), (sql, bindings)):
                        try:
                            connection.execute(candidate_sql, candidate_bindings).fetchall()
                        except sqlite3.OperationalError as error:
                            if expected["error"] not in str(error):
                                raise AssertionError("unexpected native error") from error
                        else:
                            raise AssertionError("expected native error was not raised")
                    result.update(status="PASS", outcome="expected-native-error", bindings=len(bindings),
                                  sqlUTF8Bytes=len(sql.encode("utf-8")))
                    report["fixtures"].append(result)
                    continue
                if fixture["id"] == "f2b-recursive-cte":
                    callbacks = [0]
                    def bounded_progress():
                        callbacks[0] += 1
                        return int(callbacks[0] > 100)
                    connection.set_progress_handler(bounded_progress, 1000)
                    try:
                        oracle = connection.execute(reference_sql, reference_bindings).fetchall()
                        actual = connection.execute(sql, bindings).fetchall()
                    finally:
                        connection.set_progress_handler(None, 0)
                    result["nativeVMBudget"] = "100 callbacks at 1000 VM instructions each across both queries"
                else:
                    oracle = connection.execute(reference_sql, reference_bindings).fetchall()
                    actual = connection.execute(sql, bindings).fetchall()
                if exact(oracle) != exact(expected):
                    raise AssertionError("independent reference SQL disagrees with explicit expected rows")
                if exact(actual) != exact(expected):
                    raise AssertionError("emitted SQL disagrees with native reference/expected rows")
                if fixture["id"] in ("index-canonical", "index-reversed"):
                    plan = [row[3] for row in connection.execute("EXPLAIN QUERY PLAN " + sql, bindings)]
                    has_index = any("USING INDEX expression_xy" in detail for detail in plan)
                    if has_index != (fixture["id"] == "index-canonical"):
                        raise AssertionError("expression-index structure was not preserved")
                    result["plan"] = plan
                result.update(status="PASS", rows=len(actual), bindings=len(bindings), sqlUTF8Bytes=len(sql.encode("utf-8")))
            except Exception as error:
                result["error"] = f"{type(error).__name__}: {error}"
            report["fixtures"].append(result)
        report["passed"] = sum(result["status"] == "PASS" for result in report["fixtures"])
        report["expectedNativeErrors"] = sum(result.get("outcome") == "expected-native-error" for result in report["fixtures"])
        report["failed"] = len(report["fixtures"]) - report["passed"]
        held = sum(result["status"] == "HOLD" for result in report["fixtures"])
        vector_held = any(result["status"] == "HOLD" and result["id"].startswith("gext-vector-") for result in report["fixtures"])
        report["sqliteVectorProvider"] = ("HOLD: SQLite-Vector extension not supplied" if vector_held else
                                          f"PASS: SQLite-Vector 1.2.0 loaded only on disposable oracle connections; extension SHA-256 {hashlib.sha256(SQLITE_VECTOR_EXTENSION.read_bytes()).hexdigest()}")
        report["engineOptions"] = {option: connection.execute("SELECT sqlite_compileoption_used(?)", (option,)).fetchone()[0] == 1
                                   for option in ("ENABLE_MATH_FUNCTIONS", "ENABLE_PERCENTILE", "ENABLE_RTREE")}
        report["status"] = "PASS" if report["failed"] == 0 else ("HOLD" if report["failed"] == held else "FAIL")
        exit_code = 0 if report["status"] == "PASS" else 1
        connection.close()
    except Exception as error:
        report["status"] = "HOLD" if str(report.get("fts5Capability", "")).startswith("HOLD:") else "FAIL"
        report["error"] = f"{type(error).__name__}: {error}"
        if isinstance(error, subprocess.CalledProcessError) and error.stderr:
            report["producerError"] = error.stderr.decode() if isinstance(error.stderr, bytes) else error.stderr
        if isinstance(error, subprocess.CalledProcessError) and error.stdout:
            report["producerOutput"] = error.stdout.decode() if isinstance(error.stdout, bytes) else error.stdout
    serialized = json.dumps(report, indent=2, ensure_ascii=False) + "\n"
    if arguments.output:
        arguments.output.write_text(serialized, encoding="utf-8")
    print(serialized, end="")
    return exit_code


if __name__ == "__main__":
    sys.exit(main())
