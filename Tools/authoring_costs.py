#!/usr/bin/env python3
"""Measure what statements cost to build, to emit and to compile.

Runs Experiments/AuthoringCosts (heap requests, bytes and time per statement) and compiles
the same static projection with the three builders. B is the package's builder, A and C are
the reference builders of the tests. The numbers are samples from one machine, not a promise.
"""
import argparse
import datetime
import hashlib
import json
import os
import pathlib
import platform
import shutil
import signal
import subprocess
import tempfile
import threading
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "Experiments/AuthoringCosts"
REFERENCE = ROOT / "Tests/SQLTests/ReferenceProjectionBuilders.swift"
OPENINGS = {"A list": "try listSelect", "B pack": "Select", "C partial": "try partialSelect"}


def output(*command):
    return subprocess.run([str(c) for c in command], check=True, text=True, stdout=subprocess.PIPE).stdout


def projection(opening, columns):
    """A function whose SELECT writes out every column in the source."""
    kinds = ["Bind(.integer({0}))", 'Literal(.text("item-{0}")).as("c{0}")',
             'Literal(.integer(9)).subtracting(Literal(.integer(4)).subtracting(Literal(.integer(1)))).as("c{0}")']
    lines = [kinds[index % 3].format(index) for index in range(columns)]
    return "\n".join(["import SQL", "public func query() throws -> Select {", f"    {opening} {{",
                      *("        " + line for line in lines), "    }", "}", ""])


def compile_once(command, limit):
    """Wall time and peak memory of one compiler run, or None if it takes too long."""
    started = time.monotonic()
    process = subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    expired = threading.Event()

    def stop():
        expired.set()
        os.killpg(process.pid, signal.SIGKILL)

    timer = threading.Timer(limit, stop)
    timer.start()
    _, status, usage = os.wait4(process.pid, 0)
    timer.cancel()
    process.returncode = os.waitstatus_to_exitcode(status)
    if expired.is_set():
        return None
    if process.returncode:
        raise RuntimeError("the generated projection doesn't compile")
    unit = 1 if platform.system() == "Darwin" else 1024
    return {"seconds": round(time.monotonic() - started, 2), "peakMiB": round(usage.ru_maxrss * unit / 2**20)}


def processor():
    if platform.system() == "Darwin":
        return output("sysctl", "-n", "machdep.cpu.brand_string").strip()
    for line in pathlib.Path("/proc/cpuinfo").read_text().splitlines():
        if line.startswith("model name"):
            return line.split(":", 1)[1].strip()
    return platform.machine()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=pathlib.Path, required=True)
    parser.add_argument("--scratch-path", type=pathlib.Path)
    parser.add_argument("--compile-limit", type=float, default=60, help="seconds for one compiler run")
    parser.add_argument("--columns", type=int, nargs="+", default=[20, 100, 500], help="sizes to compile")
    args = parser.parse_args()
    prefix = ["xcrun"] if platform.system() == "Darwin" else []
    build = [*prefix, "swift", "build", "--package-path", PACKAGE, "-c", "release", "--product", "AuthoringCosts"]
    if args.scratch_path:
        build += ["--scratch-path", args.scratch_path.resolve()]
    output(*build)
    products = pathlib.Path(output(*build, "--show-bin-path").strip().splitlines()[-1])
    statements = json.loads(output(products / "AuthoringCosts"))
    # Load doesn't change the number of heap requests. An array can grow once more or less,
    # because its capacity follows the size of the block the allocator returns.
    again = json.loads(output(products / "AuthoringCosts"))
    for one, two in zip(statements, again, strict=True):
        for part in {"build", "emit", "total"} & set(one):
            if abs(one[part]["allocations"] - two[part]["allocations"]) > 2:
                raise RuntimeError(f"{one['shape']}: two processes counted different heap requests")

    compiled = []
    with tempfile.TemporaryDirectory() as folder:
        source, result = pathlib.Path(folder, "Query.swift"), pathlib.Path(folder, "Query.o")
        for columns in args.columns:
            for name, opening in OPENINGS.items():
                source.write_text(projection(opening, columns))
                command = [*prefix, "swiftc", "-O", "-wmo", "-c", "-parse-as-library", "-swift-version", "6",
                           "-strict-memory-safety", "-module-name", "Query", "-I", str(products), "-o", str(result),
                           str(source)] + ([] if name == "B pack" else [str(REFERENCE)])
                if platform.system() == "Darwin":
                    command += ["-target", "arm64-apple-macosx15.0"]
                runs = []
                for _ in range(3):
                    sample = compile_once(command, args.compile_limit)
                    runs.append(sample)
                    if sample is None:
                        break
                entry = {"builder": name, "columns": columns, "runs": runs}
                if runs[-1] is not None:
                    entry["codeBytes"] = int(output(shutil.which("size"), result).splitlines()[1].split()[0])
                compiled.append(entry)
                print(name, columns, runs[-1] or f"over {args.compile_limit:g} s", flush=True)

    sources = sorted([*(ROOT / "Sources/SQL").rglob("*.swift"), *PACKAGE.rglob("Sources/**/*.[chs]*"), REFERENCE,
                      pathlib.Path(__file__).resolve()])
    report = {
        "format": "swift-sql-authoring-costs-v1",
        "recordedAtUTC": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "swift": output(*prefix, "swiftc", "--version").strip(), "system": f"{platform.system()} {platform.machine()}",
        "processor": processor(),
        "sourceSHA256": {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest()
                         for p in sources if p.is_file()},
        "statements": statements, "optimizedCompile": {"limitSeconds": args.compile_limit, "projections": compiled}}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=1) + "\n")


if __name__ == "__main__":
    main()
