#!/usr/bin/env python3
"""Typecheck real SQL projection builders; this is not a runtime benchmark.

Run `swift build` first, then:
  python3 Tools/builder_benchmark.py --swift /path/to/swift --output receipt.json

The exact test reference source participates in every compiler process. A is
ListProjectionBuilder, B is the package's parameter-pack SQLBuilder, and C is
PartialProjectionBuilder. No compiler outputs are retained in the repository.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import signal
import statistics
import subprocess
import tempfile
import time


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def query_source(variant: str, children: int) -> str:
    opening = {
        "A-list": "try listSelect",
        "B-pack": "Select",
        "C-partial": "try partialSelect",
    }[variant]
    lines = ["import SQL", f"let query = {opening} {{"]
    for index in range(children):
        if index % 3 == 0:
            item = f"Bind(.integer({index}))"
        elif index % 3 == 1:
            item = f'Literal(.text("item-{index}")).as("c{index}")'
        else:
            item = (
                "Literal(.integer(9)).subtracting("
                "Literal(.integer(4)).subtracting("
                f'Literal(.integer(1)))).as("c{index}")'
            )
        lines.append("    " + item)
    lines.extend(["}", "let projectionCount = query.projection.count", ""])
    return "\n".join(lines)


def run_sample(command: list[str], timeout: float, cwd: Path) -> dict:
    started = time.perf_counter()
    process = subprocess.Popen(
        command, cwd=cwd, text=True, stdout=subprocess.PIPE,
        stderr=subprocess.PIPE, start_new_session=True,
    )
    timed_out = False
    try:
        stdout, stderr = process.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        timed_out = True
        os.killpg(process.pid, signal.SIGKILL)
        stdout, stderr = process.communicate()
    return {
        "exit_code": process.returncode,
        "timed_out": timed_out,
        "wall_seconds": time.perf_counter() - started,
        "diagnostics": (stdout + stderr)[-8000:] if process.returncode else "",
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--swift", default=shutil.which("swift"))
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--timeout", type=float, default=15.0)
    arguments = parser.parse_args()
    if not arguments.swift or arguments.timeout <= 0:
        parser.error("An available Swift compiler and a positive timeout are required")

    root = Path(__file__).resolve().parents[1]
    swift = Path(arguments.swift).resolve()
    # Do not resolve the swift driver's symlink when finding its swiftc sibling.
    swiftc = Path(arguments.swift).absolute().parent / "swiftc"
    if not swiftc.is_file():
        parser.error(f"swiftc is missing beside {arguments.swift}")
    version = subprocess.run(
        [str(swiftc), "--version"], capture_output=True, text=True, check=True,
    ).stdout.strip()
    if "Swift version 6.4.2" not in version:
        parser.error("This qualification is pinned to Swift 6.4.2")

    bin_output = subprocess.run(
        [str(arguments.swift), "build", "--show-bin-path"], cwd=root,
        capture_output=True, text=True, check=True,
    ).stdout.strip()
    bin_path = Path(bin_output.splitlines()[-1])
    candidates = [bin_path, bin_path / "Modules"]
    module_dir = next(
        (path for path in candidates if (path / "SQL.swiftmodule").exists()), None,
    )
    if module_dir is None:
        parser.error("SQL.swiftmodule is absent; build this package in debug mode first")

    reference = root / "Tests/SQLTests/ReferenceProjectionBuilders.swift"
    reference_hash = sha256(reference)
    source_paths = sorted((root / "Sources/SQL").rglob("*.swift"))
    source_hashes = {str(path.relative_to(root)): sha256(path) for path in source_paths}
    module = module_dir / "SQL.swiftmodule"
    module_files = [module] if module.is_file() else sorted(path for path in module.rglob("*") if path.is_file())
    module_hashes = {str(path.relative_to(module_dir)): sha256(path) for path in module_files}
    sources = {
        f"{variant}/{count}": query_source(variant, count)
        for variant in ["A-list", "B-pack", "C-partial"] for count in [20, 100, 500]
    }
    sample_hashes = {
        key: hashlib.sha256(source.encode("utf-8")).hexdigest()
        for key, source in sources.items()
    }
    gnu_time = Path("/usr/bin/time")
    use_time = platform.system() == "Linux" and gnu_time.is_file()
    samples = []
    variants = ["A-list", "B-pack", "C-partial"]
    with tempfile.TemporaryDirectory(prefix="swift-sql-builders-") as temporary:
        scratch = Path(temporary)
        source = scratch / "main.swift"
        memory = scratch / "peak-rss.txt"
        for count in [20, 100, 500]:
            for repetition in range(3):
                # Rotate variant order across repetitions; this does not remove
                # host/cache effects, which remain an explicit limitation.
                order = variants[repetition:] + variants[:repetition]
                for variant in order:
                    source.write_text(sources[f"{variant}/{count}"], encoding="utf-8")
                    command = [
                        str(swiftc), "-typecheck", "-swift-version", "6",
                        "-strict-concurrency=complete", "-strict-memory-safety",
                        "-Werror", "StrictMemorySafety", "-I", str(module_dir),
                        "-module-name", "BuilderBenchmark",
                        str(reference), str(source),
                    ]
                    if use_time:
                        memory.unlink(missing_ok=True)
                        command = [str(gnu_time), "-f", "%M", "-o", str(memory)] + command
                    sample = run_sample(command, arguments.timeout, root)
                    sample.update(variant=variant, children=count, repetition=repetition + 1)
                    sample["peak_rss_kib"] = None
                    if use_time and memory.exists():
                        for line in reversed(memory.read_text().splitlines()):
                            if line.isdigit():
                                sample["peak_rss_kib"] = int(line)
                                break
                    samples.append(sample)
                    print(
                        f"{variant} children={count} repeat={repetition + 1} "
                        f"exit={sample['exit_code']} seconds={sample['wall_seconds']:.4f}",
                        flush=True,
                    )

    # Refuse to attach a stale source fingerprint to a run made during edits.
    unchanged = (
        reference_hash == sha256(reference)
        and source_hashes == {
            str(path.relative_to(root)): sha256(path)
            for path in sorted((root / "Sources/SQL").rglob("*.swift"))
        }
        and module_hashes == {
            str(path.relative_to(module_dir)): sha256(path) for path in module_files
        }
    )
    successful = [sample for sample in samples if sample["exit_code"] == 0]
    summary = []
    for count in [20, 100, 500]:
        for variant in variants:
            group = [s for s in successful if s["children"] == count and s["variant"] == variant]
            summary.append({
                "children": count,
                "variant": variant,
                "successful_samples": len(group),
                "median_wall_seconds": statistics.median(s["wall_seconds"] for s in group) if group else None,
                "median_peak_rss_kib": statistics.median(s["peak_rss_kib"] for s in group)
                if group and all(s["peak_rss_kib"] is not None for s in group) else None,
            })
    receipt = {
        "schema": "swift-sql-builder-typecheck-v1",
        "status": "PASS_TYPECHECK" if len(successful) == 27 and unchanged else "INCOMPLETE",
        "toolchain": version,
        "platform": platform.platform(),
        "compiler_driver": str(swift),
        "module_directory": str(module_dir),
        "expected_samples": 27,
        "successful_samples": len(successful),
        "benchmark_script_sha256": sha256(Path(__file__)),
        "package_manifest_sha256": sha256(root / "Package.swift"),
        "reference_source": str(reference.relative_to(root)),
        "reference_sha256": reference_hash,
        "source_hashes": source_hashes,
        "module_hashes": module_hashes,
        "generated_source_hashes": sample_hashes,
        "sources_unchanged_during_run": unchanged,
        "timeout_seconds": arguments.timeout,
        "samples": samples,
        "summary": summary,
        "limitations": [
            "Typecheck subprocess wall time, not query construction, emission or execution performance.",
            "One Linux host, three repetitions, flat projections with mixed real AST expressions.",
            "Common reference definitions are compiled in every variant; SQL uses the prebuilt debug module.",
            "Process startup, import caching and concurrent host load are not isolated.",
            "Peak RSS is supplied by GNU time when available, not an allocator-specific measurement.",
            "This run does not qualify Apple deployment targets, WASI, IDE latency, binary size or incremental builds.",
        ],
    }
    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    arguments.output.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": receipt["status"], "output": str(arguments.output), "summary": summary}, indent=2))
    if receipt["status"] != "PASS_TYPECHECK":
        raise SystemExit(1)


if __name__ == "__main__":
    main()
