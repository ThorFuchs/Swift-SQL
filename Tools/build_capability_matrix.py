#!/usr/bin/env python3
"""Render the current handoff family register as a reviewable Markdown matrix."""
from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import html
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
LEDGER = ROOT / 'Handoff/FAMILY-LEDGER.json'
DEFAULT_OUTPUT = ROOT / 'Documentation/CAPABILITY-FAMILY-MATRIX.md'


def cell(value: str) -> str:
    # The source inventory already escapes some Markdown pipes.
    value = value.replace('\\|', '|').replace('\r', ' ').replace('\n', ' ')
    return html.escape(value, quote=False).replace('|', '\\|')


def render(raw: bytes) -> str:
    ledger = json.loads(raw)
    rows = ledger['families']
    if len(rows) != 132 or len({row['id'] for row in rows}) != 132:
        raise ValueError('The handoff register must contain exactly 132 unique family IDs')
    semantics = ledger['statusSemantics']
    counts = Counter(row['status'] for row in rows)
    if set(counts) - set(semantics):
        raise ValueError('The handoff register contains an unknown status')
    lines = [
        '# Capability-Audit: Familienmatrix', '',
        'Diese Datei wird aus dem [Familien-Ledger](../Handoff/FAMILY-LEDGER.json) erzeugt; ',
        'sie ist eine lesbare Bestandsaufnahme und kein zusätzlicher Nachweis nativer Unterstützung. ',
        'Die Originaleinträge enthalten die genauen Profil- und Evidenzverweise.', '',
        f"Ledger-SHA-256: `{hashlib.sha256(raw).hexdigest()}`. Familien: **{len(rows)}**.", '',
        'Status: ' + '; '.join(f'**{cell(k)} {v}**' for k, v in sorted(counts.items())) + '.', '',
        '`PARTIAL` bedeutet belegte Teilformen, nicht eine anteilige Vollständigkeitsquote. ',
        '`HOLD` bezeichnet offene oder blockierte Arbeit; `OWNER` liegt beim Consumer, ',
        '`DEFERRED` ist vertagt und `EXCLUDED` außerhalb des vereinbarten Umfangs.', '',
        'Regenerieren: `python3 -B Tools/build_capability_matrix.py` · ',
        'Abgleich ohne Änderung: `python3 -B Tools/build_capability_matrix.py --check`.', '',
    ]
    previous = None
    for row in rows:
        match = re.fullmatch(r'([A-Z]+)\d+', row['id'])
        if not match:
            raise ValueError(f"Invalid family ID: {row['id']}")
        section = match.group(1)
        if section != previous:
            lines += [f'## {section}', '', '| ID | Familie | Paket | Status | Zugelassene Teilformen | Offene Formen / Einordnung |',
                      '| --- | --- | --- | --- | --- | --- |']
            previous = section
        admitted = '<br>'.join(cell(v) for v in row['admittedSubforms']) or '—'
        remaining = '<br>'.join(cell(v) for v in row['remainingSubforms']) or cell(row['note'])
        lines.append(f"| {cell(row['id'])} | {cell(row['form'])} | {cell(row['workPackage'])} | {cell(row['status'])} | {admitted} | {remaining} |")
    return '\n'.join(line.rstrip() for line in lines) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='Fail if the existing matrix differs')
    parser.add_argument('--output', type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args()
    expected = render(LEDGER.read_bytes())
    if args.check:
        if not args.output.is_file() or args.output.read_text(encoding='utf-8') != expected:
            raise SystemExit('Capability matrix differs from the current handoff ledger')
        print('PASS: capability matrix matches the handoff ledger')
    else:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(expected, encoding='utf-8')
        print(f'Wrote {args.output}')


if __name__ == '__main__':
    main()
