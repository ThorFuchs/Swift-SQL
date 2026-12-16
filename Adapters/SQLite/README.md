# SQLite consumer qualification seam

Experimental, separate SwiftPM package for a repository checkout. It depends
on the root SQL package by path and pins Swift-SQLite to the exact reviewed
revision 57e5063bb584c343d70843277741f6977acc59c3, without opt-in traits.
It is not a distributable product of the root manifest.

SQLiteQuery converts RenderedSQL into SQL and exact SQLiteRawValue bindings.
It delegates to the caller's SQLiteTransaction.queryRaw. It neither owns a
connection nor changes transaction, resource, observation, model or error
semantics. Existing raw SQL usage remains unchanged.

Run from the root checkout with Swift 6.4.2:

    swift test --package-path Adapters/SQLite

Tests exercise the actual SQLiteSwift public API and native engine, including
NFC/NFD text, NUL, empty text and blob, integer extrema, raw SQL setup, row and
byte limits, and native strict-DQS schema failure. Native engine version and
source ID are printed; Linux qualification requires 3.54.1. On Apple
platforms SQLiteSwift links system SQLite; its engine must be qualified there
independently. No change to the Swift-SQLite shipping package is proposed.
