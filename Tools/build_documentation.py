#!/usr/bin/env python3
"""Build DocC without external plugins and execute every Swift tutorial example."""
import argparse
import hashlib
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "Sources/SQL/SQL.docc"
SPEC = ROOT / "Specification/Swift-SQL-F1.html"
SPECS = sorted(SPEC.parent.glob("Swift-SQL-*.html"))
SPEC_ASSERTIONS = ROOT / "Specification/example-assertions.json"
STRICT = ["-Xswiftc", "-strict-concurrency=complete", "-Xswiftc", "-strict-memory-safety",
          "-Xswiftc", "-Werror", "-Xswiftc", "StrictMemorySafety"]


class SpecParser(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.ids = set()
        self.links = []
        self.pre = []
        self.current = None
        self.current_id = None

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if "id" in attrs:
            assert attrs["id"] not in self.ids, f"Duplicate ID: {attrs['id']}"
            self.ids.add(attrs["id"])
        if tag == "a" and "href" in attrs:
            self.links.append(attrs["href"])
        if tag == "pre":
            self.current = []
            self.current_id = attrs.get("id")

    def handle_data(self, data):
        if self.current is not None:
            self.current.append(data)

    def handle_endtag(self, tag):
        if tag == "pre":
            self.pre.append((self.current_id, "".join(self.current)))
            self.current = None
            self.current_id = None


def main():
    if not __debug__:
        raise RuntimeError("Documentation qualification requires Python assertions; disable optimization")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--swift", default=shutil.which("swift"))
    args = parser.parse_args()
    output = args.output_dir.resolve()
    output.mkdir(parents=True, exist_ok=True)
    swift = os.path.abspath(args.swift)
    tools = Path(swift).parent
    receipt = {"format": "swift-sql-documentation-v1", "status": "FAIL", "steps": []}
    tracked = [*CATALOG.glob("*.md"), *SPECS, SPEC_ASSERTIONS, ROOT / "Tools/build_documentation.py",
               *(ROOT / "Sources/SQL").rglob("*.swift")]
    receipt["sourceSHA256"] = {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest()
                               for p in sorted(tracked)}

    def run(label, command):
        process = subprocess.run([str(x) for x in command], cwd=ROOT, text=True,
                                 capture_output=True, timeout=300)
        combined = process.stdout + process.stderr
        (output / (label + ".log")).write_text(combined)
        receipt["steps"].append({"label": label, "exitCode": process.returncode})
        if process.returncode:
            print(combined)
            raise RuntimeError(label)
        print(f"PASS {label}", flush=True)
        # Machine-readable stdout such as --show-bin-path must not include
        # warnings emitted on stderr, but both streams remain in the log.
        return process.stdout

    try:
        version = run("swift-version", [swift, "--version"])
        receipt["swift"] = version.strip()
        assert "6.4.2" in version, "Qualification requires Swift 6.4.2"
        target = json.loads(run("target-info", [swift, "-print-target-info"]))["target"]["triple"]
        receipt["target"] = target
        scratch = output / "build"
        run("strict-build", [swift, "build", "--scratch-path", scratch, "--target", "SQL", *STRICT])
        bin_path = run("bin-path", [swift, "build", "--scratch-path", scratch, "--show-bin-path"]).strip()
        graph = output / "symbols"
        graph.mkdir(exist_ok=True)
        run("symbol-graph", [tools / "swift-symbolgraph-extract", "-module-name", "SQL",
                             "-I", bin_path, "-target", target, "-minimum-access-level", "public",
                             "-skip-synthesized-members", "-output-dir", graph])
        symbols = json.loads((graph / "SQL.symbols.json").read_text())["symbols"]
        receipt["publicSymbolCount"] = len(symbols)
        receipt["publicSymbolDocComments"] = sum(bool(s.get("docComment")) for s in symbols)
        receipt["locatedSymbolsWithoutComments"] = ["/".join(s["pathComponents"]) for s in symbols
                                                     if "location" in s and not s.get("docComment")]
        assert not receipt["locatedSymbolsWithoutComments"], "Document all explicitly located public symbols"
        archive = output / "SQL.doccarchive"
        run("docc", [tools / "docc", "convert", CATALOG, "--additional-symbol-graph-dir", graph,
                     "--output-dir", archive, "--fallback-display-name", "SQL",
                     "--fallback-bundle-identifier", "org.swift-sql.SQL",
                     "--warnings-as-errors", "--experimental-documentation-coverage",
                     "--coverage-summary-level", "detailed"])
        receipt["doccRenderedPages"] = len(list((archive / "data").rglob("*.json")))
        coverage = json.loads((archive / "documentation-coverage.json").read_text())
        receipt["doccCoverage"] = {
            "entries": len(coverage),
            "entriesWithAbstract": sum(x["hasAbstract"] for x in coverage),
            "missingAbstracts": sorted(x["referencePath"] for x in coverage if not x["hasAbstract"])
        }

        all_rules = []
        spec_examples = []
        assert SPEC in SPECS, "The F1 specification is required"
        for spec_path in SPECS:
            spec = SpecParser()
            spec.feed(spec_path.read_text())
            spec.close()
            for link in spec.links:
                parsed = urlsplit(link)
                if parsed.scheme or parsed.netloc:
                    continue
                if parsed.path:
                    assert (spec_path.parent / parsed.path).exists(), f"Missing spec link: {link}"
                elif parsed.fragment:
                    assert parsed.fragment in spec.ids, f"Unresolved fragment: {link}"
            rules = sorted(x for x in spec.ids if re.fullmatch(r"[A-Z][A-Z0-9]*-[A-Z][0-9]{2}", x))
            assert rules, f"No normative rules in {spec_path.name}"
            for rule in rules:
                assert spec.links.count("#" + rule) >= 2, f"Rule lacks evidence link: {rule}"
            all_rules.extend(rules)
            spec_examples.extend((name, code) for name, code in spec.pre
                                 if re.search(r"(?m)^\s*import\s+SQL\s*$", code))
        assert len(set(all_rules)) == len(all_rules), "Duplicate normative rule ID across specifications"
        receipt["normativeRuleIDs"] = sorted(all_rules)

        examples = []
        for article in sorted(CATALOG.glob("*.md")):
            for index, code in enumerate(re.findall(r"^\x60{3}swift\s*\n(.*?)^\x60{3}\s*$",
                                                     article.read_text(), re.M | re.S), start=1):
                examples.append((f"{article.stem}-{index}", code))
        assertions = json.loads(SPEC_ASSERTIONS.read_text())
        assert spec_examples and all(name for name, _ in spec_examples), "Every Swift spec example needs an ID"
        assert len({name for name, _ in spec_examples}) == len(spec_examples), "Duplicate spec example ID"
        assert set(assertions) == {name for name, _ in spec_examples}, "Register assertions for every spec example"
        for name, code in spec_examples:
            check = assertions[name]
            assert isinstance(check, str) and check.strip(), f"Missing assertion: {name}"
            examples.append((name, code + "\n" + check + "\n"))
        assert examples and all(code.startswith("import SQL") for _, code in examples)
        package = output / "consumer"
        package.mkdir(exist_ok=True)
        # Absolute path is local generated test configuration, never committed.
        manifest = '''// swift-tools-version: 6.4
import PackageDescription
let package = Package(name: "DocExamples", dependencies: [.package(path: ROOT_PATH)],
targets: [.executableTarget(name: "DocExamples", dependencies: [.product(name: "SQL", package: PACKAGE_ID)])],
swiftLanguageModes: [.v6])
'''
        (package / "Package.swift").write_text(manifest.replace("ROOT_PATH", json.dumps(str(ROOT))).replace("PACKAGE_ID", json.dumps(ROOT.name.lower())))
        source = package / "Sources/DocExamples"
        source.mkdir(parents=True, exist_ok=True)
        program = ["import SQL"]
        for index, (name, code) in enumerate(examples):
            program.append(f"func example{index}() throws {{\n" + code.removeprefix("import SQL\n") + "\n}")
        for index, (name, _) in enumerate(examples):
            program.append(f'try example{index}(); print("PASS {name}")')
        (source / "main.swift").write_text("\n".join(program) + "\n")
        log = run("examples-external-consumer", [swift, "run", "--package-path", package,
                  "--scratch-path", output / "examples-build", *STRICT, "DocExamples"])
        for name, _ in examples:
            assert f"PASS {name}" in log, f"Missing successful example: {name}"
        receipt["examples"] = [name for name, _ in examples]
        assert receipt["sourceSHA256"] == {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest()
                                           for p in sorted(tracked)}, "Source changed during qualification"
        receipt["status"] = "PASS"
    finally:
        (output / "receipt.json").write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
