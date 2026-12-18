#!/usr/bin/env python3
"""Measure observed glibc calls within the warmed builder-loop window on Linux."""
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
import subprocess

from allocation_probe import CALL_KEYS, BYTE_KEYS, COUNTS, MODES, VARIANTS, run
from runtime_benchmark import FLAGS

ROOT = Path(__file__).resolve().parents[1]
WINDOW = re.compile(r'^SWIFT_SQL_WINDOW (.+)$', re.M)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_window(stderr):
    matches = WINDOW.findall(stderr)
    if len(matches) != 1:
        raise RuntimeError('missing or duplicate measurement window')
    tokens = [part.split('=', 1) for part in matches[0].split()]
    if any(len(part) != 2 or not part[1].isdigit() for part in tokens):
        raise RuntimeError('malformed measurement window')
    counters = {key: int(value) for key, value in tokens}
    expected = set(CALL_KEYS) | {f'{key}_{suffix}' for key in BYTE_KEYS for suffix in ('nonnull', 'requested')}
    if len(tokens) != len(counters) or set(counters) != expected:
        raise RuntimeError('missing or duplicate counters')
    if any(counters[f'{key}_nonnull'] > counters['posix_memalign' if key == 'posix' else key] for key in BYTE_KEYS):
        raise RuntimeError('non-null allocation returns exceed calls')
    return counters


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--swift', default=shutil.which('swift'))
    parser.add_argument('--cc', default=shutil.which('cc'))
    parser.add_argument('--iterations', type=int, default=100)
    parser.add_argument('--repetitions', type=int, default=2)
    args = parser.parse_args()
    if platform.system() != 'Linux' or platform.machine() != 'x86_64' or platform.libc_ver()[0] != 'glibc':
        parser.error('requires Linux x86_64 with glibc')
    if not args.swift or not args.cc or not 1 <= args.iterations <= 1000 or not 1 <= args.repetitions <= 10:
        parser.error('Swift, C compiler, 1..1000 iterations and 1..10 repetitions required')
    version = subprocess.run([args.swift, '--version'], check=True, capture_output=True, text=True).stdout.strip()
    if 'Swift version 6.4.2' not in version:
        parser.error('Swift 6.4.2 is required')
    paths = [ROOT / p for p in ('Package.swift', 'Tests/SQLTests/ReferenceProjectionBuilders.swift',
             'Tools/RuntimeBenchmark/main.swift', 'Tools/runtime_benchmark.py', 'Tools/allocation_probe.py',
             'Tools/allocation_window.py', 'Tools/AllocationProbe/interpose.c',
             'Tools/AllocationProbe/window_control.c', 'Tools/AllocationProbe/Window/window.c',
             'Tools/AllocationProbe/Window/include/AllocationWindow.h', 'Tools/AllocationProbe/alignment_semantics.c')]
    def inputs():
        all_paths = paths + sorted((ROOT / 'Sources/SQL').rglob('*.swift'))
        return {str(p.relative_to(ROOT)): digest(p) for p in all_paths}
    before = inputs()
    output = args.output.resolve().parent
    generated = output / 'consumer'
    swift_dir = generated / 'Sources/RuntimeBenchmark'
    window_dir = generated / 'Sources/AllocationWindow'
    swift_dir.mkdir(parents=True, exist_ok=True)
    (window_dir / 'include').mkdir(parents=True, exist_ok=True)
    if any(p.name not in ('main.swift', 'ReferenceProjectionBuilders.swift') for p in swift_dir.iterdir()):
        raise RuntimeError('unexpected generated consumer source')
    if any(p.name not in ('window.c', 'include') for p in window_dir.iterdir()) or any(p.name != 'AllocationWindow.h' for p in (window_dir / 'include').iterdir()):
        raise RuntimeError('unexpected generated marker source')
    for src, dst in ((paths[1], swift_dir / 'ReferenceProjectionBuilders.swift'),
                     (paths[2], swift_dir / 'main.swift'), (paths[8], window_dir / 'window.c'),
                     (paths[9], window_dir / 'include/AllocationWindow.h')):
        shutil.copyfile(src, dst)
    manifest = '''// swift-tools-version: 6.4
import PackageDescription
let package = Package(name: "AllocationWindowWitness", dependencies: [.package(path: %s)],
    targets: [.target(name: "AllocationWindow", linkerSettings: [.linkedLibrary("dl")]),
              .executableTarget(name: "RuntimeBenchmark", dependencies: ["AllocationWindow", .product(name: "SQL", package: "Swift-SQL")])],
    swiftLanguageModes: [.v6])
''' % json.dumps(str(ROOT))
    (generated / 'Package.swift').write_text(manifest)
    build = output / 'build'
    flags = [*FLAGS, '-Xswiftc', '-DALLOCATION_WINDOW']
    command = [args.swift, 'build', '--package-path', str(generated), '--scratch-path', str(build), '-c', 'release', *flags]
    with (output / 'build.log').open('w') as log:
        subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=300)
    bin_dir = subprocess.run(command + ['--show-bin-path'], cwd=ROOT, capture_output=True, text=True, check=True, timeout=60).stdout.strip().splitlines()[-1]
    binary = Path(bin_dir) / 'RuntimeBenchmark'
    shared, control, alignment = output / 'interpose.so', output / 'window-control', output / 'alignment-control'
    include = ROOT / 'Tools/AllocationProbe/Window/include'
    subprocess.run([args.cc, '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror', '-fPIC', '-shared', str(paths[6]), '-o', str(shared)], check=True, timeout=60)
    subprocess.run([args.cc, '-std=c11', '-O0', '-fno-builtin', '-Wall', '-Wextra', '-Werror', '-I', str(include), str(paths[7]), str(paths[8]), '-ldl', '-o', str(control)], check=True, timeout=60)
    subprocess.run([args.cc, '-std=c11', '-O0', '-fno-builtin', '-Wall', '-Wextra', '-Werror', str(paths[10]), '-o', str(alignment)], check=True, timeout=60)
    plain = os.environ.copy()
    plain.pop('LD_PRELOAD', None)
    instrumented = dict(plain, LD_PRELOAD=str(shared))
    if run([str(control)], plain, 30)[0] != 2:
        raise RuntimeError('missing-interposer negative control failed')
    code, _, stderr = run([str(control)], instrumented, 30)
    expected_control = {'malloc': 1, 'calloc': 1, 'realloc': 1, 'free': 3, 'posix_memalign': 1,
                        'malloc_nonnull': 1, 'malloc_requested': 7, 'calloc_nonnull': 1, 'calloc_requested': 16,
                        'realloc_nonnull': 1, 'realloc_requested': 48, 'posix_nonnull': 1, 'posix_requested': 33}
    if code or parse_window(stderr) != expected_control:
        raise RuntimeError('known-allocation window control failed')
    native_alignment = run([str(alignment)], plain, 30)
    observed_alignment = run([str(alignment)], instrumented, 30)
    if native_alignment[0] or observed_alignment[0] or native_alignment[1] != observed_alignment[1] or 'PASS valid alignment' not in native_alignment[1]:
        raise RuntimeError('native and instrumented alignment semantics differ')
    artifacts = (binary, shared, control, alignment, generated / 'Package.swift')
    artifact_hashes = {str(path): digest(path) for path in artifacts}
    started = datetime.now(timezone.utc).isoformat()
    samples = []
    for count in COUNTS:
        for mode in MODES:
            for rep in range(args.repetitions):
                order = VARIANTS[rep % 3:] + VARIANTS[:rep % 3]
                for variant in order:
                    code, stdout, stderr = run([str(binary), variant, str(count), str(args.iterations), mode], instrumented, 30)
                    if code:
                        raise RuntimeError(f'instrumented witness failed ({code}): {stderr[-2000:]}')
                    witness = json.loads(stdout)
                    if (witness['variant'], witness['children'], witness['mode'], witness['iterations'], witness['limitChecked']) != (variant, count, mode, args.iterations, False):
                        raise RuntimeError('witness identity mismatch')
                    counters = parse_window(stderr)
                    samples.append({'variant': variant, 'children': count, 'mode': mode, 'iterations': args.iterations,
                                    'repetition': rep + 1, 'counters': counters, 'checksum': witness['checksum'],
                                    'sqlBytes': witness['sqlBytes'], 'bindings': witness['bindings']})
                print(f'PASS children={count} mode={mode} repetition={rep + 1}', flush=True)
    if before != inputs():
        raise RuntimeError('source inputs changed during measurement')
    if artifact_hashes != {str(path): digest(path) for path in artifacts}:
        raise RuntimeError('measurement artifacts changed during collection')
    receipt = {'schema': 'swift-sql-glibc-window-v1', 'status': 'PASS_PARTIAL_ALLOCATOR_WITNESS',
               'startedAtUTC': started, 'finishedAtUTC': datetime.now(timezone.utc).isoformat(),
               'host': platform.platform(), 'swift': version,
               'cCompiler': subprocess.run([args.cc, '--version'], check=True, capture_output=True, text=True).stdout.splitlines()[0],
               'strictFlags': flags, 'sourceSHA256': before, 'generatedManifestSHA256': digest(generated / 'Package.swift'),
               'binarySHA256': digest(binary), 'interposerSHA256': digest(shared), 'controlSHA256': digest(control),
               'alignmentControlSHA256': digest(alignment), 'nativeAlignmentSummary': native_alignment[1].strip(),
               'controls': {'missingInterposer': 'PASS: control exited 2', 'knownWindow': 'PASS: exact calls and requested bytes; outside-window allocations excluded',
                            'windowState': 'PASS: duplicate begin and end rejected',
                            'nativeAlignment': 'PASS: native and instrumented alignment control outputs matched',
                            'referenceSQL': 'PASS: each Swift process checked SQL, bindings and loop checksum'},
               'iterationsPerSample': args.iterations, 'sampleCount': len(samples), 'samples': samples,
               'limitations': ['Only calls through five interposed glibc symbols are counted; custom allocators, other symbols, internal libc calls and mmap are not covered.',
                   'Window snapshots read individual atomic counters, not a stop-the-world snapshot; unrelated concurrent activity may contribute.',
                   'Window contains the measured loop and small marker/snapshot overhead; calls concurrent with snapshot reads may be attributed inconsistently.',
                   'Requested bytes are non-null return request sizes, not actual allocated or live bytes; realloc counts its full requested size.',
                   'Instrumentation changes behavior and timing; do not compare instrumented timings or infer total allocation accounting.',
                   'Private glibc ABI and the actual host/toolchain limit portability; native SQLite and Apple are not measured.']}
    args.output.write_text(json.dumps(receipt, indent=2) + '\n')
    print(f'PASS_PARTIAL_ALLOCATOR_WITNESS {len(samples)} samples -> {args.output}')


if __name__ == '__main__':
    main()
