#!/usr/bin/env python3
"""Probe SourceKit-LSP diagnostics for real SQL builder edits in a local consumer."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import select
import shutil
import signal
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
FLAGS = ('-Xswiftc', '-strict-concurrency=complete', '-Xswiftc', '-strict-memory-safety',
         '-Xswiftc', '-Werror', '-Xswiftc', 'StrictMemorySafety')


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def source_hashes():
    paths = [ROOT / 'Package.swift', ROOT / 'Tools/ide_diagnostics.py', ROOT / 'Tools/IDEDiagnostics/positive.swift',
             ROOT / 'Tests/CompileFail/WildcardInGrouping.swift', ROOT / 'Tests/CompileFail/UnknownField.swift']
    paths += sorted((ROOT / 'Sources/SQL').rglob('*.swift'))
    return {str(p.relative_to(ROOT)): digest(p) for p in paths}


class Client:
    def __init__(self, process):
        self.process = process
        self.buffer = b''

    def send(self, message):
        data = json.dumps(message).encode('utf-8')
        self.process.stdin.write(f'Content-Length: {len(data)}\r\n\r\n'.encode() + data)
        self.process.stdin.flush()

    def receive(self, deadline):
        while True:
            if b'\r\n\r\n' in self.buffer:
                head, body = self.buffer.split(b'\r\n\r\n', 1)
                fields = [line.split(b':', 1) for line in head.split(b'\r\n') if b':' in line]
                lengths = [int(value.strip()) for key, value in fields if key.lower() == b'content-length']
                if len(lengths) != 1 or lengths[0] > 8_000_000:
                    raise RuntimeError('invalid LSP message length')
                if len(body) >= lengths[0]:
                    self.buffer = body[lengths[0]:]
                    return json.loads(body[:lengths[0]])
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([self.process.stdout], [], [], remaining)[0]:
                raise TimeoutError('timed out waiting for SourceKit-LSP')
            chunk = os.read(self.process.stdout.fileno(), 65536)
            if not chunk:
                raise RuntimeError('SourceKit-LSP closed its output')
            self.buffer += chunk
            if len(self.buffer) > 8_010_000:
                raise RuntimeError('LSP input buffer limit exceeded')

    def reply_to_request(self, message):
        if 'id' not in message or 'method' not in message:
            return
        value = [None] * len(message.get('params', {}).get('items', [])) if message['method'] == 'workspace/configuration' else None
        self.send({'jsonrpc': '2.0', 'id': message['id'], 'result': value})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--swift', default=shutil.which('swift'))
    parser.add_argument('--sourcekit-lsp', default=shutil.which('sourcekit-lsp'))
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--timeout', type=float, default=45)
    args = parser.parse_args()
    if not args.swift or not args.sourcekit_lsp or not 0 < args.timeout <= 120:
        parser.error('Swift, sourcekit-lsp and a timeout in (0, 120] are required')
    swift_version = subprocess.run([args.swift, '--version'], check=True, capture_output=True, text=True).stdout.strip()
    if not re.search(r'^(?:Apple )?Swift version 6\.4\.2(?:\s|$)', swift_version):
        parser.error('Swift 6.4.2 is required')
    swift_driver = Path(shutil.which(args.swift) or args.swift).absolute()
    if Path(args.sourcekit_lsp).resolve() != (swift_driver.parent / 'sourcekit-lsp').resolve():
        parser.error('sourcekit-lsp must be from the same Swift toolchain')
    before = source_hashes()
    start = datetime.now(timezone.utc).isoformat()
    out = args.output.resolve().parent
    consumer = out / 'consumer'
    scratch = out / 'build'
    if consumer.exists() or scratch.exists():
        raise RuntimeError('consumer or build already exists; choose a fresh output directory')
    positive = (ROOT / 'Tools/IDEDiagnostics/positive.swift').read_text()
    files = {'positive': positive,
             'wildcard': (ROOT / 'Tests/CompileFail/WildcardInGrouping.swift').read_text(),
             'field': (ROOT / 'Tests/CompileFail/UnknownField.swift').read_text()}
    target_names = ('ValidProbe', 'WildcardProbe', 'FieldProbe')
    targets = {}
    for name in target_names:
        source_dir = consumer / 'Sources' / name
        source_dir.mkdir(parents=True)
        target = source_dir / 'main.swift'
        target.write_text(positive)
        targets[name] = target
    manifest = """// swift-tools-version: 6.4
import PackageDescription
let package = Package(name: "IDEWitness", dependencies: [.package(path: %s)],
    targets: [%s], swiftLanguageModes: [.v6])
""" % (json.dumps(str(ROOT)), ', '.join(
        f'.executableTarget(name: "{name}", dependencies: [.product(name: "SQL", package: "Swift-SQL")])' for name in target_names))
    manifest_path = consumer / 'Package.swift'
    manifest_path.write_text(manifest)
    manifest_hash = digest(manifest_path)
    target_hashes = {name: digest(path) for name, path in targets.items()}
    build = [args.swift, 'build', '--package-path', str(consumer), '--scratch-path', str(scratch),
             '--product', 'ValidProbe', '-c', 'release', *FLAGS]
    with (out / 'build.log').open('wb') as log:
        build_process = subprocess.Popen(build, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            build_process.wait(timeout=300)
        except BaseException:
            try:
                os.killpg(build_process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            build_process.wait()
            raise
        if build_process.returncode:
            raise RuntimeError(f'positive consumer build failed: {build_process.returncode}')
    lsp_path = Path(args.sourcekit_lsp).resolve()
    lsp_hash = digest(lsp_path)
    swift_hash = digest(swift_driver.resolve())
    command = [str(lsp_path), '--configuration', 'release', '--scratch-path', str(scratch), *FLAGS]
    observations = []
    with (out / 'sourcekit-lsp.log').open('wb') as log:
        process = subprocess.Popen(command, cwd=consumer, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                   stderr=log, start_new_session=True)
        client = Client(process)
        try:
            client.send({'jsonrpc': '2.0', 'id': 1, 'method': 'initialize', 'params': {
                'processId': os.getpid(), 'rootUri': consumer.as_uri(),
                'capabilities': {'textDocument': {'publishDiagnostics': {'versionSupport': True}}},
                'workspaceFolders': [{'uri': consumer.as_uri(), 'name': 'IDEWitness'}]}})
            deadline = time.monotonic() + args.timeout
            while True:
                message = client.receive(deadline)
                if message.get('id') == 1 and 'result' in message:
                    break
                if message.get('id') == 1 and 'error' in message:
                    raise RuntimeError('LSP initialization failed')
                client.reply_to_request(message)
            client.send({'jsonrpc': '2.0', 'method': 'initialized', 'params': {}})
            # A different real package target/URI is used for each scenario. The
            # negative documents are first opened invalid, so no earlier valid
            # diagnostics for that URI can be mistaken for recovery.
            stages = [('positive', None, 'ValidProbe', 1, True),
                      ('wildcard', 'ExpressionContent', 'WildcardProbe', 1, True),
                      ('positive-after-wildcard', None, 'WildcardProbe', 2, False),
                      ('field', "has no dynamic member 'missing'", 'FieldProbe', 1, True),
                      ('positive-after-field', None, 'FieldProbe', 2, False)]
            for stage, required, target_name, version, opening in stages:
                uri = targets[target_name].as_uri()
                text = files['positive' if stage.startswith('positive') else stage]
                if opening:
                    msg = {'method': 'textDocument/didOpen', 'params': {'textDocument': {
                        'uri': uri, 'languageId': 'swift', 'version': version, 'text': text}}}
                else:
                    msg = {'method': 'textDocument/didChange', 'params': {'textDocument': {
                        'uri': uri, 'version': version}, 'contentChanges': [{'text': text}]}}
                started = time.monotonic()
                client.send({'jsonrpc': '2.0', **msg})
                deadline = started + args.timeout
                while True:
                    message = client.receive(deadline)
                    if message.get('method') == 'textDocument/publishDiagnostics' and message.get('params', {}).get('uri') == uri:
                        params = message['params']
                        # Some SourceKit versions omit document version. Reject explicit stale versions.
                        if params.get('version') is not None and params['version'] != version:
                            continue
                        errors = [d for d in params['diagnostics'] if d.get('severity') == 1]
                        if (required is None and not errors) or (required is not None and any(required in d.get('message', '') for d in errors)):
                            observations.append({'stage': stage, 'target': target_name, 'documentVersion': version,
                                'reportedVersion': params.get('version'), 'elapsedSeconds': time.monotonic() - started,
                                'errors': [{'message': d['message'], 'source': d.get('source'), 'range': d.get('range')} for d in errors]})
                            print(f'PASS {stage}', flush=True)
                            break
                    else:
                        client.reply_to_request(message)
                if stage in ('positive', 'positive-after-wildcard', 'positive-after-field'):
                    client.send({'jsonrpc': '2.0', 'method': 'textDocument/didClose', 'params': {'textDocument': {'uri': uri}}})
        finally:
            if process.poll() is None:
                try:
                    os.killpg(process.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.wait()
    if (before != source_hashes() or digest(lsp_path) != lsp_hash or digest(swift_driver.resolve()) != swift_hash
            or digest(manifest_path) != manifest_hash or any(digest(targets[name]) != target_hashes[name] for name in target_names)):
        raise RuntimeError('source inputs, generated consumer or tool binaries changed during diagnostics')
    result = {'schema': 'swift-sql-sourcekit-diagnostics-v2', 'status': 'PASS_LOCAL_LSP',
              'startedAtUTC': start, 'finishedAtUTC': datetime.now(timezone.utc).isoformat(),
              'swift': swift_version, 'swiftDriverSHA256': swift_hash, 'host': platform.platform(), 'sourcekitSHA256': lsp_hash,
              'configuration': 'release', 'positiveBuildFlags': list(FLAGS), 'lspFlags': list(FLAGS), 'timeoutSeconds': args.timeout,
              'observations': observations, 'inputSHA256': before, 'manifestSHA256': manifest_hash, 'generatedSourcesSHA256': target_hashes,
              'limitations': ['SourceKit-LSP responses via a minimal scripted client, not a measured IDE UI.',
                  'Diagnostics omitting document versions cannot be independently correlated by version; distinct URIs and invalid-first negative scenarios reduce, but do not eliminate, ambiguity.',
                  'One Linux host and one run; elapsed times include server and build-system scheduling and are not an IDE latency qualification.',
                  'Apple SDK, deployment, runtime and full IDE workflows are not qualified.']}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + '\n')
    print(f'PASS_LOCAL_LSP -> {args.output}')


if __name__ == '__main__':
    main()
