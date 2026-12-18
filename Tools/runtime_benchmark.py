#!/usr/bin/env python3
"""Measure matched optimized builder construction and emission on Linux.

This produces source-hashed local observations, not an allocation or IDE claim.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import signal
import shutil
import statistics
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
VARIANTS = ('A-list', 'B-pack', 'C-partial')
COUNTS = (20, 100, 500)
MODES = ('construct-and-emit', 'emit-reused')
FLAGS = ('-Xswiftc', '-strict-concurrency=complete', '-Xswiftc', '-strict-memory-safety',
         '-Xswiftc', '-Werror', '-Xswiftc', 'StrictMemorySafety')


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def inputs():
    paths = [ROOT / 'Package.swift', ROOT / 'Tests/SQLTests/ReferenceProjectionBuilders.swift',
             ROOT / 'Tools/RuntimeBenchmark/main.swift', ROOT / 'Tools/runtime_benchmark.py']
    paths += sorted((ROOT / 'Sources/SQL').rglob('*.swift'))
    return {str(p.relative_to(ROOT)): digest(p) for p in paths}


def sample(command, directory, timeout):
    # wait4 reports the individual child's maximum RSS, not a cumulative child max.
    out = directory / 'sample.stdout'
    err = directory / 'sample.stderr'
    started = time.monotonic()
    with out.open('wb') as stdout, err.open('wb') as stderr:
        proc = subprocess.Popen(command, stdout=stdout, stderr=stderr, cwd=ROOT, start_new_session=True)
        try:
            while True:
                pid, status, usage = os.wait4(proc.pid, os.WNOHANG)
                if pid:
                    break
                if time.monotonic() - started > timeout:
                    raise TimeoutError(f'witness exceeded {timeout} seconds')
                time.sleep(0.01)
        except BaseException:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            os.wait4(proc.pid, 0)
            proc.returncode = -signal.SIGKILL
            raise
        proc.returncode = os.waitstatus_to_exitcode(status)
    wall = time.monotonic() - started
    if proc.returncode != 0:
        raise RuntimeError(f'witness failed ({proc.returncode}): {err.read_text()[-4000:]}')
    result = json.loads(out.read_text())
    result.update(processWallSeconds=wall, processPeakRSSKiB=usage.ru_maxrss)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--swift', default=shutil.which('swift'))
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--iterations', type=int, default=100)
    parser.add_argument('--repetitions', type=int, default=3)
    parser.add_argument('--sample-timeout', type=float, default=30.0)
    args = parser.parse_args()
    if platform.system() != 'Linux' or not hasattr(os, 'wait4'):
        parser.error('This witness requires Linux wait4; other hosts require separate qualification')
    if not args.swift or not 1 <= args.iterations <= 10000 or not 1 <= args.repetitions <= 20 or not 0 < args.sample_timeout <= 300:
        parser.error('Swift, 1..10000 iterations, 1..20 repetitions and a timeout in (0, 300] are required')
    version = subprocess.run([args.swift, '--version'], check=True, capture_output=True, text=True).stdout.strip()
    if 'Swift version 6.4.2' not in version:
        parser.error('Swift 6.4.2 is required')
    before = inputs()
    started_at = datetime.now(timezone.utc).isoformat()
    out_dir = args.output.resolve().parent
    generated = out_dir / 'generated-consumer'
    source_dir = generated / 'Sources/RuntimeBenchmark'
    source_dir.mkdir(parents=True, exist_ok=True)
    unexpected = [p for p in source_dir.iterdir() if p.name not in ('main.swift', 'ReferenceProjectionBuilders.swift')]
    if unexpected:
        raise RuntimeError(f'unexpected generated consumer sources: {unexpected}')
    shutil.copyfile(ROOT / 'Tools/RuntimeBenchmark/main.swift', source_dir / 'main.swift')
    shutil.copyfile(ROOT / 'Tests/SQLTests/ReferenceProjectionBuilders.swift', source_dir / 'ReferenceProjectionBuilders.swift')
    manifest = '''// swift-tools-version: 6.4
import PackageDescription
let package = Package(name: "RuntimeBenchmark", dependencies: [.package(path: %s)],
    targets: [.executableTarget(name: "RuntimeBenchmark", dependencies: [.product(name: "SQL", package: "Swift-SQL")])],
    swiftLanguageModes: [.v6])
''' % json.dumps(str(ROOT))
    (generated / 'Package.swift').write_text(manifest)
    build_path = out_dir / 'build'
    command = [args.swift, 'build', '--package-path', str(generated), '--scratch-path', str(build_path), '-c', 'release', *FLAGS]
    with (out_dir / 'build.log').open('w') as log:
        subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=300)
    path_cmd = [args.swift, 'build', '--package-path', str(generated), '--scratch-path', str(build_path), '-c', 'release', '--show-bin-path', *FLAGS]
    bin_path = subprocess.run(path_cmd, cwd=ROOT, capture_output=True, text=True, check=True, timeout=60).stdout.strip().splitlines()[-1]
    binary = Path(bin_path) / 'RuntimeBenchmark'
    if not binary.is_file():
        raise RuntimeError(f'expected optimized executable missing: {binary}')
    # Limit controls run in separate processes so their large temporary lists do not
    # dominate the peak RSS of every measured query shape.
    limits = []
    for variant in VARIANTS:
        control = sample([str(binary), variant, '20', '1', 'construct-and-emit', 'limit'], out_dir, args.sample_timeout)
        if control['variant'] != variant or not control['limitChecked']:
            raise RuntimeError('clause-limit control did not execute')
        limits.append(control)
    results = []
    for count in COUNTS:
        for mode in MODES:
            for rep in range(args.repetitions):
                order = VARIANTS[rep % len(VARIANTS):] + VARIANTS[:rep % len(VARIANTS)]
                for variant in order:
                    result = sample([str(binary), variant, str(count), str(args.iterations), mode], out_dir, args.sample_timeout)
                    if result['limitChecked'] or (result['variant'], result['children'], result['mode'], result['iterations']) != (variant, count, mode, args.iterations):
                        raise RuntimeError('witness identity mismatch')
                    result['repetition'] = rep + 1
                    results.append(result)
                    print(f'{variant} n={count} {mode} run={rep + 1}: {result["elapsedNanoseconds"] / 1e6:.3f} ms', flush=True)
    after = inputs()
    if before != after:
        raise RuntimeError('source inputs changed during measurement')
    groups = []
    for count in COUNTS:
        for mode in MODES:
            for variant in VARIANTS:
                group = [s for s in results if (s['children'], s['mode'], s['variant']) == (count, mode, variant)]
                groups.append({'children': count, 'mode': mode, 'variant': variant, 'samples': len(group),
                               'medianNanoseconds': statistics.median(s['elapsedNanoseconds'] for s in group),
                               'medianPeakRSSKiB': statistics.median(s['processPeakRSSKiB'] for s in group),
                               'medianOperationsPerSecond': statistics.median(args.iterations * 1e9 / s['elapsedNanoseconds'] for s in group)})
    receipt = {'schema': 'swift-sql-builder-runtime-v1', 'status': 'PASS_LOCAL_WITNESS', 'swift': version,
               'host': platform.platform(), 'machine': platform.machine(), 'configuration': 'release',
               'startedAtUTC': started_at, 'finishedAtUTC': datetime.now(timezone.utc).isoformat(),
               'strictFlags': list(FLAGS), 'warmupEmissionsPerProcess': 5,
               'sampleCount': len(results), 'iterationsPerSample': args.iterations, 'sampleTimeoutSeconds': args.sample_timeout, 'limitControls': limits, 'samples': results,
               'summary': groups, 'inputSHA256': before, 'generatedManifestSHA256': digest(generated / 'Package.swift'),
               'binarySHA256': digest(binary), 'binaryBytes': binary.stat().st_size,
               'rssMethod': 'Linux wait4 ru_maxrss per fresh witness process, KiB',
               'limitations': ['Single Linux host; process and host load are not isolated.',
                   'Each process warms the same query before measurement; process RSS also includes startup, correctness checks and warmup.',
                   'The binary contains all variants and the SQL module; size is not attributed to individual builders.',
                   'Allocator-specific allocation counts, IDE latency, native SQLite execution, Apple and WASI are not measured; see the checkpoint for the failed libmemusage probe.',
                   'Dynamic list/branch shapes are measured; this is not the full F4 matched A/B/C matrix.']}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, indent=2) + '\n')
    print(f'PASS_LOCAL_WITNESS {len(results)} samples -> {args.output}')


if __name__ == '__main__':
    main()
