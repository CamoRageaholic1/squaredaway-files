# Contributing

SquaredAway Files is a local macOS file organizer. The safety invariants below are the product. A change that breaks one of them is not ready, even if the tests are green.

The public engine surface is `Sources/SquaredAwayCore/API.swift`. Do not change a signature there. If you need a new one, append a request to `docs/CHANGES.md` (what, why, and the proposed signature) and keep working against the current contract.

## Build

macOS 14 or later. Swift 5 language mode. No third-party dependencies.

With Xcode:

```sh
swift build
```

With only the Command Line Tools (Apple silicon):

```sh
./scripts/build.sh
```

That script writes `.build/local/SquaredAwayFiles`. `swift build` writes `.build/debug/SquaredAwayFiles`. `Package.swift` is for Xcode. Do not add a package dependency.

## Test

Tests use Swift Testing (`import Testing`, `@Test`, `#expect`). There is no XCTest target.

The path this repo expects is `scripts/test.sh`. It compiles each suite and runs the binary inside the write jail. `swift test` does not enter that jail.

With Xcode, `swift test` is the package entry. It is not the run this repo records:

```sh
swift test
```

With only the Command Line Tools, and for any recorded run:

```sh
./scripts/test.sh
./scripts/test.sh Tests/SquaredAwayCoreTests
./scripts/test.sh Tests/SquaredAwayCoreSafetyTests -- --filter Undo
```

With no arguments, `scripts/test.sh` runs every directory under `Tests/`. Arguments after `--` are passed to the Swift Testing runner (`--filter`, `--skip`, `--no-parallel`, `--verbose`, `--xunit-output`). The script compiles SquaredAwayCore with `-enable-testing` and must run outside a sandbox that blocks `xcrun`'s cache directory.

Suites:

- `Tests/SquaredAwayCoreTests` covers the engine.
- `Tests/SquaredAwayCoreSafetyTests` is the adversarial safety suite.

### Temporary directories only

Tests create their own temporary directories and delete them when they finish. A test must not read or write a real user folder. That includes home, Desktop, Documents, Downloads, and iCloud Drive. Create a temporary directory for the test and stay inside it.

## Code style

- Keep files small and name them for what they hold.
- Comments explain why. Do not restate what the code does.
- Stay in Swift 5 language mode and on macOS 14.
- No third-party dependencies. The system `SQLite3` module is part of the OS and is the storage the engine may use.
- No network code, no analytics, and no telemetry.

## Review checklist

1. Nothing changes on disk without a preview that the user applied. The planner never writes.
2. Never delete. The only removal is moving to the Trash (`FileManager.trashItem`).
3. Never overwrite. If the destination exists, the item is blocked, not replaced.
4. Same-volume moves, and both steps of a case-only rename, use the kernel rename with atomic no-overwrite (`renamex_np` with `RENAME_EXCL`). Cross-volume is flagged and handled as copy, verify, then Trash the source. Never copy, then delete.
5. Case-only renames go through a temporary name (two steps).
6. Packages are single items. Symlinks are never followed. iCloud placeholders are never read.
7. The intent is written to the operation log before the first change. Undo reverses in reverse order and never overwrites.
8. These paths can never be a source or a destination: `/`, `/System`, `/Library`, `/Applications`, `/usr`, `/bin`, `/private`, the home folder itself, and `~/Library`.
9. Offline. No telemetry. No network code at all. The operation log stores paths and the minimum identity, operation, and recovery metadata. It never stores file contents.
10. No third-party dependencies.

## Reporting a bug that lost or moved a file

Use the bug report form. Include:

- The macOS version.
- The commit you built, or the path of the binary you ran. There is no release version number yet.
- The rule set JSON.
- The root folders, the source path, and the destination path, if you are willing to share those paths.
- Whether a preview was on screen, and every blocking issue or warning it showed.
- What was on disk afterward, compared with the preview.
- Whether you tried undo, what it restored, and what it skipped.
- When the run happened.

Do not send the contents of your files, secrets, or a copy of your home folder. The operation log holds paths and identity and recovery metadata, not file contents. Paste paths, not file bodies.

A bug that did not move a file can use the same form. Say what you did and what you expected.
