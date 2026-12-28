#!/usr/bin/env python3
"""Reproducible F1 and admitted F2A/F2B subset compiler, safety and native-SQL checks.

This verifies the implemented subset. It does not admit Apple/WASI targets,
consumer execution adapters, unimplemented grammar, or a release.
Only the output directory receives evidence; no source/manifest is rewritten.
"""

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
STRICT = ["-Xswiftc", "-strict-concurrency=complete", "-Xswiftc", "-strict-memory-safety",
          "-Xswiftc", "-Werror", "-Xswiftc", "StrictMemorySafety"]
COMPILER_STRICT = ["-swift-version", "6", "-strict-concurrency=complete", "-strict-memory-safety",
                   "-Werror", "StrictMemorySafety"]


def source_hashes():
    paths = [ROOT / "Package.swift", ROOT / "Tests/CompileFail/manifest.json",
             ROOT / "Specification/F1-FUNCTIONS.json", ROOT / "Specification/F2A-FUNCTIONS.json", ROOT / "Specification/F2A-FEATURES.json",
             ROOT / "Specification/Swift-SQL-F2A.html", ROOT / "Specification/F2B-FEATURES.json",
             ROOT / "Specification/Swift-SQL-F2B.html", ROOT / "Specification/F2C-FEATURES.json",
             ROOT / "Specification/Swift-SQL-F2C.html", ROOT / "Specification/F2D-FEATURES.json",
             ROOT / "Specification/Swift-SQL-F2D.html", ROOT / "Specification/F3A-FEATURES.json",
             ROOT / "Specification/Swift-SQL-F3A.html", ROOT / "Specification/F3B-FEATURES.json", ROOT / "Specification/Swift-SQL-F3B.html",
             ROOT / "Specification/F3C-FEATURES.json", ROOT / "Specification/Swift-SQL-F3C.html",
             ROOT / "Specification/GEXT-FEATURES.json", ROOT / "Specification/Swift-SQL-GEXT.html"]
    for folder in ("Sources", "Tests", "Tools", "Adapters"):
        paths.extend(p for p in (ROOT / folder).rglob("*") if p.is_file() and p.suffix in (".swift", ".py") and not any(part.startswith(".") or part == "__pycache__" for part in p.relative_to(ROOT).parts))
    return {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(paths)}


OPTIONAL_DEPENDENCY_TRAITS = {"swift-sqlite": "SQLiteAdapter"}
OPTIONAL_DEPENDENCY_TARGETS = {"SQLSQLiteAdapter", "SQLSQLiteAdapterTests", "SQLSQLiteResults", "SQLSQLiteResultsTests"}


def check_trait_gated_dependencies(manifest):
    """Admit a declared dependency only when no default trait enables it and every
    use is a product reference conditioned on its registered opt-in trait."""
    defaults = [t for t in manifest.get("traits", []) if t["name"] == "default"]
    if any(t.get("enabledTraits") for t in defaults):
        raise RuntimeError("default traits must stay empty")
    declared = {}
    for dependency in manifest["dependencies"]:
        kind, details = next(iter(dependency.items()))
        identity = details[0]["identity"]
        if kind != "sourceControl" or identity not in OPTIONAL_DEPENDENCY_TRAITS:
            raise RuntimeError(f"unregistered package dependency: {identity}")
        declared[identity] = OPTIONAL_DEPENDENCY_TRAITS[identity]
    for target in manifest["targets"]:
        for dependency in target["dependencies"]:
            if "product" not in dependency:
                continue
            _, package, _, condition = dependency["product"]
            identity = package.lower()
            trait = declared.get(identity)
            traits = (condition or {}).get("traits") or []
            if trait is None or traits != [trait] or target["name"] not in OPTIONAL_DEPENDENCY_TARGETS:
                raise RuntimeError(f"{target['name']} uses {package} outside its opt-in trait")
    return [{"identity": identity, "trait": trait, "defaultResolved": False}
            for identity, trait in sorted(declared.items())]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--swift", default=shutil.which("swift"))
    parser.add_argument("--require-swift-version", default="6.4.2")
    parser.add_argument("--require-sqlite-version")
    parser.add_argument("--oracle-python", default=sys.executable,
                        help="Python interpreter whose sqlite3 module supplies the native oracle")
    parser.add_argument("--sqlite-library-dir", type=Path, help="Optional task-local native oracle library directory")
    parser.add_argument("--sqlite-vector-extension", type=Path,
                        help="Test-only SQLite-Vector 1.2.0 extension from Tools/build_sqlite_vector_oracle.py; without it vector fixtures HOLD")
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args()
    output = args.output_dir.resolve()
    output.mkdir(parents=True, exist_ok=True)
    report = {"format": "swift-sql-f1-qualification-v1", "status": "FAIL",
              "scope": "implemented F1 subset and explicitly admitted F2A/F2B/F2C/F2D/F3A/F3B/F3C/G-EXT forms; native host and exact compiler recorded",
              "recordedAtUTC": datetime.now(timezone.utc).isoformat(), "steps": [],
              "sourceSHA256": source_hashes(),
              "notAdmitted": ["Apple SDK/deployment targets", "WASI", "consumer adapters", "full SQL grammar", "release"]}
    # Swift selects its driver mode from argv[0]; resolving the swift symlink
    # to swift-driver would make even --version fail.
    swift = os.path.abspath(shutil.which(args.swift) or args.swift) if args.swift else None
    toolchain = str(Path(swift).parent.parent) if swift else ""

    def run(label, command, *, env=None, expect=0, timeout=300):
        started = time.monotonic()
        result = subprocess.run(command, cwd=ROOT, text=True, capture_output=True, timeout=timeout, env=env)
        text = (result.stdout + result.stderr).replace(str(ROOT), "<repo>")
        if toolchain:
            text = text.replace(toolchain, "<toolchain>")
        (output / (label + ".log")).write_text(text, encoding="utf-8")
        entry = {"name": label, "exitCode": result.returncode, "seconds": round(time.monotonic() - started, 3)}
        report["steps"].append(entry)
        if expect is not None and result.returncode != expect:
            raise RuntimeError(f"{label}: exit {result.returncode}; see {label}.log")
        return result

    try:
        if not swift:
            raise RuntimeError("Swift unavailable; provide --swift")
        compiler = str(Path(swift).with_name("swiftc"))
        version = run("compiler-version", [swift, "--version"]).stdout.strip()
        report["swiftVersion"] = version
        if not re.search(r"Swift version " + re.escape(args.require_swift_version) + r"(?:\s|$)", version):
            raise RuntimeError("actual Swift compiler does not match the requested qualification pin")
        target = json.loads(run("target-info", [compiler, "-print-target-info"]).stdout)
        report["target"] = target["target"]
        manifest = json.loads(run("package-manifest", [swift, "package", "dump-package"]).stdout)
        report["optionalDependencies"] = check_trait_gated_dependencies(manifest)
        core = next(t for t in manifest["targets"] if t["name"] == "SQL")
        if core["dependencies"] or "unsafeFlags" in json.dumps(core.get("settings", [])):
            raise RuntimeError("core dependency or unsafe-flag contract violated")
        graph = json.loads(run("package-graph", [swift, "package", "show-dependencies", "--format", "json"]).stdout)
        if graph.get("dependencies"):
            raise RuntimeError("resolved package graph is not empty")
        report["externalDependencies"] = 0
        signatures = json.loads((ROOT / "Specification/F1-FUNCTIONS.json").read_text())
        entries = signatures["functions"]
        f2a_signatures = json.loads((ROOT / "Specification/F2A-FUNCTIONS.json").read_text())
        f2a_entries = f2a_signatures["functions"]
        source = (ROOT / "Sources/SQL/Syntax/Expression.swift").read_text()
        function_enum = source.split("public enum SQLFunction:", 1)[1].split("/// The exact lowercase SQL spelling", 1)[0]
        case_lines = [line.strip() for line in function_enum.splitlines() if line.strip().startswith("case ")]
        parsed_cases = [re.fullmatch(r"case\s+([A-Za-z][A-Za-z0-9]*)", line) for line in case_lines]
        if not case_lines or any(case is None for case in parsed_cases):
            raise RuntimeError("SQLFunction declaration changed; update the signature ledger validator")
        actual_cases = [case.group(1) for case in parsed_cases]
        registered_cases = [entry["case"] for entry in entries + f2a_entries]
        if not actual_cases or len(registered_cases) != len(set(registered_cases)) or set(registered_cases) != set(actual_cases):
            raise RuntimeError("Function ledgers must register each SQLFunction case exactly once")
        if f2a_signatures["profile"] != "SQLiteProfile.f2a" or f2a_signatures["feature"] != "scalarFunctions":
            raise RuntimeError("F2A function ledger has an unexpected profile or feature")
        report["f1FunctionSignatures"] = {"registered": len(entries), "scope": signatures["scope"]}
        report["f2aFunctionSignatures"] = {"registered": len(f2a_entries), "scope": f2a_signatures["scope"]}
        f2b = json.loads((ROOT / "Specification/F2B-FEATURES.json").read_text())
        if (f2b["profile"] != "SQLiteProfile.f2b" or f2b["sqliteProfileVersion"] != "3.54.1"
                or f2b["tableIndex"]["feature"] != "tableIndex"
                or f2b["tableIndex"]["forms"] != ["INDEXED BY", "NOT INDEXED"]):
            raise RuntimeError("F2B index feature ledger differs from the admitted profile")
        joins = f2b["extendedJoins"]
        source_select = (ROOT / "Sources/SQL/Syntax/Select.swift").read_text()
        join_enum = source_select.split("public enum JoinKind:", 1)[1].split("/// The constraint associated", 1)[0]
        join_spellings = re.findall(r'^\s*case\s+\w+\s*=\s*"([^"]+)"', join_enum, re.M)
        expected_joins = ["LEFT OUTER JOIN", "RIGHT JOIN", "RIGHT OUTER JOIN", "FULL JOIN", "FULL OUTER JOIN",
                          "NATURAL JOIN", "NATURAL LEFT JOIN", "NATURAL RIGHT JOIN", "NATURAL FULL JOIN"]
        comma = ["f2b-comma-from", "f2b-comma-left-join", "f2b-comma-right-join", "f2b-comma-derived", "f2b-comma-json-each"]
        groups = ["f2b-group-left-join", "f2b-group-comma", "f2b-group-nested"]
        if (joins["feature"] != "extendedJoins" or joins["constrained"] + joins["natural"] != expected_joins
                or any(join_spellings.count(spelling) != 1 for spelling in expected_joins + [","])
                or joins["comma"] != {"rule": "F2B-Q19", "constraint": "none", "nativeCases": comma}
                or joins["group"] != {"rule": "F2B-Q20", "nativeCases": groups}):
            raise RuntimeError("F2B join feature ledger differs from its declared vocabulary")
        subqueries = f2b["expressionSubqueries"]
        if subqueries["feature"] != "expressionSubqueries" or subqueries["forms"] != ["scalar", "EXISTS", "NOT EXISTS", "IN (SELECT)", "NOT IN (SELECT)", "row IN (SELECT)", "row NOT IN (SELECT)"]:
            raise RuntimeError("F2B expression-subquery ledger differs from the admitted forms")
        derived = f2b["derivedSources"]
        if (derived["feature"] != "derivedSources" or derived["forms"] != ["FROM (SELECT) AS alias", "JOIN (SELECT) AS alias"]
                or derived["joinRule"] != "F2B-Q07"):
            raise RuntimeError("F2B derived-source ledger differs from the admitted forms")
        compound = f2b["compoundSelect"]
        compound_source = (ROOT / "Sources/SQL/Syntax/CompoundSelect.swift").read_text()
        declared_compounds = re.findall(r'^\s*case\s+\w+\s*=\s*"([^"]+)"', compound_source, re.M)
        expected_compounds = ["UNION", "UNION ALL", "INTERSECT", "EXCEPT"]
        if (compound["feature"] != "compoundSelect" or compound["operators"] != expected_compounds
                or declared_compounds != expected_compounds or compound["rule"] != "F2B-Q08"
                or compound["orderingRule"] != "F2B-Q09" or compound["valuesRule"] != "F2B-Q13"):
            raise RuntimeError("F2B compound ledger differs from its declared vocabulary")
        values = f2b["valuesQuery"]
        if (values["feature"] != "valuesQuery" or values["rule"] != "F2B-Q10" or values["fromRule"] != "F2B-Q11"
                or values["joinRule"] != "F2B-Q12"
                or values["nativeCases"] != ["f2b-values", "f2b-values-null", "f2b-values-from", "f2b-values-join"]):
            raise RuntimeError("F2B VALUES ledger differs from its admitted scope")
        with_select = f2b["withSelect"]
        if (with_select["feature"] != "withSelect" or with_select["rule"] != "F2B-Q14"
                or with_select["forms"] != ["WITH", "WITH RECURSIVE", "MATERIALIZED", "NOT MATERIALIZED"]
                or with_select["bodyShapes"] != ["SELECT", "compound", "VALUES", "WITH query"]
                or with_select["mainShapes"] != ["SELECT", "compound", "VALUES"] or with_select["mainRule"] != "F2B-Q17"
                or with_select["nativeCases"] != ["f2b-recursive-cte", "f2b-cte-materialization", "f2b-with-compound-main", "f2b-with-values-main"]):
            raise RuntimeError("F2B WITH ledger differs from its admitted scope")
        common = f2b["commonQuery"]
        if (common["rule"] != "F2B-Q15" or common["withRule"] != "F2B-Q16" or common["forms"] != ["SELECT", "compound", "VALUES", "WITH query"]
                or common["roles"] != ["scalar", "EXISTS", "IN", "row IN", "FROM", "JOIN", "CTE body"]
                or common["nativeCases"] != ["f2b-query-compound-in", "f2b-query-compound-scalar", "f2b-query-compound-from", "f2b-query-compound-join", "f2b-nested-with-scalar", "f2b-nested-with-from"]):
            raise RuntimeError("F2B common-query ledger differs from its admitted scope")
        explain = f2b["explain"]
        explain_source = (ROOT / "Sources/SQL/Syntax/Explain.swift").read_text()
        if (explain["feature"] != "explain" or explain["rule"] != "F2B-Q18" or explain["resultType"] != "RenderedSQL"
                or explain["modes"] != ["EXPLAIN QUERY PLAN", "EXPLAIN"] or re.findall(r'^\s*case\s+\w+\s*=\s*"([^"]+)"', explain_source, re.M) != explain["modes"]
                or explain["statements"] != ["query", "insert", "update", "delete"] or re.findall(r"^\s*case\s+(\w+)\(\w+\)$", explain_source, re.M) != explain["statements"]
                or explain["nativeCases"] != ["f2b-explain-plan-index", "f2b-explain-program", "f2b-explain-insert", "f2b-explain-update", "f2b-explain-delete", "f2b-explain-missing-table"]):
            raise RuntimeError("F2B EXPLAIN ledger differs from its admitted scope")
        report["f2bFeatures"] = {"tableIndexForms": f2b["tableIndex"]["forms"], "extendedJoinForms": expected_joins,
                                 "expressionSubqueries": subqueries["forms"],
                                 "derivedSources": derived["forms"],
                                 "compoundOperators": expected_compounds,
                                 "valuesShape": values["shape"],
                                 "withForms": with_select["forms"],
                                 "commonQueryRoles": common["roles"],
                                 "explain": explain,
                                 "scope": f2b["scope"]}
        f2c = json.loads((ROOT / "Specification/F2C-FEATURES.json").read_text())
        aggregate = f2c["aggregateFilter"]
        aggregate_enum = source.split("public enum AggregateFunction:", 1)[1].split("/// A bounded aggregate-call role", 1)[0]
        aggregate_cases = re.findall(r'^\s*case\s+(\w+)\s*$', aggregate_enum, re.M)
        registered_aggregates = aggregate["functions"]
        expected_aggregates = [{"case": "count", "sql": "count"}, {"case": "sum", "sql": "sum"},
                               {"case": "total", "sql": "total"}, {"case": "average", "sql": "avg"},
                               {"case": "minimum", "sql": "min"}, {"case": "maximum", "sql": "max"}]
        if (f2c["profile"] != "SQLiteProfile.f2c" or f2c["sqliteProfileVersion"] != "3.54.1"
                or aggregate["feature"] != "aggregateFilter" or aggregate["rule"] != "F2C-A01"
                or registered_aggregates != expected_aggregates
                or aggregate_cases != [entry["case"] for entry in expected_aggregates]):
            raise RuntimeError("F2C aggregate FILTER ledger differs from its declared vocabulary")
        string_aggregates = f2c["stringAggregates"]
        string_source = source.split("public enum StringAggregateFunction:", 1)[1].split("/// A bounded aggregate-call role", 1)[0]
        string_cases = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', string_source, re.M)]
        expected_strings = [{"case": "groupConcat", "sql": "group_concat", "arities": [1, 2], "distinctArities": [1]},
                            {"case": "stringAggregate", "sql": "string_agg", "arities": [2], "distinctArities": []}]
        if (string_aggregates["feature"] != "stringAggregates" or string_aggregates["rule"] != "F2C-A02"
                or string_aggregates["functions"] != expected_strings
                or string_cases != [{"case": item["case"], "sql": item["sql"]} for item in expected_strings]
                or string_aggregates["nativeCases"] != ["f2c-string-aggregates", "f2c-string-aggregate-windows"]):
            raise RuntimeError("F2C string aggregate ledger differs from its declared signatures")
        aggregate_ordering = f2c["aggregateOrdering"]
        if (aggregate_ordering["feature"] != "aggregateOrdering" or aggregate_ordering["rule"] != "F2C-A03"
                or aggregate_ordering["forms"] != ["argument-bearing typed aggregate ORDER BY expression list", "optional DISTINCT where admitted", "optional FILTER"]
                or aggregate_ordering["rejected"] != ["count(*) ORDER BY", "aggregate ORDER BY in window calls"]
                or aggregate_ordering["nativeCases"] != ["f2c-aggregate-ordering", "f2c-aggregate-ordering-null"]
                or "public func ordered(by terms: [WindowOrdering])" not in source):
            raise RuntimeError("F2C aggregate ordering ledger differs from its declared forms")
        windows = f2c["inlineWindows"]
        expected_windows = [{"case": "rowNumber", "sql": "row_number"},
                            {"case": "rank", "sql": "rank"}, {"case": "denseRank", "sql": "dense_rank"},
                            {"case": "percentRank", "sql": "percent_rank"},
                            {"case": "cumulativeDistribution", "sql": "cume_dist"}]
        window_source = (ROOT / "Sources/SQL/Syntax/Window.swift").read_text()
        zero_argument_source = window_source.split("/// Fixed argument forms", 1)[0]
        window_cases = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', zero_argument_source, re.M)]
        if (windows["feature"] != "inlineWindows" or windows["rule"] != "F2C-W01"
                or windows["functions"] != expected_windows or window_cases != expected_windows
                or windows["nativeCases"] != ["f2c-inline-windows"] or windows["additionalRule"] != "F2C-W02"):
            raise RuntimeError("F2C inline window ledger differs from its declared vocabulary")
        if windows["ntile"] != {"arity": 1, "rule": "F2C-W03", "nativeCases": ["f2c-inline-windows", "f2c-ntile-invalid"]}:
            raise RuntimeError("F2C ntile ledger differs from its declared vocabulary")
        value_calls = windows["valueCalls"]
        expected_value_calls = [
            {"case": "lag", "sql": "lag", "arity": 1}, {"case": "lagOffset", "sql": "lag", "arity": 2},
            {"case": "lagDefault", "sql": "lag", "arity": 3}, {"case": "lead", "sql": "lead", "arity": 1},
            {"case": "leadOffset", "sql": "lead", "arity": 2}, {"case": "leadDefault", "sql": "lead", "arity": 3},
            {"case": "firstValue", "sql": "first_value", "arity": 1}, {"case": "lastValue", "sql": "last_value", "arity": 1},
            {"case": "nthValue", "sql": "nth_value", "arity": 2},
        ]
        value_source = window_source.split("public enum WindowValueCall:", 1)[1].split("var sqlName:", 1)[0]
        value_cases = [(name, len(args.split(","))) for name, args in re.findall(r'^\s*case\s+(\w+)\(([^)]*)\)', value_source, re.M)]
        if (value_calls["rule"] != "F2C-W04" or value_calls["forms"] != expected_value_calls
                or value_cases != [(item["case"], item["arity"]) for item in expected_value_calls]
                or value_calls["nativeCases"] != ["f2c-window-values", "f2c-window-offset-arities", "f2c-nth-invalid"]):
            raise RuntimeError("F2C window value ledger differs from its declared signatures")
        frames = windows["frames"]
        unit_source = window_source.split("public enum WindowFrameUnit:", 1)[1].split("/// One structured window frame boundary", 1)[0]
        exclusion_source = window_source.split("public enum WindowFrameExclusion:", 1)[1].split("/// A bounded explicit frame", 1)[0]
        unit_spellings = re.findall(r'^\s*case\s+\w+\s*=\s*"([^"]+)"', unit_source, re.M)
        exclusion_spellings = re.findall(r'^\s*case\s+\w+\s*=\s*"([^"]+)"', exclusion_source, re.M)
        if (frames["feature"] != "windowFrames" or frames["rule"] != "F2C-W05"
                or frames["units"] != ["ROWS", "RANGE", "GROUPS"] or unit_spellings != frames["units"]
                or frames["exclusions"] != ["NO OTHERS", "CURRENT ROW", "GROUP", "TIES"] or exclusion_spellings != frames["exclusions"]
                or frames["boundaries"] != ["UNBOUNDED PRECEDING", "expression PRECEDING", "CURRENT ROW", "expression FOLLOWING", "UNBOUNDED FOLLOWING"]
                or frames["nativeCases"] != ["f2c-window-frames", "f2c-frame-exclusions", "f2c-frame-invalid-offset"]):
            raise RuntimeError("F2C frame ledger differs from its declared vocabulary")
        named = windows["namedWindows"]
        if (named["feature"] != "namedWindows" or named["rule"] != "F2C-W06"
                or named["forms"] != ["WINDOW name AS (specification)", "OVER name", "OVER (base specification)"]
                or named["referenceRoles"] != ["zero-argument window", "ntile", "positional window", "aggregate", "filtered aggregate"]
                or named["nativeCases"] != ["f2c-named-windows", "f2c-named-window-missing", "f2c-named-window-override"]
                or "public struct NamedWindow:" not in window_source
                or "public func windows(_ definitions: [NamedWindow])" not in (ROOT / "Sources/SQL/Syntax/Select.swift").read_text()):
            raise RuntimeError("F2C named-window ledger differs from its declared vocabulary")
        report["f2cFeatures"] = {"aggregateFilterFunctions": expected_aggregates, "stringAggregates": string_aggregates, "aggregateOrdering": aggregate_ordering,
                                 "inlineWindowFunctions": expected_windows, "ntile": windows["ntile"],
                                 "valueCalls": value_calls, "frames": frames, "namedWindows": named, "scope": f2c["scope"]}
        f2d = json.loads((ROOT / "Specification/F2D-FEATURES.json").read_text())
        json_features = f2d["jsonFunctions"]
        expected_json = [
            {"case": "json", "sql": "json", "arity": "1"}, {"case": "jsonb", "sql": "jsonb", "arity": "1"},
            {"case": "valid", "sql": "json_valid", "arity": "1..2"}, {"case": "errorPosition", "sql": "json_error_position", "arity": "1"},
            {"case": "extract", "sql": "json_extract", "arity": "1.."}, {"case": "binaryExtract", "sql": "jsonb_extract", "arity": "1.."},
            {"case": "array", "sql": "json_array", "arity": "0.."}, {"case": "object", "sql": "json_object", "arity": "even 0.."},
            {"case": "binaryArray", "sql": "jsonb_array", "arity": "0.."}, {"case": "binaryObject", "sql": "jsonb_object", "arity": "even 0.."},
        ]
        expected_json_mutation = [
            {"case": "insert", "sql": "json_insert", "arity": "odd 1.."}, {"case": "binaryInsert", "sql": "jsonb_insert", "arity": "odd 1.."},
            {"case": "set", "sql": "json_set", "arity": "odd 1.."}, {"case": "binarySet", "sql": "jsonb_set", "arity": "odd 1.."},
            {"case": "jsonReplace", "sql": "json_replace", "arity": "odd 1.."}, {"case": "binaryReplace", "sql": "jsonb_replace", "arity": "odd 1.."},
            {"case": "remove", "sql": "json_remove", "arity": "1.."}, {"case": "binaryRemove", "sql": "jsonb_remove", "arity": "1.."},
            {"case": "patch", "sql": "json_patch", "arity": "2"}, {"case": "binaryPatch", "sql": "jsonb_patch", "arity": "2"},
            {"case": "type", "sql": "json_type", "arity": "1..2"}, {"case": "arrayLength", "sql": "json_array_length", "arity": "1..2"},
            {"case": "jsonQuote", "sql": "json_quote", "arity": "1"}, {"case": "pretty", "sql": "json_pretty", "arity": "1..2"},
        ]
        json_source = (ROOT / "Sources/SQL/Syntax/JSONFunction.swift").read_text().split("func accepts", 1)[0]
        json_cases = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', json_source, re.M)]
        if (f2d["profile"] != "SQLiteProfile.f2d" or f2d["sqliteProfileVersion"] != "3.54.1"
                or json_features["feature"] != "jsonFunctions" or json_features["rule"] != "F2D-J01"
                or json_features["functions"] != expected_json
                or json_cases != [{"case": item["case"], "sql": item["sql"]} for item in expected_json + expected_json_mutation]
                or json_features["nativeCases"] != ["f2d-json-conversion-validation", "f2d-json-arity-boundaries", "f2d-json-extraction", "f2d-json-constructors", "f2d-json-invalid", "f2d-json-invalid-path"]):
            raise RuntimeError("F2D JSON ledger differs from its declared signatures")
        json_mutation = f2d["jsonMutation"]
        scalar_source = source.split("public enum SQLFunction:", 1)[1].split("/// Aggregate functions", 1)[0]
        scalar_cases = set(re.findall(r'^\s*case\s+(\w+)', scalar_source, re.M))
        if (json_mutation["feature"] != "jsonFunctions" or json_mutation["rule"] != "F2D-J02"
                or json_mutation["functions"] != expected_json_mutation
                or json_mutation["nativeCases"] != ["f2d-json-insert-set-replace", "f2d-json-remove-patch", "f2d-json-inspection", "f2d-json-value-provenance", "f2d-json-mutation-arity-boundaries"]
                or scalar_cases.intersection(item["case"] for item in expected_json + expected_json_mutation)):
            raise RuntimeError("F2D JSON mutation signatures differ or overlap existing shorthand cases")
        json_aggregates = f2d["jsonAggregates"]
        expected_json_aggregates = [
            {"case": "groupArray", "sql": "json_group_array", "arity": 1, "distinct": True},
            {"case": "binaryGroupArray", "sql": "jsonb_group_array", "arity": 1, "distinct": True},
            {"case": "groupObject", "sql": "json_group_object", "arity": 2, "distinct": False},
            {"case": "binaryGroupObject", "sql": "jsonb_group_object", "arity": 2, "distinct": False},
        ]
        aggregate_json_source = (ROOT / "Sources/SQL/Syntax/JSONFunction.swift").read_text().split("public enum JSONAggregateFunction:", 1)[1].split("/// SQLite JSON table-valued", 1)[0]
        aggregate_json_cases = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', aggregate_json_source, re.M)]
        if (json_aggregates["feature"] != "jsonAggregates" or json_aggregates["rule"] != "F2D-J03"
                or json_aggregates["functions"] != expected_json_aggregates
                or aggregate_json_cases != [{"case": item["case"], "sql": item["sql"]} for item in expected_json_aggregates]
                or json_aggregates["nativeCases"] != ["f2d-json-aggregates", "f2d-json-aggregates-empty", "f2d-json-aggregates-window", "f2d-json-aggregates-provenance", "f2d-json-aggregates-distinct-filter"]):
            raise RuntimeError("F2D JSON aggregate ledger differs from its declared signatures")
        json_tables = f2d["jsonTableFunctions"]
        expected_json_tables = [{"case": "each", "sql": "json_each", "arity": "1..2"},
                                {"case": "tree", "sql": "json_tree", "arity": "1..2"},
                                {"case": "binaryEach", "sql": "jsonb_each", "arity": "1..2"},
                                {"case": "binaryTree", "sql": "jsonb_tree", "arity": "1..2"}]
        table_json_source = (ROOT / "Sources/SQL/Syntax/JSONFunction.swift").read_text().split("public enum JSONTableFunction:", 1)[1]
        table_json_cases = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', table_json_source, re.M)]
        if (json_tables["feature"] != "jsonTableFunctions" or json_tables["rule"] != "F2D-J04"
                or json_tables["functions"] != expected_json_tables or json_tables["roles"] != ["aliased FROM", "aliased JOIN"]
                or table_json_cases != [{"case": item["case"], "sql": item["sql"]} for item in expected_json_tables]
                or json_tables["nativeCases"] != ["f2d-json-each", "f2d-jsonb-each", "f2d-json-tree", "f2d-jsonb-tree", "f2d-json-each-join", "f2d-json-table-invalid"]):
            raise RuntimeError("F2D JSON table-function ledger differs from its declared signatures")
        fts5 = f2d["fts5Functions"]
        expected_fts5 = [{"case": "bm25", "sql": "bm25", "argumentsAfterTable": "0.."},
                         {"case": "highlight", "sql": "highlight", "argumentsAfterTable": "3"},
                         {"case": "snippet", "sql": "snippet", "argumentsAfterTable": "5"},
                         {"case": "getLocale", "sql": "fts5_get_locale", "argumentsAfterTable": "1"}]
        fts5_source = (ROOT / "Sources/SQL/Syntax/FTS5Function.swift").read_text().split("func accepts", 1)[0]
        fts5_cases = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', fts5_source, re.M)]
        if (fts5["feature"] != "fts5Functions" or fts5["rule"] != "F2D-F01" or fts5["functions"] != expected_fts5
                or fts5_cases != [{"case": item["case"], "sql": item["sql"]} for item in expected_fts5]
                or fts5["nativeCases"] != ["f2d-fts5-auxiliary", "f2d-fts5-auxiliary-missing"]):
            raise RuntimeError("F2D FTS5 auxiliary ledger differs from its declared signatures")
        fts5_table = f2d["fts5TableQuery"]
        select_source = (ROOT / "Sources/SQL/Syntax/Select.swift").read_text()
        if (fts5_table["feature"] != "fts5TableQuery" or fts5_table["rule"] != "F2D-F02"
                or fts5_table["roles"] != ["aliased FROM", "aliased JOIN"]
                or fts5_table["nativeCases"] != ["f2d-fts5-table-query", "f2d-fts5-table-join", "f2d-fts5-equality", "f2d-fts5-rank", "f2d-fts5-query-invalid"]
                or "public func fromFTS5(" not in select_source or "public func joinFTS5(" not in select_source):
            raise RuntimeError("F2D FTS5 table-query ledger differs from its declared forms")
        report["f2dFeatures"] = {"jsonFunctions": json_features, "jsonMutation": json_mutation, "jsonAggregates": json_aggregates, "jsonTableFunctions": json_tables, "fts5Functions": fts5, "fts5TableQuery": fts5_table, "scope": f2d["scope"]}
        f3a = json.loads((ROOT / "Specification/F3A-FEATURES.json").read_text())
        insert = f3a["insert"]
        expected_conflicts = [{"case": "rollback", "sql": "ROLLBACK"}, {"case": "abort", "sql": "ABORT"},
                              {"case": "fail", "sql": "FAIL"}, {"case": "ignore", "sql": "IGNORE"},
                              {"case": "replace", "sql": "REPLACE"}]
        insert_source = (ROOT / "Sources/SQL/Syntax/Insert.swift").read_text()
        conflict_source = insert_source.split("public enum InsertConflict:", 1)[1].split("/// A bounded INSERT source", 1)[0]
        conflict_cases = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', conflict_source, re.M)]
        if (f3a["profile"] != "SQLiteProfile.f3a" or f3a["sqliteProfileVersion"] != "3.54.1"
                or insert["feature"] != "insertStatement" or insert["rule"] != "F3A-I01"
                or insert["sources"] != ["VALUES", "DEFAULT VALUES"] or insert["conflicts"] != expected_conflicts or conflict_cases != expected_conflicts
                or insert["returning"] != ["expression", "unqualified wildcard"] or insert["resultType"] != "RenderedMutation"
                or insert["negativeControl"] != "Tests/CompileFail/MutationAsQuery.swift"
                or insert["nativeCases"] != ["f3a-insert-values", "f3a-insert-returning", "f3a-insert-default", "f3a-insert-duplicate-columns", "f3a-insert-ignore", "f3a-insert-replace", "f3a-insert-abort", "f3a-insert-fail", "f3a-insert-rollback"]):
            raise RuntimeError("F3A INSERT ledger differs from its declared forms")
        query_source = insert["querySource"]
        if (query_source["rule"] != "F3A-I02" or query_source["forms"] != ["SELECT", "compound", "VALUES", "WITH query"]
                or query_source["nativeCases"] != ["f3a-insert-select", "f3a-insert-compound", "f3a-insert-select-width", "f3a-insert-values-query", "f3a-insert-with-query"]
                or "case query(Query)" not in insert_source):
            raise RuntimeError("F3A INSERT query-source ledger differs from its declared forms")
        upsert = insert["upsertDoNothing"]
        if (upsert["feature"] != "upsertDoNothing" or upsert["rule"] != "F3A-I03"
                or upsert["forms"] != ["one DO NOTHING clause", "optional nonempty column target", "VALUES or structured query source", "optional RETURNING"]
                or upsert["nativeCases"] != ["f3a-upsert-nothing", "f3a-upsert-query", "f3a-upsert-query-ambiguous", "f3a-upsert-target", "f3a-upsert-target-missing", "f3a-upsert-not-null"]
                or "public func onConflictDoNothing(target:" not in insert_source):
            raise RuntimeError("F3A UPSERT ledger differs from its declared forms")
        upsert_update = insert["upsertDoUpdate"]
        if (upsert_update["feature"] != "upsertDoUpdate" or upsert_update["rule"] != "F3A-I04"
                or upsert_update["forms"] != ["one DO UPDATE clause", "optional nonempty column target", "ordered scalar assignments", "optional update WHERE", "qualified excluded columns", "optional RETURNING"]
                or upsert_update["nativeCases"] != ["f3a-upsert-update", "f3a-upsert-update-filtered", "f3a-upsert-update-abort"]
                or "public func onConflictDoUpdate(target:" not in insert_source):
            raise RuntimeError("F3A UPSERT update ledger differs from its declared forms")
        upsert_tuples = insert["upsertTupleAssignments"]
        if (upsert_tuples["feature"] != "upsertDoUpdate" or upsert_tuples["rule"] != "F3A-I05"
                or upsert_tuples["forms"] != ["ordered scalar and row-value tuples", "structured query-valued tuples", "qualified excluded columns"]
                or upsert_tuples["nativeCases"] != ["f3a-upsert-update-tuple", "f3a-upsert-update-query-tuple"]
                or "contributions: [AssignmentContribution]" not in insert_source):
            raise RuntimeError("F3A UPSERT tuple ledger differs from its declared forms")
        update = f3a["update"]
        delete = f3a["delete"]
        update_source = (ROOT / "Sources/SQL/Syntax/UpdateDelete.swift").read_text()
        update_conflict_source = update_source.split("public enum UpdateConflict:", 1)[1].split("struct MutationState", 1)[0]
        update_conflicts = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', update_conflict_source, re.M)]
        if (update["feature"] != "updateStatement" or update["rule"] != "F3A-U01" or update["conflicts"] != expected_conflicts
                or update_conflicts != expected_conflicts or update["resultType"] != "RenderedMutation"
                or update["nativeCases"] != ["f3a-update-returning", "f3a-update-duplicate", "f3a-update-ignore", "f3a-update-abort", "f3a-update-fail", "f3a-update-rollback", "f3a-update-replace"]
                or delete["feature"] != "deleteStatement" or delete["rule"] != "F3A-D01" or delete["resultType"] != "RenderedMutation"
                or delete["nativeCases"] != ["f3a-delete-returning", "f3a-delete-all"]):
            raise RuntimeError("F3A UPDATE/DELETE ledger differs from its declared forms")
        update_from = update["fromSource"]
        if (update_from["feature"] != "updateFrom" or update_from["rule"] != "F3A-U02"
                or update_from["forms"] != ["one named table", "optional alias", "optional admitted index requirement"]
                or update_from["nativeCases"] != ["f3a-update-from", "f3a-update-from-index"]
                or "public func from(_ source: TableReference)" not in update_source):
            raise RuntimeError("F3A UPDATE FROM ledger differs from its declared forms")
        tuples = update["tupleAssignments"]
        if (tuples["feature"] != "tupleAssignments" or tuples["rule"] != "F3A-U03"
                or tuples["forms"] != ["row value with matching width of at least two", "ordered mix with single-column assignments"]
                or tuples["nativeCases"] != ["f3a-update-tuple"] or "public struct TupleAssignment:" not in update_source
                or "public enum AssignmentContribution:" not in update_source):
            raise RuntimeError("F3A tuple assignment ledger differs from its declared forms")
        query_tuples = update["queryTupleAssignments"]
        if (query_tuples["feature"] != "tupleAssignments" or query_tuples["rule"] != "F3A-U04"
                or query_tuples["forms"] != ["structured query with one or more target columns", "native result-width validation", "correlated structured query"]
                or query_tuples["nativeCases"] != ["f3a-update-query-tuple", "f3a-update-query-correlated", "f3a-update-query-width", "f3a-update-query-single"]
                or "public struct QueryTupleAssignment:" not in update_source):
            raise RuntimeError("F3A query tuple assignment ledger differs from its declared forms")
        with_changes = f3a["with"]
        if (with_changes["feature"] != "withChanges" or with_changes["rule"] != "F3A-C01"
                or with_changes["forms"] != ["one WITH or WITH RECURSIVE prefix", "optional column lists and materialization hints", "INSERT, UPDATE and DELETE"] or with_changes["resultType"] != "RenderedMutation"
                or with_changes["nativeCases"] != ["f3a-with-insert", "f3a-with-insert-nested", "f3a-with-upsert", "f3a-with-update-from", "f3a-with-delete-recursive", "f3a-with-returning", "f3a-with-target"]
                or insert_source.count("public func with(_ ctes:") != 1 or update_source.count("public func with(_ ctes:") != 2):
            raise RuntimeError("F3A WITH ledger differs from its declared forms")
        report["f3aFeatures"] = {"insert": insert, "update": update, "delete": delete, "with": with_changes, "scope": f3a["scope"]}
        f3b = json.loads((ROOT / "Specification/F3B-FEATURES.json").read_text())
        drop = f3b["drop"]
        drop_source = (ROOT / "Sources/SQL/Syntax/SchemaDrop.swift").read_text()
        kinds_source = drop_source.split("public enum SchemaObjectKind:", 1)[1].split("/// An immutable", 1)[0]
        drop_kinds = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', kinds_source, re.M)]
        if (f3b["profile"] != "SQLiteProfile.f3b" or f3b["sqliteProfileVersion"] != "3.54.1"
                or drop["feature"] != "schemaDrop" or drop["rule"] != "F3B-D01"
                or drop["kinds"] != [{"case": "table", "sql": "TABLE"}, {"case": "index", "sql": "INDEX"}, {"case": "view", "sql": "VIEW"}, {"case": "trigger", "sql": "TRIGGER"}]
                or drop_kinds != drop["kinds"] or drop["optionalIfExists"] is not True or drop["nameComponents"] != "1..2"
                or drop["bindings"] != "forbidden" or drop["resultType"] != "RenderedSchema"
                or drop["negativeControl"] != "Tests/CompileFail/SchemaAsQuery.swift"
                or drop["nativeCases"] != ["f3b-drop-table", "f3b-drop-index", "f3b-drop-view", "f3b-drop-trigger", "f3b-drop-if-exists", "f3b-drop-index-if-exists", "f3b-drop-view-if-exists", "f3b-drop-trigger-if-exists", "f3b-drop-missing"]):
            raise RuntimeError("F3B DROP ledger differs from its declared forms")
        view = f3b["view"]
        view_source = (ROOT / "Sources/SQL/Syntax/SchemaView.swift").read_text()
        if (view["feature"] != "schemaView" or view["rule"] != "F3B-D02"
                or view["forms"] != ["optional TEMP", "optional IF NOT EXISTS", "optional nonempty column names", "structured query definition"]
                or view["bindings"] != "rejected recursively" or view["resultType"] != "RenderedSchema"
                or view["nativeCases"] != ["f3b-create-view", "f3b-create-temp-view", "f3b-create-values-view", "f3b-create-view-if-not-exists", "f3b-create-view-duplicate"]
                or view["nativeBindingControl"] != "main and temporary CREATE VIEW reject parameters"
                or "public struct SchemaView:" not in view_source):
            raise RuntimeError("F3B CREATE VIEW ledger differs from its declared forms")
        table_as = f3b["tableAs"]
        table_as_source = (ROOT / "Sources/SQL/Syntax/SchemaTableAs.swift").read_text()
        if (table_as["feature"] != "schemaTableAs" or table_as["rule"] != "F3B-D03"
                or table_as["forms"] != ["optional TEMP", "optional IF NOT EXISTS", "structured query source"]
                or table_as["bindings"] != "separate ordered query bindings" or table_as["resultType"] != "RenderedSchema"
                or table_as["nativeCases"] != ["f3b-ctas-bound", "f3b-ctas-temp", "f3b-ctas-values", "f3b-ctas-if-not-exists", "f3b-ctas-duplicate"]
                or "public struct SchemaTableAs:" not in table_as_source):
            raise RuntimeError("F3B CREATE TABLE AS ledger differs from its declared forms")
        create_table = f3b["createTable"]
        table_source = (ROOT / "Sources/SQL/Syntax/SchemaTable.swift").read_text()
        declared_source = table_source.split("public enum SQLDeclaredType:", 1)[1].split("/// A basic", 1)[0]
        constraints_source = table_source.split("public enum SchemaColumnConstraint:", 1)[1].split("/// An explicit column default", 1)[0]
        declared_cases = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', declared_source, re.M)]
        constraint_cases = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', constraints_source, re.M)]
        if (create_table["feature"] != "schemaCreateTable" or create_table["rule"] != "F3B-D04"
                or create_table["forms"] != ["optional TEMP", "optional IF NOT EXISTS", "nonempty ordered columns", "optional declared type", "ordered basic column constraints"]
                or create_table["types"] != [{"case": "integer", "sql": "INTEGER"}, {"case": "real", "sql": "REAL"}, {"case": "text", "sql": "TEXT"}, {"case": "blob", "sql": "BLOB"}, {"case": "numeric", "sql": "NUMERIC"}, {"case": "any", "sql": "ANY"}]
                or create_table["constraints"] != [{"case": "primaryKey", "sql": "PRIMARY KEY"}, {"case": "autoincrementPrimaryKey", "sql": "PRIMARY KEY AUTOINCREMENT"}, {"case": "notNull", "sql": "NOT NULL"}, {"case": "unique", "sql": "UNIQUE"}]
                or declared_cases != create_table["types"] or constraint_cases != create_table["constraints"]
                or create_table["bindings"] != "forbidden" or create_table["resultType"] != "RenderedSchema"
                or create_table["nativeCases"] != ["f3b-table-constraints", "f3b-table-types", "f3b-table-temp", "f3b-table-if-not-exists", "f3b-table-duplicate", "f3b-column-autoincrement", "f3b-column-autoincrement-text"]):
            raise RuntimeError("F3B CREATE TABLE ledger differs from its declared forms")
        column_defaults = f3b["columnDefaultsAndCollation"]
        if (column_defaults["features"] != ["schemaColumnDefaults", "schemaColumnCollation"] or column_defaults["rule"] != "F3B-D05"
                or column_defaults["literalKinds"] != ["null", "integer", "finite real", "text", "blob"]
                or column_defaults["order"] != ["DEFAULT", "COLLATE", "REFERENCES", "CHECK", "GENERATED", "basic constraints"] or column_defaults["bindings"] != "rejected recursively in expression defaults; no literal bind form"
                or column_defaults["expressionDefault"] != "parenthesized structured expression"
                or column_defaults["collation"] != "named identifier; provider independent"
                or column_defaults["nativeCases"] != ["f3b-column-defaults", "f3b-column-default-expressions", "f3b-column-default-column", "f3b-column-collation-missing"]
                or column_defaults["negativeControl"] != "Tests/CompileFail/SchemaDefaultBinding.swift"
                or "public enum SchemaDefault:" not in table_source or "case literal(SQLValue)" not in table_source
                or "case expression(Expression)" not in table_source):
            raise RuntimeError("F3B column default and collation ledger differs from its declared forms")
        references = f3b["columnReferences"]
        references_source = table_source.split("public enum SchemaReferenceAction:", 1)[1].split("/// A column REFERENCES", 1)[0]
        reference_actions = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', references_source, re.M)]
        if (references["feature"] != "schemaColumnReferences" or references["rule"] != "F3B-D06"
                or references["forms"] != ["unqualified referenced table", "optional single referenced column", "optional ON DELETE", "optional ON UPDATE"]
                or references["actions"] != [{"case": "noAction", "sql": "NO ACTION"}, {"case": "restrict", "sql": "RESTRICT"}, {"case": "setNull", "sql": "SET NULL"}, {"case": "setDefault", "sql": "SET DEFAULT"}, {"case": "cascade", "sql": "CASCADE"}]
                or reference_actions != references["actions"] or references["order"] != ["ON DELETE", "ON UPDATE"]
                or references["bindings"] != "forbidden" or references["runtime"] != "foreign-key enforcement is a consumer connection setting"
                or references["nativeCases"] != ["f3b-reference-no-action", "f3b-reference-restrict", "f3b-reference-set-null", "f3b-reference-set-default", "f3b-reference-cascade", "f3b-reference-implicit", "f3b-reference-update-no-action", "f3b-reference-update-restrict", "f3b-reference-update-set-null", "f3b-reference-update-set-default"]
                or "public struct SchemaReference:" not in table_source):
            raise RuntimeError("F3B column references ledger differs from its declared forms")
        checks = f3b["columnChecks"]
        if (checks["feature"] != "schemaColumnChecks" or checks["rule"] != "F3B-D07"
                or checks["forms"] != ["one column CHECK", "optional constraint name", "structured condition"]
                or checks["bindings"] != "rejected recursively" or checks["nativeBindingControl"] != "CHECK rejects parameters"
                or checks["nativeCases"] != ["f3b-check-named", "f3b-check-unnamed", "f3b-check-subquery"]
                or "public struct SchemaCheck:" not in table_source):
            raise RuntimeError("F3B column CHECK ledger differs from its declared forms")
        generated = f3b["generatedColumns"]
        generated_source = table_source.split("public enum SchemaGeneratedStorage:", 1)[1].split("/// A bounded generated-column", 1)[0]
        generated_storage = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', generated_source, re.M)]
        if (generated["feature"] != "schemaGeneratedColumns" or generated["rule"] != "F3B-D08"
                or generated["forms"] != ["structured expression", "explicit GENERATED ALWAYS AS", "explicit VIRTUAL or STORED"]
                or generated["storage"] != [{"case": "virtual", "sql": "VIRTUAL"}, {"case": "stored", "sql": "STORED"}]
                or generated_storage != generated["storage"] or generated["bindings"] != "rejected recursively"
                or generated["nativeBindingControl"] != "generated columns reject parameters"
                or generated["jsonNativeCases"] != ["f3b-json-generated-virtual", "f3b-json-generated-stored"]
                or generated["nativeCases"] != ["f3b-generated-virtual", "f3b-generated-stored", "f3b-generated-subquery", "f3b-generated-nondeterministic", "f3b-generated-default", "f3b-generated-only"]
                or "public struct SchemaGenerated:" not in table_source):
            raise RuntimeError("F3B generated-column ledger differs from its declared forms")
        table_constraints = f3b["tableConstraints"]
        constraint_source = (ROOT / "Sources/SQL/Syntax/SchemaTableConstraint.swift").read_text()
        kinds_source = constraint_source.split("public enum SchemaTableConstraint:", 1)[1].split("\n}", 1)[0]
        table_options = f3b["tableOptions"]
        emitter = (ROOT / "Sources/SQL/Emission/SQLiteEmitter.swift").read_text()
        if (table_constraints["feature"] != "schemaTableConstraints" or table_constraints["rule"] != "F3B-D11"
                or re.findall(r"^\s*case\s+(\w+)\(", kinds_source, re.M) != table_constraints["kinds"]
                or table_constraints["kinds"] != ["primaryKey", "unique", "check", "foreignKey"]
                or table_constraints["nativeCases"] != ["f3b-constraint-primary-key", "f3b-constraint-unique", "f3b-constraint-check", "f3b-constraint-check-subquery", "f3b-constraint-foreign-key", "f3b-constraint-foreign-key-implicit", "f3b-constraint-foreign-key-deferred", "f3b-constraint-missing-column", "f3b-constraint-two-primary-keys"]
                or table_options["feature"] != "schemaTableOptions" or table_options["rule"] != "F3B-D12"
                or table_options["options"] != ["WITHOUT ROWID", "STRICT"] or '" WITHOUT ROWID"' not in emitter or '" STRICT"' not in emitter
                or table_options["nativeCases"] != ["f3b-option-without-rowid", "f3b-option-without-rowid-no-key", "f3b-option-strict", "f3b-option-strict-untyped", "f3b-option-strict-numeric", "f3b-option-both", "f3b-option-any-not-strict"]):
            raise RuntimeError("F3B table constraint and option ledger differs from its declared forms")
        create_index = f3b["createIndex"]
        index_source = (ROOT / "Sources/SQL/Syntax/SchemaIndex.swift").read_text()
        direction_source = select_source.split("public enum SortDirection:", 1)[1].split("}", 1)[0]
        direction_cases = [{"case": name, "sql": sql} for name, sql in re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', direction_source, re.M)]
        if (create_index["feature"] != "schemaCreateIndex" or create_index["rule"] != "F3B-D09"
                or create_index["forms"] != ["optional UNIQUE", "optional IF NOT EXISTS", "nonempty ordered expression terms", "optional term collation and direction", "optional structured partial predicate"]
                or create_index["directions"] != [{"case": "ascending", "sql": "ASC"}, {"case": "descending", "sql": "DESC"}]
                or direction_cases != create_index["directions"]
                or create_index["bindings"] != "rejected recursively in terms and predicate" or create_index["resultType"] != "RenderedSchema"
                or create_index["nativeBindingControl"] != "index terms and partial predicates reject parameters"
                or create_index["nativeCases"] != ["f3b-index-json-partial", "f3b-index-unique-collation", "f3b-index-if-not-exists", "f3b-index-duplicate", "f3b-index-subquery", "f3b-index-nondeterministic", "f3b-index-where-subquery", "f3b-index-where-nondeterministic"]
                or "public struct SchemaIndex:" not in index_source or "public struct SchemaIndexTerm:" not in index_source or "public struct SchemaIndexPredicate:" not in index_source):
            raise RuntimeError("F3B CREATE INDEX ledger differs from its declared forms")
        alter = f3b["alterTable"]
        alter_source = (ROOT / "Sources/SQL/Syntax/SchemaAlter.swift").read_text()
        alter_cases_source = alter_source.split("public enum SchemaAlterOperation:", 1)[1].split("/// An immutable", 1)[0]
        alter_cases = re.findall(r'^\s*case\s+(\w+)\(', alter_cases_source, re.M)
        if (alter["feature"] != "schemaAlter" or alter["rule"] != "F3B-D10"
                or alter["forms"] != ["rename table", "rename column", "drop column", "add column"] or alter_cases != ["renameTable", "renameColumn", "dropColumn", "addColumn"] or alter["targetComponents"] != "1..2"
                or alter["operationNames"] != "unqualified identifiers" or alter["bindings"] != "rejected recursively" or alter["resultType"] != "RenderedSchema"
                or alter["nativeCases"] != ["f3b-alter-rename-table", "f3b-alter-rename-column", "f3b-alter-drop-column", "f3b-alter-add-column", "f3b-alter-add-unique", "f3b-alter-add-changing-default", "f3b-alter-drop-primary", "f3b-alter-missing-column", "f3b-alter-duplicate-name"]
                or "case renameTable(Identifier)" not in alter_source or "case renameColumn(from: Identifier, to: Identifier)" not in alter_source
                or "case dropColumn(Identifier)" not in alter_source or "public struct SchemaAlter:" not in alter_source):
            raise RuntimeError("F3B ALTER TABLE ledger differs from its declared forms")
        report["f3bFeatures"] = f3b
        f3c = json.loads((ROOT / "Specification/F3C-FEATURES.json").read_text())
        virtual = f3c["virtualTable"]
        virtual_source = (ROOT / "Sources/SQL/Syntax/SchemaVirtualTable.swift").read_text()
        tokenizer_source = virtual_source.split("public indirect enum FTS5Tokenizer:", 1)[1].split("\n}", 1)[0]
        detail_source = virtual_source.split("public enum FTS5Detail:", 1)[1].split("\n}", 1)[0]
        emitter_source = (ROOT / "Sources/SQL/Emission/SQLiteEmitter.swift").read_text()
        option_source = emitter_source.split("private mutating func fts5Options", 1)[1].split("private func fts5Tokenizer", 1)[0]
        emitted_options = list(dict.fromkeys(re.findall(r", (\w+) = ", option_source)))
        if (f3c["profile"] != "SQLiteProfile.f3c" or virtual["feature"] != "schemaVirtualTableFTS5" or virtual["rules"] != ["F3C-V01", "F3C-V02"]
                or virtual["modules"] != ["fts5"] or virtual["nameComponents"] != "1..2" or virtual["bindings"] != "forbidden"
                or virtual["resultType"] != "RenderedSchema" or emitted_options != virtual["optionOrder"]
                or re.findall(r"^\s*case\s+(\w+)\(", tokenizer_source, re.M) != virtual["tokenizers"]
                or re.findall(r"^\s*case\s+(\w+)$", detail_source, re.M) != virtual["detail"]
                or virtual["prefixLengths"] != {"count": "1..31", "range": "1..999"}
                or "options.prefixLengths.count <= 31" not in virtual_source or "(1...999).contains" not in virtual_source
                or virtual["nativeCases"] != ["f3c-fts5-basic", "f3c-fts5-porter-prefix", "f3c-fts5-external-content", "f3c-fts5-contentless-trigram",
                                              "f3c-fts5-ascii-locale", "f3c-fts5-if-not-exists", "f3c-fts5-duplicate", "f3c-fts5-reserved-column",
                                              "f3c-fts5-contentless-delete-columnsize", "f3c-fts5-external-missing"]
                or "case fts5(columns: [FTS5Column], options: FTS5TableOptions = FTS5TableOptions())" not in virtual_source):
            raise RuntimeError("F3C virtual-table ledger differs from its declared forms")
        report["f3cFeatures"] = f3c
        gext = json.loads((ROOT / "Specification/GEXT-FEATURES.json").read_text())
        vector = gext["sqliteVectorScan"]
        vector_source = (ROOT / "Sources/SQL/Syntax/SQLiteVectorScan.swift").read_text()
        vector_functions = re.findall(r'case \w+ = "(\w+)"', vector_source)
        builder_source = (ROOT / "Tools/build_sqlite_vector_oracle.py").read_text()
        if (gext["profile"] != "SQLiteProfile.sqliteVector" or vector["feature"] != "sqliteVectorScan" or vector["rule"] != "GEXT-V01"
                or vector["functions"] != vector_functions or vector["functions"] != ["vector_full_scan", "vector_quantize_scan"]
                or vector["provider"] != {"name": "SQLite-Vector", "version": "1.2.0", "commit": "2c472d49162238eac8d10f99f69ed6318b0f80d4", "license": "Apache-2.0"}
                or vector["provider"]["commit"] not in builder_source or vector["positions"] != ["from", "join"]
                or vector["resultColumns"] != ["id", "distance"]
                or vector["nativeCases"] != ["gext-vector-full-topk", "gext-vector-full-stream-join", "gext-vector-full-stream", "gext-vector-quantize-topk",
                                             "gext-vector-quantize-missing", "gext-vector-unprepared", "gext-vector-dimension"]):
            raise RuntimeError("G-EXT vector ledger differs from its declared forms")
        engine = gext["engineExtensions"]
        math_ledger, percentile_ledger, rtree_ledger = engine["mathFunctions"], engine["percentileAggregates"], engine["rtreeTables"]
        math_source = (ROOT / "Sources/SQL/Syntax/MathFunction.swift").read_text()
        math_enum = math_source.split("public enum MathFunction:", 1)[1].split("func accepts", 1)[0]
        percentile_enum = math_source.split("public enum PercentileFunction:", 1)[1].split("var arity", 1)[0]
        math_cases = re.findall(r"^\s*case\s+(\w+)$", math_enum, re.M)
        percentile_cases = [raw or name for name, raw in re.findall(r'^\s*case\s+(\w+)(?:\s*=\s*"(\w+)")?$', percentile_enum, re.M)]
        profile_source = (ROOT / "Sources/SQL/Dialects/SQLiteProfile.swift").read_text()
        if (engine["profile"] != "SQLiteProfile.engineExtensions" or engine["includedIn"] != ["SQLiteProfile.sqliteVector"]
                or engine["compileOptions"] != ["SQLITE_ENABLE_MATH_FUNCTIONS", "SQLITE_ENABLE_PERCENTILE", "SQLITE_ENABLE_RTREE"]
                or math_ledger["feature"] != "mathFunctions" or math_ledger["rule"] != "GEXT-E01" or math_ledger["functions"] != math_cases or len(math_cases) != 29
                or math_ledger["nativeCases"] != ["gext-math-scalars", "gext-math-logarithms", "gext-math-domain"]
                or "case .pi: count == 0" not in math_source or "case .atan2, .mod, .pow, .power: count == 2" not in math_source
                or "case .log: count == 1 || count == 2" not in math_source
                or percentile_ledger["feature"] != "percentileAggregates" or percentile_ledger["rule"] != "GEXT-E02"
                or percentile_ledger["functions"] != percentile_cases or percentile_ledger["distinct"] is not False or percentile_ledger["argumentOrdering"] is not False
                or percentile_ledger["nativeCases"] != ["gext-percentile-group", "gext-percentile-filter-window", "gext-percentile-range", "gext-percentile-varying"]
                or rtree_ledger["feature"] != "schemaVirtualTableRTree" or rtree_ledger["rule"] != "GEXT-E03" or rtree_ledger["modules"] != ["rtree", "rtree_i32"]
                or rtree_ledger["dimensions"] != "1..5" or rtree_ledger["maximumColumns"] != 100 or rtree_ledger["bindings"] != "forbidden"
                or "(1...5).contains(dimensions.count), 1 + 2 * dimensions.count + auxiliary.count <= 100" not in virtual_source
                or '" USING rtree_i32(" : " USING rtree("' not in emitter_source or 'try write(", +")' not in emitter_source
                or rtree_ledger["nativeCases"] != ["gext-rtree-real", "gext-rtree-int32", "gext-rtree-five-dimensions", "gext-rtree-if-not-exists", "gext-rtree-duplicate"]
                or "case .mathFunctions: engineExtensionsEnabled" not in profile_source or "case .percentileAggregates: engineExtensionsEnabled" not in profile_source
                or "case .schemaVirtualTableRTree: engineExtensionsEnabled" not in profile_source):
            raise RuntimeError("G-EXT engine-extension ledger differs from its declared forms")
        report["gextFeatures"] = gext
        features = json.loads((ROOT / "Specification/F2A-FEATURES.json").read_text())
        custom = features["registeredScalarFunctions"]
        if (custom["feature"] != "registeredScalarFunctions" or custom["distinct"] is not False
                or custom["star"] is not False or custom["rule"] != "F2A-E21"
                or custom["nativeCases"] != ["f2a-registered-scalar", "f2a-registered-missing"]):
            raise RuntimeError("F2A registered scalar function ledger differs from the admitted shape")
        operators = features["operators"]
        expected_operators = {"bitwiseAnd": "&", "bitwiseOr": "|", "shiftLeft": "<<", "shiftRight": ">>"}
        actual_operators = {item["case"]: item["sql"] for item in operators}
        binary_enum = source.split("public enum BinaryOperator:", 1)[1].split("public enum SQLFunction:", 1)[0]
        declarations = dict(re.findall(r'^\s*case\s+(\w+)\s*=\s*"([^"]+)"', binary_enum, re.M))
        if (len(operators) != len(actual_operators) or actual_operators != expected_operators
                or any(declarations.get(name) != spelling for name, spelling in actual_operators.items())
                or features["profile"] != "SQLiteProfile.f2a" or features["feature"] != "binaryBitwise"):
            raise RuntimeError("F2A bitwise feature ledger differs from its declared vocabulary")
        comparison = features["distinctComparisonOperators"]
        comparison_expected = {"isDistinctFrom": "IS DISTINCT FROM", "isNotDistinctFrom": "IS NOT DISTINCT FROM"}
        comparison_actual = {item["case"]: item["sql"] for item in comparison}
        if (len(comparison) != len(comparison_actual) or comparison_actual != comparison_expected
                or any(declarations.get(name) != spelling for name, spelling in comparison_actual.items())
                or features["distinctComparisonFeature"] != "distinctComparison"):
            raise RuntimeError("F2A distinct-comparison ledger differs from its declared vocabulary")
        if features["likeFeature"] != "likeExpression" or features["likeForms"] != ["LIKE", "NOT LIKE", "ESCAPE"]:
            raise RuntimeError("F2A LIKE feature ledger differs from its declared vocabulary")
        if features["globFeature"] != "globExpression" or features["globForms"] != ["GLOB", "NOT GLOB"]:
            raise RuntimeError("F2A GLOB feature ledger differs from its declared vocabulary")
        keyword_enum = source.split("public enum SQLKeyword:", 1)[1].split("/// A closed set of SQLite CAST type names", 1)[0]
        keyword_lines = [line.strip() for line in keyword_enum.splitlines() if line.strip().startswith("case ")]
        keyword_matches = [re.fullmatch(r'case\s+(\w+)\s*=\s*"([^"]+)"', line) for line in keyword_lines]
        if not keyword_lines or any(case is None for case in keyword_matches):
            raise RuntimeError("SQLKeyword declaration changed; update the feature ledger validator")
        keyword_cases = {case.group(1): case.group(2) for case in keyword_matches}
        keywords = features["keywords"]
        keyword_expected = {item["case"]: item["sql"] for item in keywords}
        if (len(keywords) != len(keyword_expected) or keyword_expected != keyword_cases
                or features["keywordFeature"] != "keywordExpressions"):
            raise RuntimeError("F2A keyword ledger differs from its declared vocabulary")
        if features["caseFeature"] != "caseExpression" or features["caseForms"] != ["searched", "simple", "else-optional"]:
            raise RuntimeError("F2A CASE feature ledger differs from its declared vocabulary")
        cast_enum = source.split("public enum SQLCastType:", 1)[1].split("/// One ordered WHEN/THEN pair", 1)[0]
        cast_lines = [line.strip() for line in cast_enum.splitlines() if line.strip().startswith("case ")]
        cast_matches = [re.fullmatch(r'case\s+(\w+)\s*=\s*"([^"]+)"', line) for line in cast_lines]
        if not cast_lines or any(case is None for case in cast_matches):
            raise RuntimeError("SQLCastType declaration changed; update the feature ledger validator")
        cast_cases = {case.group(1): case.group(2) for case in cast_matches}
        cast_types = features["castTypes"]
        cast_expected = {item["case"]: item["sql"] for item in cast_types}
        if (len(cast_types) != len(cast_expected) or cast_expected != cast_cases
                or features["castFeature"] != "castExpression"):
            raise RuntimeError("F2A CAST type ledger differs from its declared vocabulary")
        json_operators = features["jsonOperators"]
        json_expected = {"jsonText": "->", "jsonValue": "->>"}
        json_actual = {item["case"]: item["sql"] for item in json_operators}
        if (len(json_operators) != len(json_actual) or json_actual != json_expected
                or any(declarations.get(name) != spelling for name, spelling in json_actual.items())
                or features["jsonFeature"] != "jsonOperators"):
            raise RuntimeError("F2A JSON operator ledger differs from its declared vocabulary")
        regexp_operators = features["regexpOperators"]
        regexp_expected = {"regexp": "REGEXP", "notRegexp": "NOT REGEXP"}
        regexp_actual = {item["case"]: item["sql"] for item in regexp_operators}
        if (len(regexp_operators) != len(regexp_actual) or regexp_actual != regexp_expected
                or any(declarations.get(name) != spelling for name, spelling in regexp_actual.items())
                or features["regexpFeature"] != "regexpOperators"):
            raise RuntimeError("F2A REGEXP operator ledger differs from its declared vocabulary")
        match_operators = features["matchOperators"]
        match_expected = {"match": "MATCH", "notMatch": "NOT MATCH"}
        match_actual = {item["case"]: item["sql"] for item in match_operators}
        if (len(match_operators) != len(match_actual) or match_actual != match_expected
                or any(declarations.get(name) != spelling for name, spelling in match_actual.items())
                or features["matchFeature"] != "matchOperators"):
            raise RuntimeError("F2A MATCH operator ledger differs from its declared vocabulary")
        row_enum = source.split("public enum RowComparison:", 1)[1].split("/// A bounded row value", 1)[0]
        row_lines = [line.strip() for line in row_enum.splitlines() if line.strip().startswith("case ")]
        row_matches = [re.fullmatch(r'case\s+`?(\w+)`?\s*=\s*"([^"]+)"', line) for line in row_lines]
        if not row_lines or any(case is None for case in row_matches):
            raise RuntimeError("RowComparison declaration changed; update the feature ledger validator")
        row_cases = {case.group(1): case.group(2) for case in row_matches}
        row_operators = features["rowComparisonOperators"]
        row_expected = {item["case"]: item["sql"] for item in row_operators}
        if (len(row_operators) != len(row_expected) or row_expected != row_cases
                or features["rowComparisonFeature"] != "rowComparisons"):
            raise RuntimeError("F2A row-comparison ledger differs from its declared vocabulary")
        if features["rowMembershipFeature"] != "rowMembership" or features["rowMembershipForms"] != ["IN", "NOT IN", "empty-list"]:
            raise RuntimeError("F2A row-membership ledger differs from its declared vocabulary")
        if features["rowBetweenFeature"] != "rowBetween" or features["rowBetweenForms"] != ["BETWEEN", "NOT BETWEEN"]:
            raise RuntimeError("F2A row-BETWEEN ledger differs from its declared vocabulary")
        report["f2aFeatures"] = {
            "binaryOperatorSpellings": len(operators) + len(comparison) + len(json_operators) + len(regexp_operators) + len(match_operators),
            "rowComparisonSpellings": len(row_operators), "keywordSpellings": len(keywords),
            "castTypes": len(cast_types), "scope": features["scope"],
        }
        for configuration in ("debug", "release"):
            result = run("tests-" + configuration, [swift, "test", "-c", configuration, *STRICT])
            # Without the SQLiteAdapter trait the adapter test target is empty and
            # can report its own zero-test run; every run must pass and the core
            # run must be nonzero.
            summary = re.findall(r"Test run with (\d+) tests[^\n]*", result.stdout + result.stderr)
            lines = re.findall(r"Test run with \d+ tests[^\n]*", result.stdout + result.stderr)
            if not lines or any(not re.search(r"\bpassed\b", line) for line in lines) \
                    or max(int(count) for count in summary) == 0:
                raise RuntimeError(f"{configuration} tests did not report a nonzero passing Swift Testing run")
            report[configuration + "Tests"] = max(lines, key=lambda line: int(re.search(r"\d+", line).group()))

        bin_path = Path(run("module-path", [swift, "build", "--show-bin-path"]).stdout.strip())
        module_path = next((p for p in (bin_path / "Modules", bin_path) if (p / "SQL.swiftmodule").exists()), None)
        if module_path is None:
            raise RuntimeError("could not find the built SQL module")
        with tempfile.TemporaryDirectory(prefix="swift-sql-compile-") as temp:
            control = Path(temp) / "Positive.swift"
            control.write_text("import SQL\nlet query = Select { Bind(.integer(1)) }\nlet _: RenderedSQL = try query.emit()\n")
            run("compile-positive", [compiler, *COMPILER_STRICT, "-typecheck", "-I", str(module_path), str(control)])
            manifest_path = ROOT / "Tests/CompileFail/manifest.json"
            expected = json.loads(manifest_path.read_text())
            if not isinstance(expected, dict) or not expected:
                raise RuntimeError("compile-negative manifest must be a nonempty object")
            actual = {p.name for p in (ROOT / "Tests/CompileFail").glob("*.swift")}
            if set(expected) != actual or any(not isinstance(v, str) or not v for v in expected.values()):
                raise RuntimeError("compile-negative manifest must register every Swift witness with a diagnostic")
            negative = []
            for name, diagnostic in expected.items():
                result = run("compile-negative-" + Path(name).stem,
                             [compiler, *COMPILER_STRICT, "-typecheck", "-I", str(module_path),
                              str(ROOT / "Tests" / "CompileFail" / name)], expect=None)
                if result.returncode == 0 or diagnostic not in result.stderr:
                    raise RuntimeError(f"{name} was not rejected for its intended reason")
                negative.append({"file": name, "status": "PASS", "diagnosticContains": diagnostic})
            report["compileNegative"] = negative

        oracle_command = [args.oracle_python, "-B", str(ROOT / "Tools" / "sqlite_oracle.py"),
                          "--swift", swift, "--output", str(output / "sqlite-oracle.json")]
        if args.require_sqlite_version:
            oracle_command += ["--require-sqlite-version", args.require_sqlite_version]
        if args.sqlite_vector_extension:
            oracle_command += ["--sqlite-vector-extension", str(args.sqlite_vector_extension.resolve())]
        oracle_environment = os.environ.copy()
        if args.sqlite_library_dir:
            oracle_environment["LD_LIBRARY_PATH"] = str(args.sqlite_library_dir.resolve()) + os.pathsep + oracle_environment.get("LD_LIBRARY_PATH", "")
        oracle_result = run("sqlite-oracle", oracle_command, env=oracle_environment, expect=None)
        oracle = json.loads(oracle_result.stdout)
        report["nativeOracle"] = {key: oracle[key] for key in (
            "status", "sqliteVersion", "consumerProfileVersionMatched", "passed", "failed", "expectedNativeErrors", "likelihoodNegativeControls", "regexpProvider", "registeredScalarProvider", "recursiveCTEBudgetControl", "fts5CompileOption", "fts5Capability", "schemaViewBindingNegativeControl", "schemaCheckBindingNegativeControl", "schemaGeneratedBindingNegativeControl", "schemaIndexBindingNegativeControl", "foreignKeySwitchControl", "sqliteVectorProvider", "engineOptions", "fixtureSHA256"
        ) if key in oracle}
        if oracle_result.returncode != 0 or oracle.get("status") != "PASS":
            if oracle.get("status") == "HOLD":
                report["status"] = "HOLD"
            raise RuntimeError("native SQLite oracle did not pass; see sqlite-oracle.log")
        if source_hashes() != report["sourceSHA256"]:
            raise RuntimeError("source changed during qualification; rerun against a stable tree")
        report["status"] = "PASS"
    except Exception as error:
        report["error"] = f"{type(error).__name__}: {error}"
    (output / "qualification.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({key: value for key, value in report.items() if key != "sourceSHA256"}, indent=2))
    return 0 if report["status"] == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
