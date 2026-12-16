# External package witness

Builds the unmodified root library as a dependency of an independently
declared package. Tests public authoring roles, exact output, UTF-8 identity
and NUL binding transport, and bounded failure. The core has no native
database requirement, including when targeting WASI.

    swift run --package-path Tools/ConsumerWitness SQLConsumerWitness

With the matching official Swift 6.4.2 Wasm SDK installed and WasmKit:

    swift build --package-path Tools/ConsumerWitness --swift-sdk swift-6.4.2-RELEASE_wasm -c release
    BIN=$(swift build --package-path Tools/ConsumerWitness --swift-sdk swift-6.4.2-RELEASE_wasm -c release --show-bin-path)
    wasmkit run "$BIN/SQLConsumerWitness.wasm"

A running WASI consumer does not establish a native SQLite adapter for WASI.
