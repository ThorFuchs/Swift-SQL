#!/usr/bin/env python3
"""Run isolated strict Linux and WASI external-consumer gates with receipts."""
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
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
CONSUMER = ROOT / 'Tools/ConsumerWitness'
SDK_ID = 'swift-6.4.2-RELEASE_wasm'
FLAGS = ('-Xswiftc', '-strict-concurrency=complete', '-Xswiftc', '-strict-memory-safety',
         '-Xswiftc', '-Werror', '-Xswiftc', 'StrictMemorySafety')
ARCHIVE_SHA256 = '83baca83553f8c443cda7b84800912e6e709c3acd2e7ebf277794ca5836c0da5'


def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as data:
        for block in iter(lambda: data.read(1024 * 1024), b''):
            value.update(block)
    return value.hexdigest()


def source_hashes():
    paths = [ROOT / 'Package.swift', ROOT / 'Tools/qualify_portability.py', CONSUMER / 'Package.swift']
    paths += sorted((ROOT / 'Sources/SQL').rglob('*.swift'))
    paths += sorted((CONSUMER / 'Sources').rglob('*.swift'))
    return {str(p.relative_to(ROOT)): digest(p) for p in paths}


def tree_hash(root):
    result = hashlib.sha256()
    count = 0
    for path in sorted(root.rglob('*')):
        if path.is_symlink():
            record = ['link', str(path.relative_to(root)), os.readlink(path)]
        elif path.is_file():
            record = ['file', str(path.relative_to(root)), digest(path)]
        else:
            continue
        result.update(json.dumps(record, ensure_ascii=True, separators=(',', ':')).encode() + b'\n')
        count += 1
    if count == 0:
        raise RuntimeError('SDK bundle has no files')
    return {'sha256': result.hexdigest(), 'entries': count, 'method': 'SHA256 of sorted JSON records: type, relative path, content SHA256 or link target'}


def execute(command, log_path, timeout):
    started = time.monotonic()
    stderr_path = log_path.with_name(log_path.name + '.stderr')
    with log_path.open('wb') as stdout, stderr_path.open('wb') as stderr:
        process = subprocess.Popen(command, cwd=ROOT, stdout=stdout, stderr=stderr, start_new_session=True)
        try:
            process.wait(timeout=timeout)
        except BaseException:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()
            raise
    output = log_path.read_text(errors='replace')
    diagnostics = stderr_path.read_text(errors='replace')
    stderr_path.unlink()
    log_path.write_text(output + diagnostics)
    if process.returncode:
        raise RuntimeError(f'command failed ({process.returncode}): {(output + diagnostics)[-4000:]}')
    # Preserve stderr in the log while returning only machine-readable stdout.
    return {'exitCode': process.returncode, 'elapsedSeconds': time.monotonic() - started,
            'logSHA256': digest(log_path)}, output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--swift', default=shutil.which('swift'))
    parser.add_argument('--wasmkit', default=shutil.which('wasmkit'))
    parser.add_argument('--sdk-dir', type=Path, required=True)
    parser.add_argument('--sdk-archive', type=Path)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--timeout', type=float, default=300)
    args = parser.parse_args()
    if platform.system() != 'Linux' or not args.swift or not args.wasmkit or not 0 < args.timeout <= 600:
        parser.error('Linux, Swift, WasmKit and a timeout in (0, 600] are required')
    swift = str(Path(shutil.which(args.swift) or args.swift).absolute())
    wasmkit = str(Path(shutil.which(args.wasmkit) or args.wasmkit).absolute())
    version = subprocess.run([swift, '--version'], check=True, capture_output=True, text=True, timeout=30).stdout.strip()
    runtime = subprocess.run([wasmkit, '--version'], check=True, capture_output=True, text=True, timeout=30).stdout.strip()
    if not re.search(r'^Swift version 6\.4\.2(?:\s|$)', version) or runtime != '0.3.1':
        parser.error('Expected Swift 6.4.2 and WasmKit 0.3.1')
    sdk_dir = args.sdk_dir.resolve()
    bundle = sdk_dir / (SDK_ID + '.artifactbundle')
    sdk_list = subprocess.run([swift, 'sdk', 'list', '--swift-sdks-path', str(sdk_dir)], check=True,
                              capture_output=True, text=True, timeout=30).stdout.splitlines()
    if SDK_ID not in [line.strip() for line in sdk_list] or not (bundle / 'info.json').is_file():
        parser.error('Expected the explicitly installed Swift 6.4.2 WASI SDK bundle')
    archive = None
    if args.sdk_archive:
        archive = digest(args.sdk_archive)
        if archive != ARCHIVE_SHA256:
            parser.error('WASI SDK archive checksum does not match the recorded official archive')
    out = args.output.resolve().parent
    out.mkdir(parents=True, exist_ok=True)
    linux_scratch, wasi_scratch = out / 'linux-build', out / 'wasi-build'
    if linux_scratch.exists() or wasi_scratch.exists():
        raise RuntimeError('scratch build paths already exist; choose a fresh output directory')
    before = source_hashes()
    swift_hash, wasmkit_hash = digest(Path(swift).resolve()), digest(Path(wasmkit).resolve())
    sdk_before = tree_hash(bundle)
    started = datetime.now(timezone.utc).isoformat()
    graph_result, graph_text = execute([swift, 'package', '--package-path', str(CONSUMER), 'show-dependencies', '--format', 'json'], out / 'graph.log', 60)
    graph = json.loads(graph_text)
    deps = graph.get('dependencies', [])
    if len(deps) != 1 or deps[0].get('identity') != 'swift-sql' or Path(deps[0].get('path', '')).resolve() != ROOT or deps[0].get('dependencies'):
        raise RuntimeError('external consumer dependency graph differs from its single local zero-dependency SQL package')
    common = [swift, 'build', '--package-path', str(CONSUMER)]
    linux = [*common, '--scratch-path', str(linux_scratch), '-c', 'release', *FLAGS]
    wasi = [*common, '--scratch-path', str(wasi_scratch), '--swift-sdks-path', str(sdk_dir), '--swift-sdk', SDK_ID, '-c', 'release', *FLAGS]
    linux_build, _ = execute(linux, out / 'linux-build.log', args.timeout)
    _, linux_dir = execute([*linux, '--show-bin-path'], out / 'linux-path.log', 60)
    linux_binary = Path(linux_dir.strip().splitlines()[-1]) / 'SQLConsumerWitness'
    linux_run, linux_output = execute([str(linux_binary)], out / 'linux-run.log', args.timeout)
    if 'PASS SQLConsumerWitness:' not in linux_output:
        raise RuntimeError('Linux witness did not report its assertion-backed success marker')
    wasi_build, _ = execute(wasi, out / 'wasi-build.log', args.timeout)
    _, wasi_dir = execute([*wasi, '--show-bin-path'], out / 'wasi-path.log', 60)
    wasm_binary = Path(wasi_dir.strip().splitlines()[-1]) / 'SQLConsumerWitness.wasm'
    wasi_run, wasi_output = execute([wasmkit, 'run', str(wasm_binary)], out / 'wasi-run.log', args.timeout)
    if 'PASS SQLConsumerWitness:' not in wasi_output:
        raise RuntimeError('WASI witness did not report its assertion-backed success marker')
    if (before != source_hashes() or sdk_before != tree_hash(bundle)
            or swift_hash != digest(Path(swift).resolve()) or wasmkit_hash != digest(Path(wasmkit).resolve())):
        raise RuntimeError('source inputs, tool binaries or SDK bundle changed during qualification')
    result = {'schema': 'swift-sql-portability-consumer-v1', 'status': 'PASS_LINUX_WASI',
              'startedAtUTC': started, 'finishedAtUTC': datetime.now(timezone.utc).isoformat(),
              'host': platform.platform(), 'swift': version, 'swiftDriverSHA256': swift_hash,
              'wasmkitVersion': runtime, 'wasmkitSHA256': wasmkit_hash,
              'sdkID': SDK_ID, 'sdkBundleTree': sdk_before, 'sdkArchiveSHA256': archive,
              'sdkProvenanceCaveat': 'Archive checksum is independently verified when supplied; the installed tree is separately hashed, not reconstructed from that archive here.',
              'sourceSHA256': before, 'graph': {'status': 'PASS_SINGLE_LOCAL_SQL', **graph_result},
              'linux': {'build': linux_build, 'run': linux_run, 'binarySHA256': digest(linux_binary), 'binaryBytes': linux_binary.stat().st_size},
              'wasi': {'build': wasi_build, 'run': wasi_run, 'wasmSHA256': digest(wasm_binary), 'wasmBytes': wasm_binary.stat().st_size},
              'strictFlags': list(FLAGS), 'timeoutSeconds': args.timeout,
              'limitations': ['WASI runs a pure SQL consumer; it does not exercise native SQLite or a WASI database adapter.',
                  'This Linux/WASI check does not qualify Apple SDKs, deployment floors, Apple runtime or system SQLite.',
                  'The Swift driver is hashed; other host toolchain binaries and dynamic libraries are not comprehensively fingerprinted.',
                  'This is a local executable check, not an actual hosted CI run or release admission.']}
    args.output.write_text(json.dumps(result, indent=2) + '\n')
    print(f'PASS_LINUX_WASI -> {args.output}')


if __name__ == '__main__':
    main()
