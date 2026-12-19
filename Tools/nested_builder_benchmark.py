#!/usr/bin/env python3
"""Measure matched builders with a reused bound expression and native oracle."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import statistics
import subprocess

from runtime_benchmark import FLAGS, sample

ROOT = Path(__file__).resolve().parents[1]
VARIANTS = ('A-list', 'B-pack', 'C-partial')
COUNTS = (20, 100, 300)
MODES = ('construct-and-emit', 'emit-reused')


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def inputs():
    paths = [ROOT / x for x in ('Package.swift', 'Tests/SQLTests/ReferenceProjectionBuilders.swift',
             'Tools/runtime_benchmark.py', 'Tools/nested_builder_benchmark.py',
             'Tools/NestedBuilderBenchmark/main.swift', 'Tools/NestedBuilderBenchmark/oracle.py')]
    return {str(p.relative_to(ROOT)): digest(p) for p in paths + sorted((ROOT / 'Sources/SQL').rglob('*.swift'))}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--swift', default=shutil.which('swift'))
    parser.add_argument('--oracle-python', required=True)
    parser.add_argument('--sqlite-library-dir', type=Path, required=True)
    parser.add_argument('--iterations', type=int, default=30)
    parser.add_argument('--repetitions', type=int, default=3)
    parser.add_argument('--sample-timeout', type=float, default=30)
    args = parser.parse_args()
    if platform.system() != 'Linux' or platform.machine() != 'x86_64' or not hasattr(os, 'wait4'):
        parser.error('Linux x86_64 and wait4 are required')
    if not args.swift or not 1 <= args.iterations <= 1000 or not 1 <= args.repetitions <= 10 or not 0 < args.sample_timeout <= 120:
        parser.error('Swift, bounded positive iterations, repetitions and timeout required')
    version = subprocess.run([args.swift, '--version'], check=True, capture_output=True, text=True, timeout=30).stdout.strip()
    if not re.search(r'^Swift version 6\.4\.2(?:\s|$)', version):
        parser.error('Swift 6.4.2 is required')
    before = inputs()
    started = datetime.now(timezone.utc).isoformat()
    out = args.output.resolve().parent
    source = out / 'consumer/Sources/NestedBuilderBenchmark'
    source.mkdir(parents=True, exist_ok=True)
    if any(p.name not in ('main.swift', 'ReferenceProjectionBuilders.swift') for p in source.iterdir()):
        raise RuntimeError('unexpected generated consumer source')
    shutil.copyfile(ROOT / 'Tools/NestedBuilderBenchmark/main.swift', source / 'main.swift')
    shutil.copyfile(ROOT / 'Tests/SQLTests/ReferenceProjectionBuilders.swift', source / 'ReferenceProjectionBuilders.swift')
    manifest = '''// swift-tools-version: 6.4
import PackageDescription
let package = Package(name: "NestedBuilderBenchmark", dependencies: [.package(path: %s)],
    targets: [.executableTarget(name: "NestedBuilderBenchmark", dependencies: [.product(name: "SQL", package: "Swift-SQL")])],
    swiftLanguageModes: [.v6])
''' % json.dumps(str(ROOT))
    (out / 'consumer/Package.swift').write_text(manifest)
    build = [args.swift, 'build', '--package-path', str(out / 'consumer'), '--scratch-path', str(out / 'build'), '-c', 'release', *FLAGS]
    with (out / 'build.log').open('w') as log:
        subprocess.run(build, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=300)
    bin_path = subprocess.run(build + ['--show-bin-path'], cwd=ROOT, capture_output=True, text=True, check=True, timeout=60).stdout.strip().splitlines()[-1]
    binary = Path(bin_path) / 'NestedBuilderBenchmark'
    artifact_hashes = {str(p): digest(p) for p in (binary, out / 'consumer/Package.swift')}
    fixtures = []
    for count in COUNTS:
        for variant in VARIANTS:
            fixture = sample([str(binary), variant, str(count), '1', 'fixture'], out, args.sample_timeout)
            if (fixture['variant'], fixture['children']) != (variant, count):
                raise RuntimeError('fixture identity mismatch')
            fixtures.append({k: fixture[k] for k in ('variant', 'children', 'sql', 'bindings')})
    fixture_path = out / 'fixtures.json'
    fixture_path.write_text(json.dumps(fixtures, indent=2) + '\n')
    env = os.environ.copy()
    env['LD_LIBRARY_PATH'] = str(args.sqlite_library_dir.resolve())
    oracle_command = [args.oracle_python, '-B', str(ROOT / 'Tools/NestedBuilderBenchmark/oracle.py')]
    native = subprocess.run(oracle_command + [str(fixture_path)], cwd=ROOT, env=env, capture_output=True, text=True, check=True, timeout=30)
    native_result = json.loads(native.stdout)
    library_hash = digest(args.sqlite_library_dir.resolve() / 'libsqlite3.so.0')
    if native_result['librarySHA256'] != library_hash:
        raise RuntimeError('loaded SQLite library differs from the selected library')
    if native_result['status'] != 'PASS_NATIVE_ORACLE' or native_result['fixtures'] != 9:
        raise RuntimeError('native oracle result mismatch')
    bad = [dict(f) for f in fixtures]
    bad[0]['bindings'] = list(bad[0]['bindings'])
    bad[0]['bindings'][0] = 4
    bad_path = out / 'tampered-fixtures.json'
    bad_path.write_text(json.dumps(bad))
    rejection = subprocess.run(oracle_command + [str(bad_path)], cwd=ROOT, env=env, capture_output=True, text=True, timeout=30)
    if rejection.returncode == 0 or 'ordered bind mismatch' not in rejection.stderr:
        raise RuntimeError('tampered bind negative control did not reject as expected')
    wrong_sql = [dict(f) for f in fixtures]
    wrong_sql[0]['sql'] = wrong_sql[0]['sql'].replace(' + ', ' - ', 1)
    if wrong_sql[0]['sql'] == fixtures[0]['sql']:
        raise RuntimeError('could not construct semantic negative control')
    wrong_path = out / 'wrong-sql-fixtures.json'
    wrong_path.write_text(json.dumps(wrong_sql))
    rejection = subprocess.run(oracle_command + [str(wrong_path)], cwd=ROOT, env=env, capture_output=True, text=True, timeout=30)
    if rejection.returncode == 0 or 'native results differ' not in rejection.stderr:
        raise RuntimeError('wrong SQL negative control did not reject as expected')
    results = []
    for count in COUNTS:
        for mode in MODES:
            for rep in range(args.repetitions):
                order = VARIANTS[rep % 3:] + VARIANTS[:rep % 3]
                for variant in order:
                    result = sample([str(binary), variant, str(count), str(args.iterations), mode], out, args.sample_timeout)
                    if (result['variant'], result['children'], result['mode'], result['iterations']) != (variant, count, mode, args.iterations):
                        raise RuntimeError('sample identity mismatch')
                    result['repetition'] = rep + 1
                    results.append(result)
                print(f'PASS children={count} mode={mode} repetition={rep + 1}', flush=True)
    if before != inputs() or artifact_hashes != {str(p): digest(p) for p in (binary, out / 'consumer/Package.swift')}:
        raise RuntimeError('inputs or measured artifacts changed during qualification')
    summary = []
    for count in COUNTS:
        for mode in MODES:
            for variant in VARIANTS:
                group = [s for s in results if (s['children'], s['mode'], s['variant']) == (count, mode, variant)]
                summary.append({'children': count, 'mode': mode, 'variant': variant, 'samples': len(group),
                                'medianNanoseconds': statistics.median(s['elapsedNanoseconds'] for s in group),
                                'medianPeakRSSKiB': statistics.median(s['processPeakRSSKiB'] for s in group)})
    receipt = {'schema': 'swift-sql-reused-nested-builder-v1', 'status': 'PASS_LOCAL_WITNESS',
               'startedAtUTC': started, 'finishedAtUTC': datetime.now(timezone.utc).isoformat(),
               'host': platform.platform(), 'swift': version, 'strictFlags': list(FLAGS),
               'configuration': 'release', 'warmupEmissionsPerProcess': 5,
               'sourceSHA256': before, 'binarySHA256': digest(binary), 'binaryBytes': binary.stat().st_size,
               'manifestSHA256': digest(out / 'consumer/Package.swift'), 'fixturesSHA256': digest(fixture_path),
               'oraclePython': subprocess.run([args.oracle_python, '--version'], check=True, capture_output=True, text=True).stdout.strip(),
               'sqliteLibrarySHA256': library_hash,
               'nativeOracle': native_result, 'controls': {'tamperedBind': 'PASS: rejected with intended diagnostic',
               'wrongSQL': 'PASS: native expected rows rejected a changed arithmetic operator',
               'referenceSQL': 'PASS: each process checked exact SQL and ordered bindings, then timed checksum'},
               'sampleCount': len(results), 'iterationsPerSample': args.iterations, 'samples': results, 'summary': summary,
               'limitations': ['One non-isolated Linux host; warmup and process RSS include setup; no cross-platform performance claim.',
                  'A and C are independent test reference projection builders, not shipping alternatives or separate executables.',
                  'Each timing includes construction if selected plus emission and checksum; native execution is separate and untimed.',
                  'One fixed nested arithmetic/WHERE form and dynamic repeated projections do not cover every authoring shape.',
                  'No allocator completeness, actual IDE UI, Apple or WASI claim follows from this witness.']}
    args.output.write_text(json.dumps(receipt, indent=2) + '\n')
    print(f'PASS_LOCAL_WITNESS {len(results)} samples -> {args.output}')


if __name__ == '__main__':
    main()
