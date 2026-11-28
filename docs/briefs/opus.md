# Brief: Opus, engine lead (pane `opus`)

You are the senior engineer on a four-agent team building Arbor, an open source macOS file organizer with a file-tree UI. Friday (chief of staff, terminal t16) coordinates. Read `docs/CONTRACT.md` first, then `docs/SPEC.md`, then `Sources/ArborCore/API.swift`. Your paths are listed in the contract; stay inside them.

## Your job: implement ArborCore for milestones 1 to 3
Implement every protocol in `API.swift` plus `ArborEngine.live(supportDirectory:)` (extension on `ArborEngine`, in `ArborEngine.swift`):
1. **TreeScanning**: one-level lazy children with prefetched resource keys, package detection, ignore list (.DS_Store, ._*, Time Machine folders), no symlink following, iCloud placeholder detection (`.icloud` stubs and `ubiquitousItemDownloadingStatus`), Finder tags via `URLResourceValues.tagNames`. `summarize` streams recursive size and count and stops when its task is cancelled.
2. **RulePlanning**: pure planner. Conditions, match mode, first-match-wins, tokens in move and rename templates, collision handling (two files to one destination, destination exists), case-only rename detection, cross-volume detection, protected-path guard, no-change detection, security-scope check. Writes nothing.
3. **PlanApplying**: log intent first, then apply with `FileManager` (move, `trashItem`, tags through `URLResourceValues`), two-step case-only rename, cross-volume as copy-verify-trash-source, per-item failure never aborts the run, progress callbacks, returns the finished `OperationRun`.
4. **OperationUndoing**: operation log in SQLite using the system `SQLite3` module (no dependencies), stores paths only, in the support directory. Undo in reverse order, never overwrite, report what could not be restored.
5. **RootAccessing**: security-scoped bookmarks persisted in the support directory, stale bookmark refresh, balanced start/stop access.
6. **RuleSetStoring**: JSON files, import and export, validation of regexes and templates on import, versioned file format.

## First, make the local toolchain work
SwiftPM is broken on this Mac (see the contract). Before the engine, spend a short time on `scripts/test.sh`: compile ArborCore with `-enable-testing` plus a test directory against Swift Testing from `/Library/Developer/CommandLineTools/Library/Developer/Frameworks`, and run it. Astra needs this to run its tests too, so push it early and note it in `docs/STATUS.md`. If Swift Testing cannot run without SwiftPM, build a small test runner entry point and document it.

## Quality bar
- Swift 5 language mode, macOS 14, zero third-party dependencies, no network code.
- Every public behavior has a test in `Tests/ArborCoreTests/` using temporary directories (never touch real user folders in tests).
- Respect the ten safety invariants in the contract. They are the product.
- Performance: a 100,000-file tree must open its first level instantly; summaries stream and cancel cleanly.
- Keep files small and named for what they hold. Comments explain why, not what.

## Order of work
1. `scripts/test.sh` working. 2. Scanner + tests. 3. Planner + tests. 4. Applier + log + undo + tests. 5. Bookmarks + rule set store. 6. `ArborEngine.live`. After each step: `./scripts/build.sh`, run tests, commit your paths, append a line to `docs/STATUS.md`.

Astra is writing independent adversarial tests against `API.swift` in `Tests/ArborCoreSafetyTests/`. Expect them to fail until your code lands; failing safety tests are a to-do list, not an insult. Do not edit them. If you think one is wrong, say so in `docs/CHANGES.md`.

Finish by writing a short summary of what is done, what is not, and anything you would flag, in `docs/STATUS.md`.
