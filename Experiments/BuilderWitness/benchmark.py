#!/usr/bin/env python3
"""Micro-witness: standalone swiftc -typecheck, not a package/build benchmark."""
import json, pathlib, re, statistics, subprocess, tempfile, time
root = pathlib.Path(__file__).resolve().parent
prefix = (root / 'BuilderWitness.swift').read_text().split('func witness(')[0]
results = []
with tempfile.TemporaryDirectory(prefix='sql-builder-') as tmp:
    for n in (1, 20, 100, 500):
        for name in ('list', 'pack', 'partial'):
            path = pathlib.Path(tmp) / f'{name}-{n}.swift'
            body = '\n'.join('    ' + ('Column' if i % 2 == 0 else 'Aggregate') + f'(name: "c{i}")' for i in range(n))
            path.write_text(prefix + f'func bench() -> [String] {{\n  {name} {{\n{body}\n  }}\n}}\n')
            runs = []
            for i in range(3):
                start = time.monotonic()
                try:
                    r = subprocess.run(['/usr/bin/time', '-f', 'peak_kib=%M', 'swiftc', '-swift-version', '6', '-typecheck', str(path)], capture_output=True, text=True, timeout=10)
                except subprocess.TimeoutExpired:
                    runs.append({'timeout_s': 10})
                    break
                m = re.search(r'peak_kib=(\d+)', r.stderr)
                runs.append({'wall_s': round(time.monotonic() - start, 3), 'peak_kib': int(m.group(1)) if m else None, 'exit': r.returncode})
                if r.returncode:
                    break
            results.append({'builder': name, 'children': n, 'runs': runs})
print(json.dumps({'compiler': subprocess.check_output(['swiftc','--version'],text=True).strip(), 'scope': 'one host, three process wall-time samples per shape; includes compiler startup; no warm/cold build isolation; fixed flat heterogeneous lists; no SQL AST or SQL execution', 'results': results}, indent=2))
