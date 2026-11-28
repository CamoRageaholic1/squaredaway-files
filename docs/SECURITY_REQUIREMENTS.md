# Security requirements (build to these; Mythos tests to them)

Owner: Mythos. Scope: the applier, journal, undo, single-run gate, bookmarks (RootAccess), rule store and
rule matching. Each line is checkable: **Check** names the test in `Tests/SquaredAwaySecurityTests/` (or Astra's
suite) or the inspection that proves it. "MUST" is the bar for closing the matching finding in
`docs/SECURITY_REVIEW.md`. Every primitive named here was probed on this Mac (macOS 27.2 SDK, SQLite 3.54):
see `PlatformHazardTests`. Contract text in `API.swift` wins where this is silent; where they conflict, raise it.

## A. Process setup (once, at engine creation)
- **SR-A1** Call `setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)`.
  Then no syscall can download an iCloud placeholder (invariant 6 enforced by the kernel, not by care). Fail
  engine creation if it returns non-zero. **Check:** source inspection; `placeholderIsFlaggedAndBlockedWithoutReading` (Astra).
- **SR-A2** No environment variable or launch argument changes engine behavior in a release build. **Check:** `strings` on the release binary (M3).

## B. Paths and identity (every check that guards a mutation)
- **SR-B1** Compare locations by identity, not text: `(st_dev, st_ino)` from `lstat`/`fstat`. Text comparison is
  allowed only on `realpath` output with byte-exact (`utf8`) equality, plus the case/normalization key for
  collision and guard checks (as `Paths.key` does). Never `hasPrefix(root)` without the trailing `/`.
  And never `String.hasPrefix` / `hasSuffix` on a path at all (added 2026-11-28, SEC-040): Swift compares
  grapheme clusters, so `"/a/b/\u{0301}x".hasPrefix("/a/b/")` is false. Compare the `utf8` views:
  `path.utf8.starts(with: (folder + "/").utf8)`, after applying the same key to both sides.
  **Check:** `rootPrefixSiblingIsOutside`, `protectedPathSpellingsAreBlocked`, `hazardPathStringsAreNotIdentities`,
  `CombiningMarkEngineTests.*`, `pathContainmentIsByteWise`.
- **SR-B5** (added 2026-11-28, SEC-044) Paths are byte strings to the kernel, so the engine splits them on bytes:
  components with `path.utf8.split(separator: 0x2F)`, parent and last component with `utf8.lastIndex(of: 0x2F)`,
  "contains a slash" with `name.utf8.contains(0x2F)`. Never `split(separator: "/")`, `lastIndex(of: "/")` or
  `contains("/")` on a String: a combining mark after the slash, or a prepend character (U+0600) before it, fuses
  with it into one Character and the separator disappears. And at the last moment: a name passed to
  `renameatx_np`, `mkdirat`, `openat` or `fstatat` relative to a folder descriptor MUST be one component (no 0x2F
  byte, not `.` or `..`), checked in `FileOps` itself, failing closed. Kernel backstop where available:
  `RENAME_RESOLVE_BENEATH`, `O_RESOLVE_BENEATH` (probed here: the escape fails with errno 107).
  **Check:** `HiddenDotDotTests.*`, `fuzzPlanNeverEscapesRootAndNeverWrites`.
- **SR-B2** Every path handed to a mutating syscall is the canonical (`realpath` of the parent + final name) spelling,
  and the syscall carries a no-follow-anywhere flag: `RENAME_NOFOLLOW_ANY` on `renamex_np`, `O_NOFOLLOW_ANY` on `open`.
  The kernel then refuses (`ELOOP`) if any component became a symlink after the check. Note `/var` and `/tmp` are
  links: a non-canonical spelling fails closed, which is correct. **Check:** `intermediateDirectorySwappedForSymlink`,
  `rootSwappedForSymlinkAfterGrant`, Astra `stalePreviewCannotEscapeThroughReplacedParent`.
- **SR-B3** Immediately before each change (not once per run): re-run `SafetyGate.check` with the stored
  `expectedSource`, then compare the source's `lstat` `(dev, ino, kind)` with the snapshot. Mismatch => `sourceChanged`,
  item skipped. For files also compare size and mtime (an atomic save keeps the name, changes the inode).
  **Check:** `sourceReplacedByDifferentFileAfterPlanIsSkipped`, `sourceSwappedForSymlinkAfterPlanIsNotFollowed`.
- **SR-B4** Grants come only from roots restored from bookmarks in this engine (`SafetyGate(grantedRoots:)`), never from
  `Plan.roots`. **Check:** Astra `manualPlanCannotInventGrantedRoot`, `removedRootIsNoLongerGranted`.

## C. Mutation primitives (invariants 2, 3, 4, 5)
- **SR-C1** Same-volume move and rename: `renamex_np(src, dst, RENAME_EXCL | RENAME_NOFOLLOW_ANY)` and nothing else.
  Not `FileManager.moveItem`: it checks then renames, and on this Mac a file created in between was replaced in
  2,902 of 3,000 tries (`hazardFileManagerMoveItemOverwritesRacingCreate`). `EEXIST` => `destinationExists`, skipped.
  **Check:** `engineUsesNoReplacePrimitives` (source scan), `destinationCreatedDuringApplyIsNeverReplaced`.
- **SR-C2** Case-only rename: step 1 `renamex_np(src, tmp, EXCL|NOFOLLOW_ANY)`, step 2 `renamex_np(tmp, dst, EXCL|NOFOLLOW_ANY)`,
  `tmp` = same folder, name `.arbor-case-<run>-<entry>` (fixed prefix, recognizable on recovery). The journal records
  `tmp` in the intent BEFORE step 1. **Check:** `killMidCaseOnlyRenameLeavesNoTemporaryName`, Astra `caseOnlyRenamePreservesContentAndUndo`.
- **SR-C3** Add tag: `open(path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)` (O_NONBLOCK so a FIFO cannot
  block; NOFOLLOW so a symlink is refused, never its target tagged), `fstat` the fd and compare identity (SR-B3),
  read tags with `fgetxattr`, write with `fsetxattr` on that fd. Never set tags through a URL or a path.
  Record `tagWasPresent` before writing. **Check:** `symlinkedFileAddTagLeavesTargetUntouched`, `fifoInTreeIsNeverOpened`.
- **SR-C4** Trash: re-check (SR-B3), then `FileManager.trashItem(at:resultingItemURL:)`; then `lstat` the resulting URL
  and require the same `(dev, ino)`. Journal the resulting path and identity. If the identity differs, mark the entry
  `needsRecovery` (never "done"). A symlink is trashed as a link. **Check:** `symlinkedFileTrashMovesLinkOnly`, Astra `trashRecordsRecoverableLocationAndUndoRestores`.
- **SR-C5** Cross-volume move: `copyfile(src, partial, nil, COPYFILE_ALL | COPYFILE_EXCL | COPYFILE_NOFOLLOW [| COPYFILE_RECURSIVE])`
  into `partial` = destination folder + `.arbor-partial-<run>-<entry>`; `F_FULLFSYNC` every copied regular file;
  verify (type, size, full bytes, xattrs, per entry for folders and packages); then `renamex_np(partial, dst, EXCL|NOFOLLOW_ANY)`;
  only then trash the source (SR-C4) and record `sourceTrashPath`. A failed or unverified copy is moved to the Trash
  under its partial name, never left under the final name and never deleted. **Check:** cross-volume harness (disk image, pending), `hazardFileManagerCopyItemOverwritesRacingCreate`.
- **SR-C6** No deletion or truncation API in SquaredAwayCore except the rule store's own files (SR-F4), each line marked
  `// squaredaway:allow-delete`. **Check:** `engineHasNoDeletionOrTruncation`.
- **SR-C7** Never `open` a user file for reading or writing except SR-C3 (metadata fd) and SR-C5 (copy). Never open FIFOs,
  devices or sockets: `lstat` type check first, `O_NONBLOCK` always. **Check:** `fifoInTreeIsNeverOpened`.

## D. Journal (SQLite, system library only)
- **SR-D1** Support directory: `lstat` must show a real directory owned by `getuid()`, not a symlink; create with
  `mkdir(0700)` then `chmod(0700)` (umask-proof). Refuse to run if it is group- or world-writable.
  **Check:** `supportDirectoryAndLogArePrivate`.
- **SR-D2** Create the database file first with `open(O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600)`, so SQLite's
  `-wal` and `-shm` inherit 0600. Open with `sqlite3_open_v2(path, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW | SQLITE_OPEN_FULLMUTEX)`.
  **Check:** `supportDirectoryAndLogArePrivate`.
- **SR-D3** (amended 2026-11-28) On every open, in order: `PRAGMA trusted_schema=OFF`; never enable extension loading
  (it is off unless `sqlite3_enable_load_extension` is called; the tripwire flags any `load_extension`). The
  `sqlite3_db_config(SQLITE_DBCONFIG_DEFENSIVE …)` call first written here is WAIVED: `sqlite3_db_config` is
  C-variadic, Swift cannot call it, and a C shim would break "plain swiftc, no extra targets". What DEFENSIVE would
  add (refusing writes to shadow tables and schema edits through SQL) is covered by the engine never running
  caller-supplied SQL (SR-D6) plus the file being 0600 in a 0700 folder. Then:
  `sqlite3_busy_timeout(5000)`; `PRAGMA journal_mode=WAL` (check the returned
  value is `wal`); `PRAGMA synchronous=FULL`; `PRAGMA fullfsync=ON`; `PRAGMA checkpoint_fullfsync=ON` (on macOS plain
  `fsync` does not flush the drive cache; without these two a power cut can lose a "durable" intent);
  `PRAGMA foreign_keys=ON`; `PRAGMA cell_size_check=ON`. **Check:** `logIsDurableAndVersioned` + source inspection.
- **SR-D4** Schema version in `PRAGMA user_version` (> 0). Higher than this build knows => open read-only, refuse all
  mutation with a clear error. **Check:** `futureSchemaIsRefused`.
- **SR-D5** `PRAGMA quick_check` on open. Not `ok`, or `SQLITE_CORRUPT`/`SQLITE_NOTADB` at any time => no mutation.
  Rename the damaged file aside (`journal.corrupt-<timestamp>.sqlite`, never delete), start a new journal only after
  the user is told. **Check:** `damagedLogNeverAllowsUnloggedChanges` (header, truncate, pages).
- **SR-D6** SQL: `sqlite3_prepare_v2` + `sqlite3_bind_*` only; text bound with `SQLITE_TRANSIENT`; no string-built SQL
  except constant pragmas (mark `// squaredaway:sql-literal-ok`); no `sqlite3_exec` with data. Store paths as the exact
  UTF-8 bytes of the file system representation and compare with byte equality. **Check:** `sqlIsParameterized`,
  `sqlMetacharacterPathsRoundTripExactly`.
- **SR-D7** Write-ahead order per item: (1) `BEGIN IMMEDIATE` … insert entry `pending` with every recovery fact
  (from, to, temp name, expected identity) … `COMMIT` (returns only after fsync under SR-D3); (2) the syscall;
  (3) `BEGIN IMMEDIATE` … set `done`/`failed` + `resultIdentity` … `COMMIT`. If (1) fails, do not run (2) and stop the run
  (`needsRecovery`). A run row (`completion`) is written before its first entry. **Check:** `killMidApplyNeverLosesOrDuplicates`,
  `lockedLogDoesNotHangOrSkipLogging`, `readOnlyLogBlocksChanges`.
- **SR-D8** Recovery on engine open, before any new mutation: every `pending` entry is reconciled by identity at its
  known locations (source, temp, destination, trash): exactly one match => `done` or `skipped` accordingly; none or
  several => `needsRecovery` with a reason. Never guess. **Check:** `killMidApplyNeverLosesOrDuplicates`, `killMidUndoCanBeResumed`.
- **SR-D9** The journal stores paths, tags, identities and outcomes. Never file contents or content hashes.
  **Check:** `logStoresPathsNotContents`.

## E. Undo and the single-run gate
- **SR-E1** Undo loads the run by `run.id` from the journal and ignores the caller's entries. Per entry, newest first:
  check `resultIdentity` at `toPath` (or `sourceTrashPath`), then the same primitives as apply in reverse
  (`renamex_np` with `EXCL|NOFOLLOW_ANY`; tag removal via fd only if `tagWasPresent == false`). Record `undone` per
  entry with the SR-D7 order, so a killed undo resumes and a finished one is a no-op.
  **Check:** `killMidUndoCanBeResumed`, Astra `undoTwiceIsIdempotentEvenWithStaleRunValue`, `undoMustNotMoveReplacementAtOldDestination`.
- **SR-E2** One mutation run (apply or undo) per support directory: `open(<support>/run.lock, O_CREAT|O_NOFOLLOW|O_CLOEXEC, 0600)`
  + `flock(LOCK_EX | LOCK_NB)`, held for the whole run (the kernel releases it if the process dies). Inside the process,
  an actor flag held across awaits. Busy => `SquaredAwayError` busy, never a queue. **Check:** `twoConcurrentAppliesOfOnePlan`, `twoEnginesShareOneSupportDirectory`.
- **SR-E3** The progress callback runs with no engine lock held that it could need, and a re-entrant apply from it gets busy.
  Cancellation is checked before each item; the run is returned with `completion == .cancelled`.
  **Check:** `cancellationMidApplyKeepsLogAndDiskInAgreement`.

## F. Bookmarks (RootAccess) and rule store
- **SR-F1** `addRoot`: create with `url.bookmarkData(options: .withSecurityScope)`; refuse the folder if
  `ProtectedPaths.isProtectedDropFolder(canonical)` (rejects `/`, `/private`, `/var`, `/Users`, `/Volumes`, the bare
  home folder, every protected tree such as `~/Library`; allows `~/Downloads`, an external volume's folders, iCloud Drive).
  Store `<support>/roots.plist`, mode 0600, written atomically. **Check:** `protectedFolderCannotBecomeRoot`.
- **SR-F2** `restoreRoots`: resolve with `[.withSecurityScope, .withoutUI, .withoutMounting]` (`.withoutMounting` keeps
  bookmark resolution from mounting a network share: invariant 9). Re-apply SR-F1 to the resolved URL; a root that now
  resolves to a protected or non-directory location is dropped and reported. Stale => re-create from the resolved URL.
  Start access once per root (idempotent across repeated calls); `stopAccessingAll` and `removeRoot` stop exactly what
  was started. Garbage bookmark data => that root is skipped with an error, never a crash. **Check:** `tamperedSupportFilesDoNotCrashRestore`, `removedRootIsNoLongerGranted`.
- **SR-F3** Rule set files are named `<support>/rulesets/<lowercase UUID>.json` from the set's `id` only, never its name.
  Writes: temp file `O_CREAT|O_EXCL|O_NOFOLLOW` 0600 in the same folder, `fsync`, `rename` over the old file.
  **Check:** `ruleSetNameCannotEscapeStoreOnSave`.
- **SR-F4** Delete removes only `<support>/rulesets/<uuid>.json` after `lstat` shows a regular file. **Check:** `ruleSetDeleteIsConfinedToStore`.
- **SR-F5** Import: `open(O_RDONLY | O_NONBLOCK | O_CLOEXEC)`, `fstat` must be `S_IFREG` (refuses FIFO, device,
  folder), `st_size <= 1 MiB`, read at most limit + 1 bytes and refuse if more; nesting depth <= 32 counted before
  decoding; an envelope with `formatVersion` (refuse unknown or higher); validate with the shared `RuleValidator`;
  assign a fresh set ID (and rule IDs); never replace an existing set; reject whole on any error.
  **Check:** `importFromFifoDoesNotHang`, `oversizedImportIsRefusedQuickly`, `deeplyNestedImportDoesNotCrash`,
  `formatIsVersionedAndFutureVersionsAreRefused`, `importDoesNotReplaceExistingRuleSet`, `importValidatesRules`, `fuzzImportNeverCrashes`.

## G. Rule evaluation limits
- **SR-G1** Regex: match with `enumerateMatches(in:options: [.reportProgress], range:)` and set `stop` once a per-name
  deadline (10 ms) passes; on this Mac that stops `^(a+)+$` on a 40-character name at the deadline. A timed-out
  match is "no match" and the rule gets a visible error in the preview; the plan also has a total regex budget
  (2 s). Pattern length <= 4,096 bytes. **Check:** `regexBacktrackingIsBounded`, `hazardRegexBacktrackingIsExponential`.
- **SR-G2** Glob: an iterative matcher with a single backtrack point for `*` (O(name x pattern)), no recursion.
  **Check:** `globBacktrackingIsBounded`.
- **SR-G3** Numbers: day counts and sizes use overflow-checked arithmetic (`multipliedReportingOverflow`; clamp, never
  trap). Summaries add sizes with `addingReportingOverflow` and saturate at `Int64.max`.
  **Check:** `extremeNumbersDoNotTrap`, `sparseFilesDoNotOverflowSummaries`.
- **SR-G4** Scanner and summaries: metadata only (`lstat`/`getattrlistbulk`/FTS with `FTS_PHYSICAL`), no recursion
  that grows with depth, a path that exceeds `PATH_MAX` is reported and skipped, never a crash.
  **Check:** `deepNestingDoesNotCrash`, `fifoInTreeIsNeverOpened`.
- **SR-G5** (added 2026-11-28, SEC-049) Previews: memory held for previews that were never applied is bounded
  whatever their number. A preview the app has replaced or closed is released, or the engine keeps only a small
  fixed amount per issued preview (a digest, not the item list). The preview on screen stays applicable (O9).
  What the engine keeps in place of the items is then the only authority for an apply, so it must be a
  cryptographic digest over an unambiguous encoding of every field apply acts on (never `hashValue`), per item, so
  that a subset of a preview stays applicable in issued order.
  **Check:** `AbandonedPreviewTests.previewsThatAreNeverAppliedDoNotPileUp` (24 abandoned previews add at most 16 MB),
  `PlanAuthorityFieldTests` (4 tests).

## H. Build and distribution
- **SR-H1** Release builds without `-enable-testing`. **Check:** `releaseBuildIsNotTestable`.
- **SR-H2** Sandboxed variant entitlements: exactly `com.apple.security.app-sandbox`, `com.apple.security.files.user-selected.read-write`,
  `com.apple.security.files.bookmarks.app-scope`. Hardened runtime on, no `get-task-allow`, no library-validation or
  DYLD exceptions. **Check:** `entitlementsAreMinimal`, `bundleScriptDeclaresNoRemoteSurface`.
