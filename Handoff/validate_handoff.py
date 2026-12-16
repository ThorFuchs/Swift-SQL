#!/usr/bin/env python3
"""Verify frozen handoff custody and ledger seed; never run or admit SQL.

The original Git history is required. This is intentionally a small stdlib
check, not the implementation qualification suite. A newer source tree is
allowed by default since the handoff is an execution contract.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
BASE = "7dc117815bebca2935e3be987ae00b82da47e415"
TREE = "beda48339bfa710da3a945958306c755c2aa8df8"
RECEIPTS = (
    "Evidence/F1b/core-qualification.json",
    "Evidence/F1b/documentation.json",
    "Evidence/F1b/consumer-qualification.json",
)
ORIGINAL_IDS = {
    f"{prefix}{i:02}"
    for prefix, count in {
        "E": 31, "Q": 25, "W": 12, "D": 17, "A": 9,
        "FN": 9, "J": 10, "T": 6, "V": 9, "X": 4,
    }.items()
    for i in range(1, count + 1)
}


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, stderr=subprocess.PIPE)


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def validate(require_current, inventory):
    require(git("rev-parse", f"{BASE}^{{tree}}").decode().strip() == TREE,
            "Frozen Git tree mismatch")
    git("merge-base", "--is-ancestor", BASE, "HEAD")
    source_hash_count = 0
    current_mismatches = set()
    for receipt_path in RECEIPTS:
        doc = json.loads(git("show", f"{BASE}:{receipt_path}"))
        require(doc["status"] == "PASS", f"Historical receipt not PASS: {receipt_path}")
        require((ROOT / receipt_path).read_bytes() == git("show", f"{BASE}:{receipt_path}"),
                f"Historical receipt modified: {receipt_path}")
        for path, expected in doc["sourceSHA256"].items():
            require(digest(git("show", f"{BASE}:{path}")) == expected,
                    f"Frozen source hash differs: {receipt_path}: {path}")
            source_hash_count += 1
            current = ROOT / path
            if not current.is_file() or digest(current.read_bytes()) != expected:
                current_mismatches.add(path)
    if require_current:
        require(not current_mismatches,
                f"Current historic-tested source differs: {sorted(current_mismatches)}")

    ledger = json.loads((ROOT / "Handoff/FAMILY-LEDGER.json").read_text())
    require(ledger["baselineCommit"] == BASE, "Ledger baseline changed")
    require(ledger["source"]["familyCount"] == len(ORIGINAL_IDS), "Inventory size changed")
    rows = ledger["families"]
    keys = [x["id"] for x in rows]
    require(len(keys) == len(set(keys)), "Duplicate family ID")
    require(ORIGINAL_IDS <= set(keys), "Original inventory families are missing")
    status_names = set(ledger["statusSemantics"])
    for row in rows:
        require(row["status"] in status_names, f"Unknown status in {row['id']}")
        require(row["form"] and row["originalStage"] and row["workPackage"],
                f"Incomplete family identification: {row['id']}")
        for field in ("admittedSubforms", "remainingSubforms", "profileEvidence"):
            require(isinstance(row[field], list), f"Invalid {field} in {row['id']}")
        if row["status"] in ("PASS", "PARTIAL"):
            require(row["admittedSubforms"] and row["profileEvidence"],
                    f"Admission without explicit evidence in {row['id']}")
        if row["status"] == "PASS":
            require(not row["remainingSubforms"], f"Family marked PASS with remaining forms: {row['id']}")
        if row["status"] in ("OWNER", "EXCLUDED", "DEFERRED", "HOLD"):
            require(row["note"], f"Missing disposition rationale: {row['id']}")

    if inventory:
        b = inventory.read_bytes()
        require(digest(b) == ledger["source"]["retrievedUTF8SHA256"], "Pinned inventory bytes differ")
        parsed = {}
        for line in b.decode().splitlines():
            if line.startswith("| ") and " | " in line:
                cells = line.split(" | ")
                key = cells[0][2:]
                if key in ORIGINAL_IDS:
                    require(key not in parsed, f"Duplicate upstream ID {key}")
                    parsed[key] = (cells[1], cells[3])
        require(set(parsed) == ORIGINAL_IDS, "Pinned inventory did not contain every ID")
        for r in rows:
            if r["id"] in ORIGINAL_IDS:
                require(parsed[r["id"]] == (r["form"], r["originalStage"]),
                        f"Original row changed: {r['id']}")
    return {
        "status": "PASS",
        "scope": "handoff custody, source receipt, original ID and ledger schema checks; no new SQL/engine/feature admission",
        "frozenCommit": BASE,
        "frozenTree": TREE,
        "head": git("rev-parse", "HEAD").decode().strip(),
        "frozenHashChecks": source_hash_count,
        "historicalReceipts": len(RECEIPTS),
        "currentHistoricalSourceMismatches": sorted(current_mismatches),
        "originalFamilyCount": len(ORIGINAL_IDS),
        "currentFamilyCount": len(rows),
        "familyStatus": dict(sorted(Counter(r["status"] for r in rows).items())),
        "workPackages": dict(sorted(Counter(r["workPackage"] for r in rows).items())),
        "upstreamInventoryByteComparison": "PASS" if inventory else "not requested",
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--require-current-source-match", action="store_true")
    parser.add_argument("--inventory", type=Path,
                        help="Optional byte-exact upstream markdown at the ledger's pinned commit")
    args = parser.parse_args()
    try:
        print(json.dumps(validate(args.require_current_source_match, args.inventory),
                         indent=2, sort_keys=True))
    except (RuntimeError, subprocess.CalledProcessError, KeyError, ValueError, OSError) as exc:
        print(json.dumps({"status": "FAIL", "reason": str(exc)}, indent=2))
        raise SystemExit(1)
