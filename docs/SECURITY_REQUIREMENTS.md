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
Read with section I (added 2026-11-28). Where a line below names a path-taking call or an `.arbor-` name, the engine
now does the same thing through a folder handle and one name inside the choke point, under `.squaredaway-` names;
the property each line asks for is unchanged, and section I says what was added on top.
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
- **SR-C6** No deletion or truncation API in SquaredAwayCore except on the app's own support files (SR-F4). Each such
  line is listed in the test with its exact text and count; a marker comment no longer excuses a line, and no file
  is exempt (changed 2026-11-28). **Check:** `engineHasNoDeletionOrTruncation`.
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

## I. The choke point, recovery and volumes (added 2026-11-28)
Why this section exists: on 2026-11-28 one class of fault was found more than twenty times by five readers, in the
mover, undo, recovery and the recovery sheet: the engine proved something about an item and then acted on a NAME,
or acted on an identity it had read back by name after its own act, or on one a caller or the journal handed it
unproved. The lines below are what closed it at `2b5b775`. Checks named without a suite are in
`Tests/SquaredAwaySecurityTests/`; "safety suite" is the data-integrity lead's `Tests/SquaredAwayCoreSafetyTests/`.
- **SR-I1 One place changes user files.** Every rename, move, copy, creation and Trash of a user item happens in
  `UserFiles` (`trash`, `rename`, `renameThroughTemporary`, `copy`, `makeFile`, `makeFolder`). The raw calls sit on
  listed lines there and in `FileOps`' private helpers, and nowhere else, also not module-qualified, quoted or passed
  as a value. **Check:** `userFilesAreChangedOnlyInTheChokePoint`, `noCallIsDisguised`, `engineUsesNoReplacePrimitives`.
- **SR-I2 What the choke point proves, each time, itself.** The place is a folder handle plus ONE name; the item
  there is the expected one by volume AND inode; it is inside the folders added at that moment (asked after the
  action's last suspension point, nothing carried across one) and not protected. An identity the engine records
  for something it made comes from the descriptor of the call that made it, never from a later look at the name.
  **Check:** safety suite (`MoverAuthorityTests` and the seam tests); `CopyProofTests` (core).
- **SR-I3 Every caller of the choke point is read.** Where the `expected` identity of each of the fourteen calls
  comes from was read; a new or changed caller fails the suite until someone has read it.
  **Check:** `everyCallIntoTheChokePointIsReviewed`.
- **SR-I4 An engine-made folder goes to the Trash only with its contents accounted for.** The caller names a rule
  (`nothingBut`, `atMost`, `atMostCopyOf`); the wide ones are built on four listed lines. Which proof applies is
  decided inside the Trash action from what the child IS on its own descriptor: a regular file passes on its
  journaled identity; a folder only if proved empty without attributes, or proved equal to the step's original
  all the way down; a link only if proved equal; anything else never. A listing or attribute read that fails is
  never taken as "empty". Otherwise the folder is left and the step says where. The claim is "losing this loses
  nothing the original does not still hold", not "the engine made this".
  **Check:** `cleanupRulesAreBuiltOnlyWhereReviewed`, `theCleanupProofIsDecidedOnTheChildsOwnDescriptor`,
  `forgedInterruptedEntryCannotGetAnOutsideFolderTrashedAtLaunch`, `killMidFolderCopyKeepsTheOriginalAndTheStepNamesWhatIsLeft`.
- **SR-I5 Recovery trusts the journal for nothing it can check.** A leftover copy folder is removed only if it is
  inside the added folders now, carries the engine's name for that run and step in the destination's own folder,
  and has the volume and inode journaled before any byte was copied; then SR-I4. A copy is adopted as a result
  only with its true volume, its inode and the "copy was checked" mark; a record from an earlier journal version
  proves no copy. The kind of the original is journaled, read back as one of three words or nothing, and a record
  without one gets the strict rule. A plain read without grants touches no file.
  **Check:** `forgedInterruptedEntryCannotGetAnOutsideFolderTrashedAtLaunch` (started and failed steps, with controls
  that must succeed), `forgedCopyVolumeDoesNotGetAnotherItemAdopted`, `journalsOfEarlierVersionsAreUpgradedAndProveNoCopy`.
  Known reach of a journal forger, by design and held by the first test: an engine-named folder for that run and
  step, in place, that is empty or holds exactly one regular file whose volume and inode the forger wrote, goes to
  the Trash.
- **SR-I6 The recovery sheet looks only inside the added folders.** A place outside them is not looked at, not
  offered and not recorded, and the sheet says so; the folders are asked again for each step of a batch.
  **Check:** `forgedUncertainEntryCannotUseCheckAgainToPullAnOutsideFileIn`,
  `recoverySheetDoesNotPromiseUndoIntoAFolderThatIsNoLongerAdded`, `checkAgainDoesNotRecordAPlaceWhoseFolderWasRemovedDuringTheBatch`.
- **SR-I7 No open can wait, and none writes unseen.** Every `open` and `openat` in the engine carries `O_NONBLOCK`,
  `O_DIRECTORY`, or `O_CREAT` with `O_EXCL` on its own line, or is a listed line whose flag variable carries
  `O_NONBLOCK`; the type is checked on the descriptor before any read. Opens for writing are listed lines.
  A link is read through `O_SYMLINK` and its target compared as bytes. Extends SR-C7.
  **Check:** `noOpenInTheEngineCanWaitOnAPipe`, `filesAreOpenedForWritingOnlyOnReviewedLines`, `folderHoldingAPipeMovedToAnotherVolumeComesBack`.
- **SR-I8 A volume the engine cannot check is refused whole.** The volume is ASKED (`ATTR_VOL_CAPABILITIES`): it
  must say yes, validly, to identities that last (`VOL_CAP_FMT_PERSISTENTOBJECTIDS`) and to a rename that refuses to
  replace (`VOL_CAP_INT_RENAME_EXCL`). No answer, an invalid answer, or a failed question is a refusal. Asked for
  every step that touches the volume, in the preview, at apply and in undo, before anything is made or changed.
  In v1 this refuses exFAT and FAT disks and network shares. **Check:** `theVolumeIsAskedWhereReviewedAndTheAnswerFailsClosed`;
  safety suite `ForeignVolumeTests` (exFAT and FAT images). Not tested by anyone: a network share; a volume that
  answers yes untruthfully (see the threat model).
  **NOT MET at `2b5b775`** (the second vendor's source read, 18:56, after this section was written): the question
  is asked in the gate and in the mover only. Undo of a tag, recovery's removal of a leftover copy folder, and
  undo's removal of a copy and of a folder it created go to the choke point or the tag store without asking, so a
  step stored earlier can still change something on a volume the rule refuses. The check named above lists where
  the question IS asked; it cannot show where it is missing, and "every step" was written here on the engine
  lead's word without walking the callers. The requirement stands and is sharpened: the question belongs at the
  mutation boundary itself (each choke point action and the tag write), where no caller can leave it out.
  **Check, as a known issue until fixed:** `recoveryChangesNothingOnAVolumeItCannotCheck`.
  **MET since `85fd7ee`** (20:10): both proofs of the choke point (`prove`, `proveTarget`), the copy's folder check
  and `TagStore.openItem` ask the volume themselves, after the last suspension point, on a held folder; undo's
  preview asks too. **Check:** `everyChangeAsksTheVolumeAtTheChangeItself` (starts from the list of changes: each
  choke point action and both tag writes must reach the question, and a function the list does not know fails);
  `recoveryChangesNothingOnAVolumeItCannotCheck` (passes: the folder stays and the step names it); safety suite
  `RefusalHonestyTests`, `ForeignVolumeTests` (the stored tag step).
- **SR-I11 An identity that is written down must survive the disk being unplugged** (added 18:56, from AS-051,
  AS-052 / SEC-057 and the second vendor's read). A volume NUMBER is handed out per mount and reused; inodes
  repeat on disks prepared alike. Every journaled identity (original, result, copy, temporary folder, created
  folder) MUST be qualified by something that names the volume itself (its UUID), and every consumer in undo and
  recovery MUST require it, or refuse and say where the item may be. **NOT MET at `2b5b775`.**
  **Check, as a known issue until fixed:** `undoAfterAnotherDiskCameUpInTheSamePlaceLeavesItsFileAlone` (run
  alone; it counts only when its note says the numbers collided); safety suite `RemountedVolumeTests`, `SwappedDiskTests`.
  **MET since `85fd7ee`** (20:10): `FileIdentity` and `FileSnapshot` carry the volume's UUID, read in one observation
  with the inode through a held folder and never by opening the item; `isSameItem` is the one place that decides,
  and an identity without a UUID matches nothing; the journal has `original_volume`, `temp_volume`, `copy_volume`
  and `created_folders.volume`, and a record without them proves nothing and says so; a volume that reports no UUID
  is refused; undo puts an item back only onto the disk it came from, and a copy counts as gone only on its own disk.
  **Check:** the tests above without wrappers, plus `volumeNumbersAndInodesAreComparedOnlyWhereReviewed` (every direct
  comparison of a volume number or inode left in the engine is a listed line with its reason: twelve, none of which
  decides whether an item is the recorded one). Named limits, not met by anything: a block-level clone of a disk
  shares its UUID and inodes; a journal forger who knows the disk writes the true UUID as easily as the true numbers
  (SR-I5 is what holds there, and the forged-journal tests now write it).
- **SR-I9 A preview opens no item.** The volume question goes through the folder an item is in, never the item, and
  the helper opens only folders and otherwise asks by path without following. Extends SR-A1 and SR-C7.
  **Check:** `theVolumeIsAskedWhereReviewedAndTheAnswerFailsClosed` (source), safety suite
  `aPreviewDoesNotOpenTheItemItPlans` (a waiting writer on a pipe is not released). Not tested: a real iCloud placeholder.
  By reading only: the policy of SR-A1 is set when the engine is created (`ProcessPolicy`), so an open in this
  process should fail on a placeholder instead of fetching it; apply, undo and the recovery sheet refuse to run if
  the policy could not be set, a preview does not ask. Since `2b5b775` a preview opens no item either way.
- **SR-I10 Test seams stay test seams.** The four hooks in the choke point are the only ones, are never assigned
  under `Sources/`, and a new hook of that shape fails the suite. Open note T2: they are unsynchronized globals in
  a test binary that runs suites in parallel. **Check:** `theTestSeamsInTheChokePointAreNeverSetByShippedCode`.
  Since `95e9f3d` there is a fifth, outside the choke point: `FileOps.lookSeam`, declared once and called once in
  `FileOps.look`, never assigned under `Sources/` (same check, which now also tests itself against a line that
  sets it). It weighs more than the four: it RETURNS an answer in the kernel's place (an errno, or "no UUID"), so
  code that set it could tell undo and recovery that a copy is gone. T2 applies to it as well.
- **SR-I13 A copy is gone only when the disk says so** (added 2026-11-29, from the second vendor's C1, the audit's
  AS-055, fixed in `95e9f3d`). Before undo or recovery treats the copy of a cross-volume step as no longer there,
  ONE look must answer: ENOENT for its name, through a folder held open on the copy's own volume (by its UUID),
  with the recorded path still leading to that same folder. A different item proved at the place is not the copy
  and is left alone. Everything else (any other error, a folder that cannot be opened, a disk without a UUID,
  another disk mounted there, a path that changed during the look) is UNKNOWN, and unknown never ends as "undone"
  or "skipped": the step stays to be undone or uncertain, and its message names the copy's path and the reason.
  The look opens folders only, never the item (SR-I9), and follows no link.
  **Sharpened at `52dc132` (C2, the audit's AS-057, the second vendor's read of 04:59):** the same proof is
  required for EVERY definite answer, not only "absent". "Present" (the copy, or another item at its name) also
  counts only when the recorded path, opened again, still leads to the folder the answer came from; a "different
  item" answer ends in the same "gone" as "absent" and so needs the same proof. The general rule this stands for:
  two answers that lead to the same act need the same proof. Named limit: a swap after the confirmation.
  **Check (neither is mine):** core suite `CopyLookTests` (the engine lead's: every outcome of the look, some by
  the seam) and safety suite `UnreadableCopyTests` (the data-integrity lead's: 15 cases over a folder that cannot
  be searched, one that cannot be opened, another disk mounted over the copy, with controls, without the seam);
  in this suite the two source fences that hold its shape: the one direct comparison in `look` is a listed line
  (`volumeNumbersAndInodesAreComparedOnlyWhereReviewed`) and its seam is never set (SR-I10). Not tested by anyone:
  an I/O error from a failing disk (only injected), a network volume.
- **SR-I12 A copy that is stopped leaves nothing hidden, with one accepted limit for v1** (added 2026-11-29, the
  chief's decision of 2026-11-28 23:50, option (b)). After the app dies in the middle of a move to another volume,
  the next launch settles the step, the original is intact, nothing partial carries the final name, and the
  engine's own copy folder, once its identity was journaled, is in the destination volume's Trash with whatever
  it held. THE LIMIT: stopped after
  the copy folder (or the empty copy file inside it) was made and before that identity reached the journal,
  recovery cannot prove the folder is its own (SR-I5), so it leaves it and names it in the step's message. What may
  be left is exactly that: the engine-named copy folder, holding nothing or one empty file (for a folder: its one
  empty top folder), never a copied byte. It is hidden, empty, and stays until someone removes it by hand; nothing
  is lost. Closing it is post-v1 (`docs/BACKLOG.md` P1 for the folder, P2 for the file case), and the owner's
  acceptance of the limit is listed in `docs/OWNER_DECISIONS.md`.
  **Check:** `killMidCrossVolumeCopyKeepsTheOriginalAndNoPartialName` and
  `killMidFolderCopyKeepsTheOriginalAndTheStepNamesWhatIsLeft` (random kills; any other leftover fails);
  `aStopBeforeAnIdentityIsJournaledLeavesOnlyWhatTheKillTestAllows` (both stops without timing: the leftover the
  engine really leaves passes the rule, seven near-misses do not; it fails if a later engine stops leaving the
  folder, and the allowance then goes); safety suite `RefusalHonestyTests` (`aStopBefore…LeavesItNamed`, twice).
  Not hit by any random kill of mine so far on `85fd7ee` (0 of 162 killed file copies, 0 of 28 killed folder
  copies, idle machine); seen once by the engine lead in a loaded run, cause not proven.
- **What a pinned line does and does not say.** Several checks above list source lines by exact text and count.
  That shows a line is where it was read and has not been copied; it does not show the line is reached (X1 was a
  listed line whose condition could never be true). Each such fence needs a behaviour test beside it, and has one
  where the list above names two checks.
