#!/usr/bin/env python3
"""Count a bounded subset of glibc allocation calls in the runtime witness."""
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
import signal
import statistics
import subprocess

ROOT = Path(__file__).resolve().parents[1]
VARIANTS = ('A-list', 'B-pack', 'C-partial')
COUNTS = (20, 100, 500)
MODES = ('construct-and-emit', 'emit-reused')
PATTERN = re.compile(r'^SWIFT_SQL_MEMCOUNTS (.+)$', re.M)
CALL_KEYS = ('malloc', 'calloc', 'realloc', 'free', 'posix_memalign')
BYTE_KEYS = ('malloc', 'calloc', 'realloc', 'posix')


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(command, env, timeout):
    process = subprocess.Popen(command, cwd=ROOT, env=env, stdout=subprocess.PIPE,
                               stderr=subprocess.PIPE, start_new_session=True)
    try:
        stdout, stderr = process.communicate(timeout=timeout)
    except BaseException:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.communicate()
        raise
    return process.returncode, stdout.decode('utf-8'), stderr.decode('utf-8', errors='replace')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--runtime-receipt', type=Path, default=Path('.qualification/runtime-builder/receipt.json'))
    parser.add_argument('--binary', type=Path, default=Path('.qualification/runtime-builder/build/out/Products/Release-linux-x86_64/RuntimeBenchmark'))
    parser.add_argument('--cc', default=shutil.which('cc'))
    parser.add_argument('--iterations', type=int, default=100)
    parser.add_argument('--repetitions', type=int, default=2)
    parser.add_argument('--timeout', type=float, default=30)
    args = parser.parse_args()
    libc_name, libc_version = platform.libc_ver()
    if platform.system() != 'Linux' or platform.machine() != 'x86_64' or libc_name != 'glibc':
        parser.error('This isolated interposer requires Linux x86_64 with glibc')
    if not args.cc or not 2 <= args.iterations <= 1000 or not 1 <= args.repetitions <= 10 or not 0 < args.timeout <= 120:
        parser.error('A C compiler, 2..1000 iterations, 1..10 repetitions and timeout in (0, 120] are required')
    before = json.loads(args.runtime_receipt.read_text())
    binary = args.binary.resolve()
    if before['status'] != 'PASS_LOCAL_WITNESS' or digest(binary) != before['binarySHA256']:
        raise RuntimeError('optimized runtime binary does not match the passing receipt')
    sql_paths = {str(p.relative_to(ROOT)) for p in (ROOT / 'Sources/SQL').rglob('*.swift')}
    recorded_sql_paths = {name for name in before['inputSHA256'] if name.startswith('Sources/SQL/')}
    if sql_paths != recorded_sql_paths:
        raise RuntimeError('runtime benchmark SQL source set changed')
    for name, expected in before['inputSHA256'].items():
        if digest(ROOT / name) != expected:
            raise RuntimeError(f'runtime benchmark input changed: {name}')
    tracked = [ROOT / 'Tools/allocation_probe.py', ROOT / 'Tools/AllocationProbe/interpose.c', ROOT / 'Tools/AllocationProbe/control.c', ROOT / 'Tools/AllocationProbe/alignment_semantics.c']
    source_hashes = {str(p.relative_to(ROOT)): digest(p) for p in tracked}
    output = args.output.resolve().parent
    output.mkdir(parents=True, exist_ok=True)
    shared = output / 'interpose.so'
    control = output / 'control'
    alignment_control = output / 'alignment-control'
    compile_shared = [args.cc, '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror', '-fPIC', '-shared', str(tracked[1]), '-o', str(shared)]
    compile_control = [args.cc, '-std=c11', '-O0', '-fno-builtin', '-Wall', '-Wextra', '-Werror', str(tracked[2]), '-ldl', '-o', str(control)]
    compile_alignment = [args.cc, '-std=c11', '-O0', '-fno-builtin', '-Wall', '-Wextra', '-Werror', str(tracked[3]), '-o', str(alignment_control)]
    for command in (compile_shared, compile_control, compile_alignment):
        subprocess.run(command, cwd=ROOT, check=True, capture_output=True, timeout=60)
    plain = os.environ.copy()
    plain.pop('LD_PRELOAD', None)
    instrumented = plain.copy()
    instrumented['LD_PRELOAD'] = str(shared)
    exit_code, _, _ = run([str(control)], plain, args.timeout)
    if exit_code != 2:
        raise RuntimeError('negative interposer control did not fail as expected')
    exit_code, stdout, stderr = run([str(control)], instrumented, args.timeout)
    if exit_code != 0 or 'PASS exact calls, non-null returns, requested bytes, failed requests and alignment semantics' not in stdout or not PATTERN.search(stderr):
        raise RuntimeError('known-allocation interposer control failed')
    baseline_alignment = run([str(alignment_control)], plain, args.timeout)
    observed_alignment = run([str(alignment_control)], instrumented, args.timeout)
    if (baseline_alignment[0] != 0 or observed_alignment[0] != 0
            or baseline_alignment[1] != observed_alignment[1]
            or 'PASS valid alignment, invalid alignment, errno, zero size and allocation failure' not in baseline_alignment[1]
            or not PATTERN.search(observed_alignment[2])):
        raise RuntimeError('native and instrumented alignment semantics differ')
    c_version = subprocess.run([args.cc, '--version'], check=True, capture_output=True, text=True).stdout.splitlines()[0]
    started = datetime.now(timezone.utc).isoformat()
    results = []
    for count in COUNTS:
        for mode in MODES:
            for repetition in range(args.repetitions):
                order = VARIANTS[repetition % 3:] + VARIANTS[:repetition % 3]
                for variant in order:
                    for iterations in (1, args.iterations):
                        cmd = [str(binary), variant, str(count), str(iterations), mode]
                        code, output_text, error_text = run(cmd, instrumented, args.timeout)
                        if code:
                            raise RuntimeError(f'instrumented witness failed ({code}): {error_text[-2000:]}')
                        witness = json.loads(output_text)
                        if (witness['variant'], witness['children'], witness['iterations'], witness['mode'], witness['limitChecked']) != (variant, count, iterations, mode, False):
                            raise RuntimeError('witness identity mismatch')
                        matches = PATTERN.findall(error_text)
                        if len(matches) != 1:
                            raise RuntimeError('missing or ambiguous interposer counts')
                        tokens = [part.split('=', 1) for part in matches[0].split()]
                        if any(len(part) != 2 or not part[1].isdigit() for part in tokens):
                            raise RuntimeError('malformed interposer counts')
                        counters = {key: int(value) for key, value in tokens}
                        expected_keys = set(CALL_KEYS) | {f'{key}_{suffix}' for key in BYTE_KEYS for suffix in ('nonnull', 'requested')} | {'overflow'}
                        if len(tokens) != len(counters) or set(counters) != expected_keys or counters['overflow'] != 0:
                            raise RuntimeError('missing, duplicate, or overflowed allocation counters')
                        calls = {key: counters[key] for key in CALL_KEYS}
                        requested = {key: {'nonnull': counters[f'{key}_nonnull'], 'bytes': counters[f'{key}_requested']} for key in BYTE_KEYS}
                        if any(requested[key]['nonnull'] > calls['posix_memalign' if key == 'posix' else key] for key in BYTE_KEYS):
                            raise RuntimeError('non-null allocation returns exceed their call count')
                        if not all(calls[key] > 0 for key in ('malloc', 'free')):
                            raise RuntimeError('allocation probe produced an implausible all-zero channel')
                        results.append({'variant': variant, 'children': count, 'mode': mode, 'iterations': iterations,
                                        'repetition': repetition + 1, 'calls': calls, 'requestedBytes': requested,
                                        'checksum': witness['checksum'], 'sqlBytes': witness['sqlBytes'], 'bindings': witness['bindings']})
                print(f'PASS children={count} mode={mode} repetition={repetition + 1}', flush=True)
    # The uninstrumented binary must still produce a valid witness.
    code, stdout, stderr = run([str(binary), 'B-pack', '100', '20', 'emit-reused'], plain, args.timeout)
    if code or json.loads(stdout)['variant'] != 'B-pack' or PATTERN.search(stderr):
        raise RuntimeError('uninstrumented witness control failed')
    if sql_paths != {str(p.relative_to(ROOT)) for p in (ROOT / 'Sources/SQL').rglob('*.swift')}:
        raise RuntimeError('runtime benchmark SQL source set changed during collection')
    if source_hashes != {str(p.relative_to(ROOT)): digest(p) for p in tracked} or digest(binary) != before['binarySHA256']:
        raise RuntimeError('measurement inputs changed during collection')
    for name, expected in before['inputSHA256'].items():
        if digest(ROOT / name) != expected:
            raise RuntimeError(f'runtime benchmark input changed during collection: {name}')
    summary = []
    for count in COUNTS:
        for mode in MODES:
            for variant in VARIANTS:
                for iterations in (1, args.iterations):
                    group = [s for s in results if (s['children'], s['mode'], s['variant'], s['iterations']) == (count, mode, variant, iterations)]
                    summary.append({'children': count, 'mode': mode, 'variant': variant, 'iterations': iterations,
                                    'samples': len(group), 'medianCalls': {key: statistics.median(s['calls'][key] for s in group) for key in CALL_KEYS},
                                    'medianRequestedBytes': {key: statistics.median(s['requestedBytes'][key]['bytes'] for s in group) for key in BYTE_KEYS}})
    receipt = {'schema': 'swift-sql-glibc-allocation-calls-v3', 'status': 'PASS_PARTIAL_ALLOCATOR_WITNESS',
               'startedAtUTC': started, 'finishedAtUTC': datetime.now(timezone.utc).isoformat(),
               'host': platform.platform(), 'libc': f'{libc_name} {libc_version}', 'cCompiler': c_version,
               'compileShared': compile_shared[1:-1] + ['<output>'], 'compileControl': compile_control[1:-1] + ['<output>'], 'compileAlignment': compile_alignment[1:-1] + ['<output>'],
               'sourceSHA256': source_hashes, 'runtimeReceiptSHA256': digest(args.runtime_receipt), 'runtimeBinarySHA256': before['binarySHA256'],
               'interposerSHA256': digest(shared), 'controlSHA256': digest(control), 'alignmentControlSHA256': digest(alignment_control),
               'nativeAlignmentSummary': baseline_alignment[1].strip(), 'instrumentedAlignmentSummary': observed_alignment[1].strip(),
               'controls': {'withoutInterposer': 'PASS: control exited 2', 'withInterposer': 'PASS: exact call counts, non-null returns, requested bytes, failure exclusion and invalid alignment',
                            'nativeVsInstrumentedAlignment': 'PASS: valid and invalid alignment, errno, zero-size and allocation-failure behavior matched on both',
                            'uninstrumentedSwift': 'PASS: same binary checked SQL and bindings'},
               'samples': results, 'sampleCount': len(results), 'summary': summary,
               'limitations': ['Counts and requested-byte sums cover calls routed through five interposed glibc symbols from interposer availability until its destructor; not all Swift allocations or resident/allocated bytes.',
                   'Aligned APIs other than posix_memalign, internal libc calls, custom allocators, mmap and calls bypassing symbols are not counted.',
                   'Calls include startup, input checks, construction, warmup and part of teardown; later teardown and calls before interposer availability are not observed. No per-operation subtraction is claimed.',
                   'Byte sums are request sizes for non-null returned pointers: realloc counts the full new requested size, not net growth; neither allocator usable size nor retained/live bytes are measured.',
                   'Each counter is atomic, but the destructor reads counters separately while other threads may still run; the combined snapshot is not stop-the-world.',
                   'Interposition changes behavior and adds overhead; instrumented elapsed time is not a performance result.',
                   'The __libc_* entry points are a private glibc ABI; this witness is limited to this Linux x86_64 setup.']}
    args.output.write_text(json.dumps(receipt, indent=2) + '\n')
    print(f'PASS_PARTIAL_ALLOCATOR_WITNESS {len(results)} samples -> {args.output}')


if __name__ == '__main__':
    main()
