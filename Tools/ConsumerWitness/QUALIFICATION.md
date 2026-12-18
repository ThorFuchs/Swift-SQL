# Automated local Linux and WASI qualification

Use Swift 6.4.2, its corresponding installed Wasm SDK, and WasmKit 0.3.1:

```sh
python3 -B Tools/qualify_portability.py \
  --sdk-dir /path/to/swift-sdks \
  --sdk-archive /path/to/swift-6.4.2-RELEASE_wasm.artifactbundle.tar.gz \
  --output .qualification/portability-new/receipt.json
```

The archive is optional; when supplied its SHA-256 must match the previously
verified official 6.4.2 archive. The installed SDK tree is separately hashed;
this command does not claim that it re-extracted the tree from the archive.
Choose a fresh output directory: existing Linux or WASI build scratch paths
cause a failure and are never deleted. The script checks the dependency graph,
builds and runs strict optimized external consumers, hashes both artifacts and
keeps raw logs outside tracked source. It does not qualify Apple, hosted CI,
native SQLite on WASI, or a release.
