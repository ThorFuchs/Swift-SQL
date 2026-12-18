#!/usr/bin/env python3
"""Qualify and measure matched static SQL builder variants on Linux."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import platform
import re
import shutil
import signal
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
    h = hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def inputs():
    paths = [ROOT / 'Package.swift', ROOT / 'Tools/static_builder_benchmark.py',
             ROOT / 'Tools/runtime_benchmark.py', ROOT / 'Tests/SQLTests/ReferenceProjectionBuilders.swift']
    paths += sorted((ROOT / 'Sources/SQL').rglob('*.swift'))
    return {str(p.relative_to(ROOT)): digest(p) for p in paths}


def target_name(variant, count):
    return {'A-list': 'A', 'B-pack': 'B', 'C-partial': 'C'}[variant] + str(count)


def source(variant, count):
    opening = {'A-list': 'try listSelect', 'B-pack': 'Select', 'C-partial': 'try partialSelect'}[variant]
    lines = ['import Dispatch', 'import Foundation', 'import SQL', '',
             'func construct() throws -> Select {',
             '    let shared = Literal(.integer(9)).subtracting(Literal(.integer(4)).subtracting(Literal(.integer(1))))',
             f'    return {opening} {{']
    for i in range(count):
        lines.append('        ' + (f'Bind(.integer({i}))' if i % 2 == 0 else 'shared.as("s")'))
    lines += ['    }', '}', '', f'let variant = "{variant}"', f'let count = {count}',
              'let args = CommandLine.arguments', 'precondition(args.count == 3)',
              'let iterations = Int(args[1])!', 'let mode = args[2]',
              'precondition(iterations > 0 && (mode == "construct-and-emit" || mode == "emit-reused"))',
              'let expectedSQL = "SELECT " + (0..<count).map { i in',
              '    i.isMultiple(of: 2) ? "?\\(i / 2 + 1)" : "(9 - (4 - 1)) AS \\\"s\\\""',
              '}.joined(separator: ", ")',
              'let expectedBindings: [SQLValue] = (0..<count).filter { $0.isMultiple(of: 2) }.map { .integer(Int64($0)) }',
              'let query = try construct()', 'let verified = try query.emit()',
              'precondition(verified.sql == expectedSQL && verified.bindings == expectedBindings)',
              'for _ in 0..<5 { _ = try query.emit() }',
              'var checksum = 0', 'let start = DispatchTime.now().uptimeNanoseconds',
              'for _ in 0..<iterations {',
              '    let item = mode == "emit-reused" ? query : try construct()',
              '    let rendered = try item.emit()',
              '    checksum += rendered.sql.utf8.count + rendered.bindings.count',
              '}', 'let elapsed = DispatchTime.now().uptimeNanoseconds - start',
              'precondition(checksum == iterations * (expectedSQL.utf8.count + expectedBindings.count))',
              'let result: [String: Any] = ["variant": variant, "children": count, "iterations": iterations,',
              '    "mode": mode, "elapsedNanoseconds": elapsed, "checksum": checksum,',
              '    "sqlBytes": expectedSQL.utf8.count, "bindings": expectedBindings.count]',
              'print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), as: UTF8.self))', '']
    return '\n'.join(lines)


def build(command, cwd, log, timeout):
    started = time.monotonic()
    with log.open('wb') as output:
        proc = subprocess.Popen(command, cwd=cwd, stdout=output, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            proc.wait(timeout=timeout)
            timed_out = False
        except subprocess.TimeoutExpired:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            proc.wait()
            timed_out = True
        except BaseException:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            proc.wait()
            raise
    return {'exitCode': proc.returncode, 'timedOut': timed_out, 'elapsedSeconds': time.monotonic()-started,
            'logSHA256': digest(log), 'failureTail': log.read_text(errors='replace')[-2000:] if proc.returncode else ''}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--swift', default=shutil.which('swift'))
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--iterations', type=int, default=100)
    parser.add_argument('--repetitions', type=int, default=3)
    parser.add_argument('--build-timeout', type=float, default=300)
    parser.add_argument('--sample-timeout', type=float, default=30)
    args = parser.parse_args()
    if platform.system() != 'Linux' or platform.machine() != 'x86_64' or not hasattr(os, 'wait4'):
        parser.error('Linux x86_64 with wait4 is required')
    if not args.swift or not 1 <= args.iterations <= 10000 or not 1 <= args.repetitions <= 20 or not 0 < args.build_timeout <= 600 or not 0 < args.sample_timeout <= 300:
        parser.error('Swift, bounded positive iterations, repetitions and timeouts are required')
    version = subprocess.run([args.swift, '--version'], check=True, capture_output=True, text=True, timeout=30).stdout.strip()
    if not re.search(r'^Swift version 6\.4\.2(?:\s|$)', version):
        parser.error('Swift 6.4.2 is required')
    before = inputs()
    driver_hash = digest(Path(shutil.which(args.swift) or args.swift).resolve())
    helper_spec = importlib.util.spec_from_file_location('runtime_benchmark', ROOT / 'Tools/runtime_benchmark.py')
    helper = importlib.util.module_from_spec(helper_spec)
    helper_spec.loader.exec_module(helper)
    start = datetime.now(timezone.utc).isoformat()
    out = args.output.resolve().parent
    generated = out / 'generated-consumer'
    scratch = out / 'build'
    if generated.exists() or scratch.exists():
        raise RuntimeError('generated consumer or build already exists; choose a fresh output directory')
    generated.mkdir(parents=True)
    targets, generated_hashes = [], {}
    for count in COUNTS:
        for variant in VARIANTS:
            name = target_name(variant, count)
            directory = generated / 'Sources' / name
            directory.mkdir(parents=True)
            (directory / 'main.swift').write_text(source(variant, count))
            shutil.copyfile(ROOT / 'Tests/SQLTests/ReferenceProjectionBuilders.swift', directory / 'ReferenceProjectionBuilders.swift')
            generated_hashes[name] = digest(directory / 'main.swift')
            targets.append(f'.executableTarget(name: "{name}", dependencies: [.product(name: "SQL", package: "Swift-SQL")])')
    manifest = '''// swift-tools-version: 6.4
import PackageDescription
let package = Package(name: "StaticBuilderWitness", dependencies: [.package(path: %s)],
    targets: [%s], swiftLanguageModes: [.v6])
''' % (json.dumps(str(ROOT)), ',\n        '.join(targets))
    manifest_path = generated / 'Package.swift'
    manifest_path.write_text(manifest)
    manifest_hash = digest(manifest_path)
    reference_hash = digest(ROOT / 'Tests/SQLTests/ReferenceProjectionBuilders.swift')
    builds, binaries = [], {}
    for count in COUNTS:
        for variant in VARIANTS:
            name = target_name(variant, count)
            cmd = [args.swift, 'build', '--package-path', str(generated), '--scratch-path', str(scratch),
                   '--product', name, '-c', 'release', *FLAGS]
            result = build(cmd, ROOT, out / f'build-{name}.log', args.build_timeout)
            result.update(variant=variant, children=count, target=name)
            binary = scratch / 'out/Products/Release-linux-x86_64' / name
            if result['exitCode'] == 0 and not binary.is_file():
                result['failureTail'] = 'Build exited successfully but expected executable is absent'
                result['exitCode'] = -1
            if result['exitCode'] == 0:
                result.update(binarySHA256=digest(binary), binaryBytes=binary.stat().st_size)
                binaries[name] = binary
            builds.append(result)
            print(f'{name} build exit={result["exitCode"]} timeout={result["timedOut"]} seconds={result["elapsedSeconds"]:.2f}', flush=True)
    results, sample_failures = [], []
    for count in COUNTS:
        for mode in MODES:
            for rep in range(args.repetitions):
                order = VARIANTS[rep % 3:] + VARIANTS[:rep % 3]
                for variant in order:
                    name = target_name(variant, count)
                    if name not in binaries:
                        continue
                    try:
                        item = helper.sample([str(binaries[name]), str(args.iterations), mode], out, args.sample_timeout)
                        if (item['variant'], item['children'], item['iterations'], item['mode']) != (variant, count, args.iterations, mode):
                            raise RuntimeError('witness identity mismatch')
                    except (TimeoutError, RuntimeError, OSError, ValueError, KeyError) as error:
                        sample_failures.append({'variant': variant, 'children': count, 'mode': mode,
                                                'repetition': rep + 1, 'error': str(error)[-2000:]})
                        print(f'{name} {mode} sample HOLD: {error}', flush=True)
                        continue
                    item['repetition'] = rep + 1
                    results.append(item)
    if before != inputs() or digest(Path(shutil.which(args.swift) or args.swift).resolve()) != driver_hash:
        raise RuntimeError('source inputs or compiler driver changed during measurement')
    if digest(manifest_path) != manifest_hash:
        raise RuntimeError('generated manifest changed during measurement')
    for name, generated_hash in generated_hashes.items():
        directory = generated / 'Sources' / name
        if digest(directory / 'main.swift') != generated_hash or digest(directory / 'ReferenceProjectionBuilders.swift') != reference_hash:
            raise RuntimeError(f'generated consumer source changed during measurement: {name}')
    for record in builds:
        if record['exitCode'] == 0 and digest(binaries[record['target']]) != record['binarySHA256']:
            raise RuntimeError('witness binary changed during measurement')
    groups = []
    for count in COUNTS:
        for mode in MODES:
            for variant in VARIANTS:
                group = [s for s in results if (s['children'], s['mode'], s['variant']) == (count, mode, variant)]
                if group:
                    groups.append({'children': count, 'mode': mode, 'variant': variant, 'samples': len(group),
                        'medianNanoseconds': statistics.median(s['elapsedNanoseconds'] for s in group),
                        'medianPeakRSSKiB': statistics.median(s['processPeakRSSKiB'] for s in group),
                        'medianOperationsPerSecond': statistics.median(args.iterations * 1e9 / s['elapsedNanoseconds'] for s in group)})
    expected_samples = len(VARIANTS) * len(COUNTS) * len(MODES) * args.repetitions
    status = 'PASS_LOCAL_STATIC_WITNESS' if len(binaries) == 9 and len(results) == expected_samples else 'PARTIAL_HOLD'
    receipt = {'schema': 'swift-sql-static-builder-runtime-v1', 'status': status, 'startedAtUTC': start,
               'finishedAtUTC': datetime.now(timezone.utc).isoformat(), 'swift': version, 'swiftDriverSHA256': driver_hash,
               'host': platform.platform(), 'machine': platform.machine(), 'configuration': 'release', 'strictFlags': list(FLAGS),
               'buildTimeoutSeconds': args.build_timeout, 'sampleTimeoutSeconds': args.sample_timeout, 'iterationsPerSample': args.iterations,
               'repetitions': args.repetitions, 'expectedSamples': expected_samples, 'builds': builds, 'samples': results, 'sampleFailures': sample_failures,
               'summary': groups, 'inputSHA256': before, 'generatedSourcesSHA256': generated_hashes,
               'generatedManifestSHA256': manifest_hash, 'rssMethod': 'Linux wait4 ru_maxrss per fresh witness process, KiB',
               'limitations': ['Statically written, mixed bind/nested-expression projection shapes on one Linux host; not the full authoring matrix.',
                   'Each binary includes consumer and SQL code; its size is not the isolated builder contribution and shared libraries are excluded.',
                   'Builds run sequentially with a shared SwiftPM scratch path; their times are not comparable cold compiler benchmarks.',
                   'Samples warm the same query five times; process RSS includes startup, correctness checks and warmup.',
                   'No allocation counts, IDE UI latency, native SQLite execution or Apple platform qualification is inferred.']}
    args.output.write_text(json.dumps(receipt, indent=2)+'\n')
    print(f'{status}: {len(results)}/{expected_samples} samples -> {args.output}', flush=True)
    if status != 'PASS_LOCAL_STATIC_WITNESS':
        raise SystemExit(1)


if __name__ == '__main__':
    main()
