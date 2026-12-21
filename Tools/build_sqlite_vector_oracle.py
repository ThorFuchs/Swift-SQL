#!/usr/bin/env python3
"""Build SQLite-Vector 1.2.0 as a loadable extension for the native oracle.

Inputs are the vendored, unmodified SQLite-Vector sources from a Swift-SQLite
checkout (Sources/CSQLiteSwiftVector/vendor/sqlite-vector, commit 2c472d4) and the
SQLite 3.54.1 headers. Every input is checked against the pinned SHA-256 below
before compiling. The result is test-only: it is loaded on disposable oracle
connections and is not a shipping artifact or a provider recommendation.
"""
import argparse
import hashlib
import json
import shutil
import subprocess
import sys
from pathlib import Path

VENDOR = {
    "sqlite-vector.c": "7b445e7cfe52c0c1027dff6ab6264d2f1812f65770599c4ede6250228e41b5e9",
    "sqlite-vector.h": "6a563a04f52654fda5a9dc924ce7070b906d8a2175842685954256897c963494",
    "distance-cpu.c": "29ea1c768e3e014651045f2ce495d6bd4871e87c9247b1c5585de2ab05e1cd77",
    "distance-cpu.h": "d7c8f09f7aa5ce2a55176c22accd85fd8726a62c1bfe187c51ca6b04ba6919fe",
    "distance-sse2.c": "4a85197a6c9dd84749ae02809801c41160bf2ce7dabb4e13dc8512614231b3a7",
    "distance-sse2.h": "cf7ad30f40d1a7ec69996a6fe609c30a22051b1b601ac907d550bd6065136f8c",
    "distance-avx2.c": "80a7d6f2c7015ee1cf29395768b48313794d2bbd7c909132eb0316cc6117ec42",
    "distance-avx2.h": "25d67917cf8b8fec3b171243be4db52662454a9dd57421442a2f1769c392c82a",
    "distance-avx512.c": "121ed8f9f8ff3e5a64b8fe84af5f16de5e6e0d6e97536fa306fc03ae5b4f88c1",
    "distance-avx512.h": "32dad6fb92b0740f69efe67123f46e5ba0d3af5bb2361122d04b1d35b0f63445",
    "distance-neon.c": "b97edfa7bc47f5d42951593d5a986e4ba803ee50e539d7125f2b27bf9b6264b4",
    "distance-neon.h": "38a8b401801a63725213eb67dc424c2c31492788726eed2a56eed464e8383292",
    "distance-rvv.c": "2cd9bcf37f90dd6757bc0c8778d17bc0fe4caa867e0304efd579d3a61b300add",
    "distance-rvv.h": "113b69c45c054e5c49c38f86698e26774392af9c22a2dab43da2c7055f0ed631",
    "fp16/bitcasts.h": "f5682e7826c47714fa47508bf4f098a45392dc985ec116b203b16a37f5243e94",
    "fp16/fp16.h": "c0e1100313e9e990360ef405b0d1353bf059d9e4c9e07344c015fc5800c4c897",
    "fp16/macros.h": "b3e945eec6485017e99cecec94c666ec00471405b1e0951aac0f7817011436e5",
}
# sqlite3.h from the 3.54.1 amalgamation; sqlite3ext.h from sqlite/sqlite tag version-3.54.1 (src/sqlite3ext.h).
HEADERS = {
    "sqlite3.h": "d6c84557261893439b341d2e6c35187ae3ea24fbfd843ad94616f72d89242b8c",
    "sqlite3ext.h": "48963abfefb41ac329ef9d706acb5eadba952a99a748285c9ded6b5e0942721b",
}
SOURCES = ["sqlite-vector.c", "distance-cpu.c", "distance-sse2.c", "distance-avx2.c",
           "distance-avx512.c", "distance-neon.c", "distance-rvv.c"]


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vendor", type=Path, required=True, help="Swift-SQLite Sources/CSQLiteSwiftVector/vendor/sqlite-vector")
    parser.add_argument("--headers", type=Path, required=True, help="directory with SQLite 3.54.1 sqlite3.h and sqlite3ext.h")
    parser.add_argument("--output", type=Path, required=True, help="path of the loadable extension to write")
    parser.add_argument("--cc", default=shutil.which("cc") or "cc")
    arguments = parser.parse_args()
    for name, digest in VENDOR.items():
        if sha256(arguments.vendor / name) != digest:
            raise SystemExit(f"pinned SQLite-Vector input differs: {name}")
    for name, digest in HEADERS.items():
        if sha256(arguments.headers / name) != digest:
            raise SystemExit(f"pinned SQLite header differs: {name}")
    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    command = [arguments.cc, "-O2", "-fPIC", "-shared", "-I", str(arguments.headers), "-I", str(arguments.vendor),
               *[str(arguments.vendor / name) for name in SOURCES], "-o", str(arguments.output), "-lm"]
    subprocess.run(command, check=True)
    receipt = {"provider": "SQLite-Vector", "version": "1.2.0", "commit": "2c472d49162238eac8d10f99f69ed6318b0f80d4",
               "license": "Apache-2.0 (FP16 headers MIT)", "extensionSHA256": sha256(arguments.output),
               "compiler": subprocess.run([arguments.cc, "--version"], capture_output=True, text=True).stdout.splitlines()[0],
               "compilerArguments": [Path(command[0]).name, *command[1:5], "<headers>", "-I", "<vendor>", *SOURCES, "-o", "<output>", "-lm"]}
    json.dump(receipt, sys.stdout, indent=2)
    print()


if __name__ == "__main__":
    main()
