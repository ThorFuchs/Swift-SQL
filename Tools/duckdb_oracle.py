#!/usr/bin/env python3
"""Run the queries that Swift-SQL emits for DuckDB in a real DuckDB.

Every query fixture with listed rows is either refused by the DuckDB rules or must
return exactly the rows that real SQLite returned in sqlite_oracle.py. A Boolean counts
as 1 or 0. KNOWN lists the few cases that the rules cannot recognize. Needs `pip install duckdb==2.0.1`.
"""
import argparse
import hashlib
import json
import sys
from pathlib import Path

import duckdb

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "Tools"))
import sqlite3  # noqa: E402

import sqlite_oracle as oracle  # noqa: E402

VERSION = "2.0.1"
# The rules cannot see these: DuckDB must stop with this error, or return this other result.
KNOWN = {
    "f2d-fts5-equality": "Table with name docs_fts does not exist",
    "f2b-query-compound-scalar": "More than one row returned by a subquery",
    "parameter-order": "Parameter not supported in ORDER BY clause",
    # Text bound against a number column. SQLite's unary plus takes the column's affinity away.
    "affinity": [(1, 1), (0, 0)],
}
TYPES = {"INTEGER": "BIGINT", "TEXT": "VARCHAR"}


def quoted(name):
    return '"' + name.replace('"', '""') + '"'


def connect():
    """A DuckDB with the tables of the SQLite oracle and no way to load extensions."""
    source = sqlite3.connect(":memory:")
    oracle.setup(source)
    target = duckdb.connect(config={"autoinstall_known_extensions": False, "autoload_known_extensions": False})
    for (name,) in source.execute("SELECT name FROM sqlite_schema WHERE type='table'").fetchall():
        columns = [(row[1], TYPES[row[2]]) for row in source.execute(f"PRAGMA table_info({quoted(name)})")]
        target.execute(f"CREATE TABLE {quoted(name)} ({', '.join(quoted(column) + ' ' + kind for column, kind in columns)})")
        for row in source.execute(f"SELECT * FROM {quoted(name)}"):
            target.execute(f"INSERT INTO {quoted(name)} VALUES ({','.join('?' * len(row))})", row)
    return target


def comparable(rows):
    return [tuple(oracle.exact(int(value) if isinstance(value, bool) else value) for value in row) for row in rows]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixtures", type=Path, required=True, help="JSON printed by `swift run SQLOracleFixtures`")
    parser.add_argument("--output", type=Path)
    arguments = parser.parse_args()
    if duckdb.__version__ != VERSION:
        raise SystemExit(f"needs DuckDB {VERSION}, found {duckdb.__version__}")
    payload = arguments.fixtures.read_bytes()
    reference = oracle.reference_cases()
    connection = connect()
    cases = []
    for fixture in json.loads(payload)["fixtures"]:
        output, expected = fixture.get("duckDB"), reference[fixture["id"]][2]
        if output is None or "refused" not in output and not isinstance(expected, list):
            continue
        case = {"id": fixture["id"]}
        if "refused" in output:
            case.update(status="REFUSED", reason=output["refused"])
        else:
            case["sql"] = output["sql"]
            bindings = {str(index): oracle.decode_binding(value) for index, value in enumerate(output["bindings"], 1)}
            known = KNOWN.get(fixture["id"])
            try:
                rows = connection.execute(output["sql"], bindings or None).fetchall()
                if comparable(rows) == comparable(expected):
                    case["status"] = "PASS"
                else:
                    as_known = isinstance(known, list) and comparable(rows) == comparable(known)
                    case.update(status="KNOWN" if as_known else "FAIL", expected=repr(expected), actual=repr(rows))
            except duckdb.Error as error:
                as_known = isinstance(known, str) and known in str(error)
                case.update(status="KNOWN" if as_known else "FAIL", error=str(error).splitlines()[0])
        cases.append(case)
    counts = {status: sum(case["status"] == status for case in cases) for status in ("PASS", "KNOWN", "REFUSED", "FAIL")}
    report = {
        "format": "swift-sql-duckdb-oracle-v1",
        "status": "PASS" if counts["PASS"] and counts["KNOWN"] == len(KNOWN) and not counts["FAIL"] else "FAIL",
        "duckdb": duckdb.__version__,
        "fixtureSHA256": hashlib.sha256(payload).hexdigest(),
        "counts": counts,
        "cases": sorted(cases, key=lambda case: case["id"]),
    }
    if arguments.output:
        arguments.output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    print(report["status"], counts)
    for case in cases:
        if case["status"] == "FAIL":
            print(json.dumps(case, ensure_ascii=False))
    return report["status"] != "PASS"


if __name__ == "__main__":
    sys.exit(main())
