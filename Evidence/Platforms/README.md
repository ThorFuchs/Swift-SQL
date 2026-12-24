# Linux, macOS and iOS

Receipts of `Tools/qualify_platforms.py` with Swift 6.4.2, from the
[hosted run of 2026-12-24](https://github.com/ThorFuchs/Swift-SQL/actions/runs/51640319350).
The source commit in them is the pull request's merge commit, `76aca76` merged into `d09b2e0`.

| Receipt | Host | Core tests | Adapter tests | SQLite of the adapter |
| --- | --- | --- | --- | --- |
| [linux.json](linux.json) | Linux x86_64 | 118, debug and release | 16 on Swift-SQLite 1.8.0, 17 in the external package on 1.7.0 | 3.54.1 vendored with 1.7.0 |
| [macos.json](macos.json) | macOS 27.0.1, Xcode 27.2 | 118, debug and release | as on Linux | 3.54.0, system |
| [ios.json](ios.json) | iOS 27.2 simulator | 118, debug and release | 17 in the external package, debug and release | 3.54.0, system |

The iOS lane also builds both packages for devices with deployment target iOS 18.

Not covered: real devices, running on macOS 15 or iOS 18, and the native SQL oracle on
Apple platforms.
