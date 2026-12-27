#!/usr/bin/env python3
"""Run the SQL that Swift-SQL emits for SQLite in Apache DataFusion, unchanged.

Every query fixture of Tools/OracleFixtures with a listed result runs once in
DataFusion. The rows are compared with the results that real SQLite returned in
Tools/sqlite_oracle.py. This measures an overlap; it does not admit a dialect.
"""
import argparse
import collections
import concurrent.futures
import hashlib
import json
import multiprocessing
import os
import platform
import re
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools"))
import sqlite_oracle as oracle  # noqa: E402

ARROW_TYPES = {"INTEGER": "int64", "TEXT": "string"}
TIMEOUT_SECONDS = 30

# Everyday expressions that no single fixture isolates, in the spelling the emitter uses.
# SQLite runs them here too, so both columns of the report are measured.
PROBES = [
    ("probe-like-case", "SELECT (?1 LIKE ?2)", ["Swift", "swift"]),
    ("probe-division-by-zero", "SELECT (?1 / ?2)", [1, 0]),
    ("probe-integer-division", "SELECT (?1 / ?2)", [7, 2]),
    ("probe-integer-overflow", "SELECT (?1 + ?2)", [2**63 - 1, 1]),
    ("probe-average", 'SELECT avg("n") FROM "sort_numbers"', []),
    ("probe-sum-without-rows", 'SELECT sum("n") FROM "sort_numbers" WHERE ("n" > ?1)', [9]),
    ("probe-sort-with-null", 'SELECT "a" FROM "typed" ORDER BY "a"', []),
    ("probe-text-number-equality", 'SELECT "n" FROM "sort_numbers" WHERE ("n" = ?1)', ["2"]),
    ("probe-length-unicode", "SELECT length(?1)", ["é👋"]),
    ("probe-concatenate-number", "SELECT (?1 || ?2)", ["a", 1]),
    ("probe-blob", "SELECT ?1", [b"\x00\xff"]),
    ("probe-boolean-filter", 'SELECT "n" FROM "sort_numbers" WHERE (("n" > ?1) AND ("n" IN (?2, ?3))) ORDER BY "n"', [0, 1, 2]),
    ("probe-limit-offset", 'SELECT "n" FROM "sort_numbers" ORDER BY "n" LIMIT ?1 OFFSET ?2', [1, 1]),
    ("probe-ungrouped-column", 'SELECT "category", "size" FROM "documents" GROUP BY "category"', []),
]


def tables():
    """Read the schema and rows of the SQLite oracle's query tables."""
    connection = sqlite3.connect(":memory:")
    oracle.setup(connection)
    names = [row[0] for row in connection.execute("SELECT name FROM sqlite_schema WHERE type='table' ORDER BY name")]
    result = {}
    for name in names:
        quoted = '"' + name.replace('"', '""') + '"'
        columns = [(row[1], ARROW_TYPES[row[2]]) for row in connection.execute(f"PRAGMA table_info({quoted})")]
        result[name] = (columns, connection.execute(f"SELECT * FROM {quoted}").fetchall())
    connection.close()
    return result


def run(sql, bindings, seed, settings, queue):
    import datafusion
    import pyarrow

    try:
        context = datafusion.SessionContext()
        for name, value in settings.items():
            context.sql(f"SET datafusion.sql_parser.{name}='{value}'").collect()
        for name, (columns, rows) in seed.items():
            schema = pyarrow.schema([(column, getattr(pyarrow, kind)()) for column, kind in columns])
            arrays = [pyarrow.array([row[index] for row in rows], type=schema.field(index).type) for index in range(len(columns))]
            context.register_record_batches('"' + name.replace('"', '""') + '"',
                                            [[pyarrow.RecordBatch.from_arrays(arrays, schema=schema)]])
        parameters = {str(index): value for index, value in enumerate(bindings, 1)}
        frame = context.sql(sql, param_values=parameters) if parameters else context.sql(sql)
        rows = []
        for batch in frame.collect():
            rows += zip(*[column.to_pylist() for column in batch.columns])
        queue.put(("rows", [tuple(row) for row in rows]))
    except BaseException as error:  # a Rust panic is not an Exception
        queue.put(("error", f"{type(error).__name__}: {error}".splitlines()[0][:300]))


# The first reason DataFusion gives. A fixture can hold several unsupported forms.
REASONS = [
    ("function or table function missing", r"Invalid function|table function '.*' not found"),
    ("table or schema not provided by this comparison", r"table '.*' not found"),
    ("syntax not parsed", r"ParserError"),
    ("operator or expression not implemented", r"not implemented"),
    ("equal column names in one result", r"unique expression names"),
    ("number used as a condition", r"non-boolean predicate"),
    ("type of a value or NULL not known", r"Cannot infer common|has type Null"),
    ("SQLite rowid", r"No field named rowid"),
]


def reason(error):
    return next((name for name, pattern in REASONS if re.search(pattern, error)), "other rule")


def tagged(value):
    return (type(value).__name__, repr(value))


def loose(value):
    """Ignore the difference between a Boolean, an integer and a whole real."""
    return ("number", float(value)) if isinstance(value, (bool, int, float)) else tagged(value)


def classify(actual, expected):
    def convert(rows, function):
        return [tuple(function(value) for value in row) for row in rows]
    if convert(actual, tagged) == convert(expected, tagged):
        return "same"
    if sorted(convert(actual, tagged)) == sorted(convert(expected, tagged)):
        return "sameRowsOtherOrder"
    if sorted(convert(actual, loose)) == sorted(convert(expected, loose)):
        return "sameValuesOtherType"
    return "different"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixtures", type=Path, required=True, help="JSON printed by `swift run SQLOracleFixtures`")
    parser.add_argument("--dialect", default="generic", help="DataFusion's SQL parser dialect")
    parser.add_argument("--null-ordering", default="nulls_max", help="DataFusion's place for NULL; nulls_min is SQLite's")
    parser.add_argument("--output", type=Path, required=True)
    arguments = parser.parse_args()

    import datafusion
    import pyarrow

    payload = arguments.fixtures.read_bytes()
    emitted = {fixture["id"]: fixture for fixture in json.loads(payload)["fixtures"]}
    reference = oracle.reference_cases()
    if set(emitted) != set(reference):
        raise SystemExit("fixtures and reference results differ")
    seed = tables()
    settings = {"dialect": arguments.dialect, "default_null_ordering": arguments.null_ordering}
    selected = [(identifier, fixture["sql"], [oracle.decode_binding(value) for value in fixture["bindings"]], reference[identifier][2])
                for identifier, fixture in emitted.items() if isinstance(reference[identifier][2], list)]
    connection = sqlite3.connect(":memory:")
    oracle.setup(connection)
    probes = [(identifier, sql, bindings, connection.execute(re.sub(r"\?\d+", "?", sql), bindings).fetchall())
              for identifier, sql, bindings in PROBES]

    def compare(item):
        # One process per case, because a Rust panic or an endless query must not affect the others.
        identifier, sql, bindings, expected = item
        queue = multiprocessing.Queue()
        process = multiprocessing.Process(target=run, args=(sql, bindings, seed, settings, queue))
        process.start()
        try:
            kind, value = queue.get(timeout=TIMEOUT_SECONDS)
        except Exception:
            kind, value = "error", f"no result within {TIMEOUT_SECONDS} s"
        process.join(5)
        if process.is_alive():
            process.kill()
        case = {"id": identifier, "sql": sql}
        if kind == "error":
            case.update(outcome="refused", reason=reason(value), error=value)
        else:
            case["outcome"] = classify(value, expected)
            if case["outcome"] != "same":
                case.update(sqlite=repr(expected), datafusion=repr(value))
        return case

    with concurrent.futures.ThreadPoolExecutor(os.cpu_count() or 1) as pool:
        cases = list(pool.map(compare, selected))
        probed = list(pool.map(compare, probes))
    report = {
        "format": "swift-sql-datafusion-feasibility-v1",
        "datafusion": datafusion.__version__,
        "pyarrow": pyarrow.__version__,
        "sqlite": sqlite3.sqlite_version,
        "settings": settings,
        "platform": platform.system() + " " + platform.machine(),
        "fixtureSHA256": hashlib.sha256(payload).hexdigest(),
        "fixturesNotRun": len(emitted) - len(cases),
        "summary": dict(sorted(collections.Counter(case["outcome"] for case in cases).items())),
        "refusals": dict(collections.Counter(case["reason"] for case in cases if "reason" in case).most_common()),
        "probes": probed,
        "cases": sorted(cases, key=lambda case: case["id"]),
    }
    arguments.output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    print(len(cases), report["summary"], collections.Counter(case["outcome"] for case in probed))


if __name__ == "__main__":
    multiprocessing.set_start_method("spawn")
    main()
