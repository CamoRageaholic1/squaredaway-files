# Security and durability review (SquaredAway, internal name Arbor)

Reviewer: Mythos. Pass 1, 2026-11-28 04:00–05:10 UTC, against HEAD `c6e78c8` plus Opus's UNCOMMITTED applier,
journal and undo files as they stood at 05:00 (early review so they are built right; findings on uncommitted code
say so and will be re-checked against the commit). Requirements: `docs/SECURITY_REQUIREMENTS.md` (SR-*).
Threat model: `docs/THREAT_MODEL.md`. Tests: `Tests/ArborSecurityTests/`.

**Would I ship today? No.** Nothing ships under the release gate anyway, but on the merits: one confirmed
crash a hostile folder can turn into a crash loop at launch (SEC-008), the journal is not power-loss durable on
macOS (SEC-020), an interrupted run can stall recovery and undo (SEC-021), and the engine-backed tests (about 70)
have not run once because `ArborEngine.live` is not in a committed, compiling state yet. What I would be
comfortable with: the design. The contract now binds previews to file identity, apply re-checks before every step,
moves are fd-relative `renameatx_np(RENAME_EXCL)`, the rule store and bookmarks meet SR-F, there is no network or
process surface, and the platform hazards that matter are pinned by tests. The gap is evidence, not intent.

## Status

| ID | Title | Sev | Owner | Status |
|---|---|---|---|---|
| SEC-008 | Folder summary traps on Int64 overflow (sparse files) | High | opus | **open**, confirmed |
| SEC-001 | `FileManager.moveItem` replaces a file created mid-move | High | opus | fix in progress (uncommitted `FileOps.swift` uses `renameatx_np(RENAME_EXCL)`), retest when committed |
| SEC-020 | Journal not durable across power loss (no `fullfsync`) | Medium | opus | open (uncommitted) |
| SEC-021 | PID-based liveness: interrupted run can stay "running"; recovery only on read | Medium | opus | open (uncommitted) |
| SEC-007 | Trash and tag act on a path string after an fd check; no post-trash identity check | Medium | opus | open (uncommitted) |
| SEC-002 | Preview not bound to file identity | Medium | opus | contract fixed (f95650c), planner fills `expectedSource` (319c2f0); applier side uncommitted; retest pending |
| SEC-036 | No sandbox, entitlements or hardened runtime yet | Medium | sonnet | open (backlog S6) |
| SEC-004 | App-side protected-path guard bypassable (case, `/private`, `/etc`) | Medium | sonnet | fixed (00b3c97 removed app policy); engine guard clean by review |
| SEC-009 | Regex bounded per match but not per plan | Low | opus | open, suspected |
| SEC-022 | SQLite open not hardened; support path links followed | Low | opus | open (uncommitted) |
| SEC-023 | Cross-volume copy path-based, not fsynced, xattrs unverified | Low | opus | open (uncommitted) |
| SEC-024 | `setiopolicy_np` (no dataless materialization) not set | Low | opus | open |
| SEC-025 | Interrupted undo later reports a restored entry as skipped | Low | opus | open (uncommitted) |
| SEC-035 | Release build compiled with `-enable-testing` | Low | opus | open |
| SEC-031 | Resource fallback walks argv[0]'s parents in release | Low | sonnet | open |
| SEC-032 | Inspector Quick Looks hostile files on selection | Low | sonnet | open (accept or setting) |
| SEC-037 | `bundle.sh` splices env vars into Info.plist XML | Low | sonnet | open |
| SEC-038 | Release binary still carries the mock engine | Info | sonnet | open until live switch |
| SEC-026 | A busy rejection consumes the single-use plan | Info | opus | note |
| C-001 | Debug driver / mock env switches in release | (High) | sonnet | **verified fixed** (9134303): 0 `ARBOR_DEMO`/`ARBOR_MOCK`/`ARBOR_SNAPSHOT_DIR`/`DemoDriver` strings in a release build of HEAD |

## Findings

### SEC-008 Folder summary traps on Int64 overflow — High
High: a hostile folder crashes the app every time it is summarized, and the app summarizes the first restored root at
launch, so one bad folder at the top of a root is a crash loop. CWE-190.
- **Where:** `Sources/ArborCore/FileSystemScanner.swift:93` `total += Int64(st.pointee.st_size)` (also `:89`).
- **Repro (confirmed):** 600 empty sparse files, each `ftruncate` to 16 PiB (APFS accepts it, 0 bytes allocated;
  `PlatformHazardTests.hazardSparseFilesOverflowLogicalSizeSums`). `FolderWalker.summarize` on that folder died with
  SIGTRAP (exit 133) before its first summary, built from HEAD in isolation. Engine test:
  `ExhaustionTests.sparseFilesDoNotOverflowSummaries` (gated). A disk image, an external drive or a sparse-aware
  archive delivers such a folder.
- **Fix:** `addingReportingOverflow`, saturate at `Int64.max` (SR-G3). Same for `PackageSize`. Consider summing
  allocated blocks for every file, not only packages, if the column is meant as "size on disk".

### SEC-001 `FileManager.moveItem` replaces a file created mid-move — High
High: breaks invariant 3 (never overwrite) whenever anything creates the destination during the move: a browser
finishing a download, a sync client, a second app instance. CWE-367.
- **Evidence (confirmed, platform):** `PlatformHazardTests.hazardFileManagerMoveItemOverwritesRacingCreate`. Called
  sequentially, `moveItem` refuses an existing destination (error 516); under a race it replaced the racer's file in
  2,902 of 3,000 tries. `renamex_np(RENAME_EXCL)` lost 0 of 1,500 (`renamexExclNeverOverwritesRacingCreate`).
  `copyItem` and `copyfile(COPYFILE_EXCL)` lost nothing.
- **Status:** the approved contract requires the kernel no-overwrite rename; uncommitted `FileOps.swift:91` uses
  `renameatx_np(..., RENAME_EXCL)` between checked directory fds. Close on commit plus
  `ConcurrencyTests.destinationCreatedDuringApplyIsNeverReplaced` and `SourceSurfaceTests.engineUsesNoReplacePrimitives`.

### SEC-020 Journal is not durable across power loss — Medium
Medium: on macOS `fsync` does not flush the drive's cache, so `synchronous=FULL` alone can lose a committed intent
on power loss, and invariant 7 (intent logged before the change) silently stops holding. CWE-662.
- **Where (uncommitted):** `OperationLog.swift:106` sets `journal_mode=WAL; synchronous=FULL; foreign_keys=ON` only.
- **Fix:** add `PRAGMA fullfsync=ON; PRAGMA checkpoint_fullfsync=ON` (SR-D3). Cannot be tested here without cutting
  power; checked by inspection.

### SEC-021 Interrupted runs: PID liveness and late recovery — Medium
Medium: after a crash, if the dead process's PID is reused, the run stays "running": `undo` throws `busy` for it and
`reconcileInterruptedRuns` never settles it. Recovery also runs only when the log is read, not before a new apply
starts, so a new run can act on files an unsettled run still claims (SR-D8). Durability, no direct data loss.
- **Where (uncommitted):** `OperationLog.swift:293` (`kill(pid, 0)`), `OperationUndoer.swift:33`, `PlanApplier.swift:34`.
- **Fix:** decide liveness with the lease, not the PID: while holding `MutationLease` (exclusive `flock`), any run
  marked running that this process is not applying is dead by definition. Reconcile under the lease at the start of
  every apply and undo. **Check:** `CrashHarnessTests.*` (gated).

### SEC-007 Trash and tag act through a path after an fd check — Medium
Medium: a local racer that swaps a parent folder for a symlink between `verifiedTarget`'s fd check and the syscall
redirects the Trash or the tag write to an item outside the granted root (recoverable from the Trash, but outside
scope). The trash result is recorded without comparing its identity with the checked item. CWE-367.
- **Where (uncommitted):** `PlanApplier.swift:114-126` (`FileOps.trash(target)`, `TagStore.add(tag, to: target)`),
  `OperationUndoer.swift:96` (`TagStore.remove`), `TagStore.swift:16,62` (path `getxattr`/`setxattr`; NOFOLLOW guards
  only the last component). Confirmed hazard: `PlatformHazardTests.taggingThroughSymlinkURL` shows URL tagging follows
  links (TagStore already avoids that part).
- **Fix:** SR-C3: `openat(folder.fd, name, O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)`, `fstat` identity, then
  `fgetxattr`/`fsetxattr` on that fd. SR-C4: after `trashItem`, `lstat` the resulting URL; a different `(dev, ino)`
  means `needsRecovery`, never `done`. **Check:** `EngineAttackTests.intermediateDirectorySwappedForSymlink`,
  `sourceSwappedForSymlinkAfterPlanIsNotFollowed` (gated).

### SEC-002 Preview not bound to file identity — Medium
Medium: an atomic save (new inode, same name) between preview and apply let the engine act on a file nobody
previewed. Same proposal as Astra's P0. **Fixed in contract** (`FileSnapshot`, `sourceChanged`); `SafetyGate.check`
compares `expectedSource` (dev, ino, kind; size and mtime for files). **Retest:**
`EngineAttackTests.sourceReplacedByDifferentFileAfterPlanIsSkipped` when the engine runs.

### SEC-036 No sandbox, entitlements or hardened runtime yet — Medium
Medium for distribution: an unsandboxed build can touch anything the user can, so every engine bug has full reach.
`bundle.sh` ad-hoc signs without `--options runtime`. Backlog S6. **Check:** `SourceSurfaceTests.entitlementsAreMinimal`
(passes vacuously today: no file), `bundleScriptDeclaresNoRemoteSurface`.

### SEC-004 App-side protected-path guard bypassable — Medium (fixed)
The app's `ProtectedPaths` (mock and the old `ManualPlanBuilder`) compared standardized strings: `/system`,
`~/library` (case-insensitive volume), `/etc`, `/var/root` and `/private/etc` (standardization strips `/private`)
were all "not protected" (harness compiled from the real source, 2026-11-28). Fixed by 00b3c97: manual actions now
go through the engine planner. The engine's `ProtectedPaths.swift` checks lexical and canonical spellings with a
case- and normalization-insensitive key and covers `/etc`, `/private/etc`; looks right by review. **Retest:**
`EngineAttackTests.protectedPathSpellingsAreBlocked`, `symlinkIntoProtectedTreeIsBlocked` (gated, plan only).

### SEC-009 Regex bounded per match, not per plan — Low (suspected)
`RegexGuard.firstMatch` stops one match after 50 ms and validation probes reject `(a+)+`-style patterns
(`RuleValidator.swift:118,180`). A pattern that stays just under the budget on each name still costs 100,000 x 50 ms
(about 80 minutes) on a big tree. Suspected, not reproduced: needs a pattern that survives the probes yet runs
tens of ms per name. **Fix:** a cumulative regex budget per plan (SR-G1, 2 s) that fails the rule with a visible error.

### SEC-022 SQLite open and support directory not hardened — Low
`SQLiteDatabase.swift:25` opens without `SQLITE_OPEN_NOFOLLOW`; no `SQLITE_DBCONFIG_DEFENSIVE`, no
`TRUSTED_SCHEMA 0`, no `quick_check` on open (SR-D2, D3, D5). `OperationLog.swift:97` creates `Journal/` with
`createDirectory` (follows links in the support path) and does not `lstat`/owner-check the support directory the way
`PrivateFiles.ensureDirectory` does (SR-D1). Tampered-support-directory attacker only. **Fix:** reuse
`PrivateFiles.ensureDirectory` for both folders; add the flags and pragmas.

### SEC-023 Cross-volume copy is path-based and unsynced — Low
`FileOps.swift:115` copies with `copyItem(atPath: srcReal, toPath: dstFolder.realPath + temp)`: a destination folder
swapped during a long copy puts a full copy of the user's file outside the root, and the stray copy is not cleaned up
(`identity(in: dstFolder, temp)` is nil, so only "The copy disappeared" is reported). No `F_FULLFSYNC` before the
source is trashed; `sameTree` ignores xattrs. **Fix:** SR-C5 (create the partial inside the open folder fd, `fcopyfile`
per file, fsync, compare xattrs). Cross-volume harness on a disk image is still to be written.

### SEC-024 Dataless materialization not disabled process-wide — Low
`ArborEngine.live` does not call `setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS,
IOPOL_MATERIALIZE_DATALESS_FILES_OFF)` (SR-A1; probed: returns 0 here). Today placeholders are kept out by
`SafetyGate` and `ItemInfo` flags; the policy makes a missed check fail closed in the kernel instead of downloading.

### SEC-025 Interrupted undo misreports — Low
If undo is killed after `mover.move` but before `markUndone` (`OperationUndoer.swift:42-43`), the entry stays `done`;
the next undo finds nothing at `toPath` and reports it skipped ("no longer at"), although the file is back. No data
loss; the report is wrong. **Fix:** mark an `undoing` state with the target before the move, settle it like apply.

### SEC-035 Release build compiled with `-enable-testing` — Low
`scripts/build.sh:11` builds the release ArborCore with `-O -enable-testing` (internal symbols exported for
`@testable`). Not for a distributed binary. **Check:** `SourceSurfaceTests.releaseBuildIsNotTestable` (fails today).

### SEC-031 Resource fallback walks argv[0]'s parents in release — Low
`Sources/Arbor/AppInfo.swift:38`: when the bundled SVG or ATTRIBUTION.md is missing, the release app searches up to six
parent folders of `CommandLine.arguments[0]` and decodes the first SVG it finds. Fix: `#if DEBUG` around the fallback.

### SEC-032 Inspector Quick Looks hostile files on selection — Low
`Sources/Arbor/Views/InspectorView.swift:87`: selecting a row renders the file with `QLPreviewView`, so arrow-keying
through a downloaded tree feeds every file to Quick Look generators (Apple's sandboxed extensions, as in Finder's
column view). Placeholders and links are excluded. Accept the risk in writing, or add a setting to preview only on
space.

### SEC-037 `bundle.sh` splices environment into Info.plist — Low
`scripts/bundle.sh:12-13,43-67`: `ARBOR_VERSION`/`ARBOR_BUILD` are pasted into XML unescaped. Build-time input only.
Fix: validate `^[0-9.]+$` before use.

### SEC-038 Release binary carries the mock engine — Info
`strings` on a release build shows `MockEngine` (expected while `EngineFactory.make` returns the mock). When the
switch to `ArborEngine.live` lands, compile `Mocks/` only under `#if DEBUG` so a release can never run on the mock.

### SEC-026 A busy rejection consumes the plan — Info
`PlanApplier.swift:17-22` consumes the registry entry before taking the lease, so "busy" also invalidates the
preview. Safe direction; the UI must say "preview again".

## Checked and found clean (this pass)
- No network code (source tripwire; release binary links no Network/CFNetwork/WebKit, `nm -u` shows no socket or
  URLSession symbols). No `Process`, shell, AppleScript, `dlopen`, URL scheme, `NSWorkspace.open` (tripwire).
- C-001: release build of HEAD has no debug driver or env switches. Remaining env/launch inputs: `UserDefaults` keys
  `defaultSort`/`autoSummarize` (settable by launch argument, harmless).
- Drag and drop: internal only (`validateDrop` requires our own outline view as source), drops become engine plans.
  Icons come from the type, not the file. Reveal in Finder does not open the file.
- Glob: linear single-backtrack matcher (`Glob.swift`); also BSD `fnmatch` is linear on this Mac.
- Templates: NUL, `/`, `.`, `..`, new leading dot and 255-byte limit enforced after expansion (`Template.swift`,
  `NameRules`); destinations then pass the canonical grant check.
- Rule limits: days capped at 100,000 (no `days * 86400` overflow), negative sizes rejected, empty condition list
  matches nothing, tags with control characters refused (no forged Finder colors).
- RootAccess (Sonnet, c6e78c8): protected and too-broad roots refused, `.withoutMounting`, stale refresh, balanced
  start/stop, roots.plist 0600 atomic, bounded non-blocking reads.
- RuleSetStore (Sonnet, c6e78c8): files named by UUID only, delete confined to regular files in `rulesets/`, bounded
  read, FIFO refused, depth counted iteratively, versioned envelope, fresh IDs on import, export never overwrites.
- SQL (uncommitted journal): every value bound, `SQLITE_TRANSIENT`, no extension loading, constant pragmas only.
- Scanner: metadata only (lstat, path `getxattr` NOFOLLOW, fts physical), FIFOs never opened, packages never entered.
- Platform facts pinned by tests: dangling links invisible to `fileExists`, path strings are not identities
  (`/private` stripping, case, firmlinks), NFC/NFD aliases, hard links share tags, regex backtracking is exponential.

## Not checked yet (do not assume)
- **Anything that needs the live engine**: about 70 gated tests (attacks, store, log, SIGKILL harness, exhaustion,
  concurrency, fuzz, soak). They compile against the approved API; they have not run.
- Cross-volume moves and volume unmount mid-copy (needs a disk image via `hdiutil`), disk full, read-only volume.
- Case-sensitive volumes (Report.txt and report.txt as two files).
- Sanitizers on the engine: `swiftc -sanitize=address` and `-sanitize=thread` both work with the Command Line Tools
  here (probed); not yet run over the suites.
- Sandboxed build behavior (bookmark scope, TCC) and notarization: no entitlements yet.
- Power-loss durability (SEC-020) is reasoned, not tested.
- Quick Look generator hardening and Apple frameworks: out of scope (`THREAT_MODEL.md`).
