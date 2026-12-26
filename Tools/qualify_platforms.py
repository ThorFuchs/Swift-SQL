#!/usr/bin/env python3
"""Runs the core, the opt-in adapter and two external consumers with Swift 6.4.2.

Lanes: linux, macos, and ios (simulator tests plus a build for devices). The compiler
rejections and the native SQL oracle stay in Tools/qualify.py.
"""
import argparse
import datetime
import hashlib
import json
import os
import pathlib
import platform
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
CONSUMER = ROOT / "Tools/ConsumerWitness"
ADAPTER = ROOT / "Tools/AdapterWitness"
CORE_TESTS, ADAPTER_TESTS, RESULT_TESTS = 137, 17, 4
WITNESS_TESTS = ADAPTER_TESTS + RESULT_TESTS + 1
# The adapter witness pins the oldest admitted Swift-SQLite; the root package's own
# adapter tests resolve the newest one its range admits.
SQLITE = ("1.7.0", "290b00d50041cbb4c7679a2eac36f07dce13e185")
LINUX_ENGINE = "3.54.1"
FLAGS = ["-Xswiftc", "-strict-concurrency=complete", "-Xswiftc", "-strict-memory-safety",
         "-Xswiftc", "-Werror", "-Xswiftc", "StrictMemorySafety"]


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lane", choices=["linux", "macos", "ios"], required=True)
    parser.add_argument("--output-dir", type=pathlib.Path, required=True)
    args = parser.parse_args()
    out = args.output_dir.resolve()
    out.mkdir(parents=True, exist_ok=True)
    swift = ["swift"] if args.lane == "linux" else ["xcrun", "swift"]
    report = {"format": "swift-sql-platforms-v1", "lane": args.lane, "status": "HOLD", "steps": [], "tests": {},
              "recordedAtUTC": datetime.datetime.now(datetime.timezone.utc).isoformat(),
              "host": platform.platform(), "architecture": platform.machine(),
              "notAdmitted": ["physical iOS devices", "minimum OS runtimes unless observed",
                              "native SQL oracle on this lane", "release"]}

    def run(label, command, cwd=ROOT, timeout=1800):
        proc = subprocess.run([str(x) for x in command], cwd=cwd, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, timeout=timeout)
        (out / (label + ".log")).write_bytes(proc.stdout)
        report["steps"].append({"name": label, "exitCode": proc.returncode,
                                "logSHA256": hashlib.sha256(proc.stdout).hexdigest()})
        text = proc.stdout.decode("utf-8", errors="replace")
        if proc.returncode:
            print(text[-6000:], file=sys.stderr)
        require(proc.returncode == 0, f"{label} exited {proc.returncode}")
        print("PASS", label, flush=True)
        return text

    def structured(label, command, key, cwd=ROOT):
        # Xcode can print package-resolution lines before the JSON object.
        log = run(label, command, cwd=cwd)
        found = []
        for match in re.finditer(r"(?m)^\{", log):
            try:
                value, _ = json.JSONDecoder().raw_decode(log, match.start())
            except ValueError:
                continue
            if any(k in value for k in key):
                found.append(value)
        require(len(found) == 1, f"{label}: expected one JSON object")
        return found[0]

    def tests(label, package, expected, *options):
        log = run(label, [*swift, "test", "--package-path", package, *options, *FLAGS])
        # Without the trait the adapter's test target is empty and reports zero tests.
        lines = re.findall(r"Test run with (\d+) tests([^\n]*)", log)
        counts = sorted(int(n) for n, _ in lines if int(n))
        require(counts == sorted(expected) and all("passed" in rest for _, rest in lines),
                f"{label}: unexpected test runs {lines}")
        report["tests"][label] = sum(counts)
        return log

    def engine(label, log):
        match = re.search(r"SQLITE-ENGINE ([^|\n]+) \| ([^|\n]+) \| ([^\n]*)", log)
        require(match, f"{label}: the engine wasn't reported")
        require(args.lane != "linux" or match[1] == LINUX_ENGINE, f"{label}: engine {match[1]}")
        report["sqlite"] = {"version": match[1], "sourceID": match[2], "compileOptions": match[3].split()}

    def sqlite_revision(label, parent):
        checkouts = [p for p in parent.iterdir() if p.name.lower() == "swift-sqlite"]
        require(len(checkouts) == 1, "one Swift-SQLite checkout expected")
        return run(label, ["git", "-c", "safe.directory=*", "-C", checkouts[0], "rev-parse", "HEAD"]).strip()

    def sqlite_pin(label, parent):
        head = sqlite_revision(label, parent)
        require(head == SQLITE[1], f"Swift-SQLite is at {head}")

    def lockfile():
        pins = json.loads((ADAPTER / "Package.resolved").read_text())["pins"]
        actual = [(p["identity"], p["state"].get("version"), p["state"]["revision"]) for p in pins]
        require(actual == [("swift-sqlite", *SQLITE)], f"unexpected lock file: {actual}")

    def tracked_changes(label):
        return run(label, ["git", "-c", "safe.directory=*", "status", "--porcelain", "--untracked-files=no"]).strip()

    try:
        report["sourceCommit"] = run("commit", ["git", "-c", "safe.directory=*", "rev-parse", "HEAD"]).strip()
        require(not tracked_changes("git-status"), "a clean checkout is required")
        report["swift"] = run("compiler", [*swift, "--version"]).strip()
        require(re.search(r"Swift version 6\.4\.2(?:\s|$)", report["swift"]), "Swift 6.4.2 isn't selected")
        if args.lane != "linux":
            require(platform.system() == "Darwin", "a Mac is required")
            report["developerDir"] = os.environ.get("DEVELOPER_DIR")
            report["xcode"] = run("xcode", ["xcodebuild", "-version"]).strip()
            report["macOS"] = run("macos-version", ["sw_vers"]).strip()
        lockfile()
        report["status"] = "FAIL"
        if args.lane == "ios":
            sdk = run("sim-sdk", ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"]).strip()
            devices = structured("simulators", ["xcrun", "simctl", "list", "devices", "available", "-j"],
                                 ["devices"])["devices"]
            choices = []
            for runtime, entries in devices.items():
                match = re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-(\d+(?:-\d+)+)", runtime)
                version = match.group(1).split("-") if match else []
                if version[:2] == sdk.split(".")[:2]:
                    choices += [(version, d) for d in entries if d["name"].startswith("iPhone")]
            require(choices, "no iPhone simulator matches the SDK")
            version, device = choices[0]
            report["simulator"] = {"runtime": ".".join(version), "name": device["name"]}
            strict = ["OTHER_SWIFT_FLAGS=$(inherited) -strict-memory-safety -Werror StrictMemorySafety"]
            # The flags would also reach Swift-SQLite, so the adapter witness goes without.
            for name, package, schemes, count, flags in (
                    ("core", ROOT, ["Swift-SQL-Package"], CORE_TESTS, strict),
                    ("adapter", ADAPTER, ["AdapterWitness-Package", "AdapterWitness"], WITNESS_TESTS, [])):
                listing = structured(name + "-schemes", ["xcodebuild", "-list", "-json"], ["workspace", "project"], cwd=package)
                available = listing.get("workspace", listing.get("project", {})).get("schemes", [])
                scheme = next((s for s in schemes if s in available), None)
                require(scheme, f"no package scheme: {available}")
                clones = out / (name + "-clones")
                common = ["xcodebuild", "-scheme", scheme, "-clonedSourcePackagesDirPath", clones,
                          "CODE_SIGNING_ALLOWED=NO", "SWIFT_STRICT_CONCURRENCY=complete", *flags]
                for mode in ("Debug", "Release"):
                    label = f"{name}-simulator-{mode.lower()}"
                    bundle = out / (label + ".xcresult")
                    log = run(label, common + ["-configuration", mode, "-destination",
                              "platform=iOS Simulator,id=" + device["udid"], "-derivedDataPath",
                              out / (name + "-simulator"), "-resultBundlePath", bundle, "ENABLE_TESTABILITY=YES", "test"],
                              cwd=package)
                    summary = structured(label + "-summary", ["xcrun", "xcresulttool", "get", "test-results", "summary",
                                         "--format", "json", "--path", bundle], ["totalTestCount"])
                    require(summary.get("totalTestCount") == summary.get("passedTests") == count,
                            f"{label}: unexpected summary {summary}")
                    report["tests"][label] = count
                    if name == "adapter":
                        engine(label, log)
                run(name + "-device-release", common + ["-configuration", "Release", "-destination",
                    "generic/platform=iOS", "-derivedDataPath", out / (name + "-device"),
                    "IPHONEOS_DEPLOYMENT_TARGET=18.0", "build"], cwd=package)
            sqlite_pin("adapter-pin", out / "adapter-clones/checkouts")
        else:
            graph = structured("default-graph", [*swift, "package", "--scratch-path", out / "core", "show-dependencies",
                                                 "--format", "json"], ["dependencies"])
            require(not graph["dependencies"], "the default graph isn't empty")
            for mode in ("debug", "release"):
                tests("core-" + mode, ROOT, [CORE_TESTS], "--scratch-path", out / "core", "-c", mode)
                tests("adapter-" + mode, ROOT, [CORE_TESTS, ADAPTER_TESTS, RESULT_TESTS], "--scratch-path", out / "adapter",
                      "--traits", "SQLiteAdapter", "-c", mode)
            report["newestSwiftSQLite"] = sqlite_revision("adapter-newest", out / "adapter/checkouts")
            log = run("consumer", [*swift, "run", "--package-path", CONSUMER, "--scratch-path", out / "consumer",
                                   "-c", "release", *FLAGS, "SQLConsumerWitness"])
            require("PASS" in log, "the consumer didn't finish")
            engine("adapter-consumer", tests("adapter-consumer", ADAPTER, [WITNESS_TESTS],
                                             "--scratch-path", out / "adapter-consumer"))
            sqlite_pin("adapter-pin", out / "adapter-consumer/checkouts")
        lockfile()
        require(not tracked_changes("git-status-after"), "tracked files changed")
        report["status"] = "PASS"
    except Exception as exc:
        report["reason"] = f"{type(exc).__name__}: {exc}"
        print(report["status"], report["reason"], file=sys.stderr)
    finally:
        (out / "qualification.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    print(json.dumps({k: report.get(k) for k in ("lane", "status", "tests", "simulator", "sqlite")}, indent=2))
    return 0 if report["status"] == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
