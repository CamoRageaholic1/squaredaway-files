# Arbor safety audit — Astra

## Current verdict

**NOT CLEARED. Phase 1 tests are written. Path-guard and package-summary defects are reproduced; the full engine audit is awaiting the implementation.**

At the 2026-11-27 23:23 source check, Opus's path, protection, item-metadata, ignore-list and error helpers had appeared; `FileSystemScanner.swift` followed at the next check. The live engine factory, planner, applier and undoer had not landed, and the status board had not announced the engine. The helpers and scanner are tested directly without enabling the live-engine gate. No implementation defect is claimed from a skipped test.

The suite uses Swift Testing and the team runner. `TestSupport.swift` is the only engine-construction gate. While `SafetyRuntime.engineAvailable` is false, all engine suites are explicitly skipped. There are no passing engine stubs. Change the gate to true and the factory to `try ArborEngine.live(supportDirectory: supportDirectory)` once Opus lands that factory (adjust `try` to the actual signature).

## Validation evidence

- First compile exposed a Swift Testing macro/key-path interaction in `allSatisfy(\.isBlocked)`; test closures now avoid that compiler issue.
- The local runner compiled the first 46 test declarations successfully: **1 API-only test executed and passed, 45 engine-dependent declarations skipped**. Parameterized cases are additional to declaration counts.
- Expanded API suite: 51 declarations compiled; 1 executed/passed, 50 skipped. After path helpers landed, the 55-declaration run compiled and **failed as intended: 4 passed, 1 failed, 50 skipped**. `canonicalFolderMatchesKernelThroughSymlinkDotDot` returned the fixture's `root` where POSIX `realpath` returned its `outside` directory.
- Final expanded source set contains **62 test declarations**. The targeted five-test path-helper run compiled and produced **3 passes, 2 failures (3 failed assertions)**: canonicalization disagrees with `realpath`, and both protected-drop/protected-destination checks incorrectly accept a symlink-plus-dot-dot spelling resolving into `/System`. The 50 live-engine declarations remain gated; these numbers must not be reported as engine passes.
- The targeted six-test scanner run compiled and produced **5 passes, 1 failure**. Symlinks, all four package-lookalike cases, unreadable placeholder metadata, metadata ignores and the 20,000-file/cancellation case passed. Sparse package allocation failed (AS-002). The large-tree test took 4.900 seconds including fixture creation, summary, cancellation and cleanup; this is not the summary-only timing.
- Across the observed API/path/scanner runs, 12 declarations executed: **9 passed and 3 failed**, with the 50 facade-dependent declarations still unexecuted. This is aggregate evidence from separate runs, not a claim that the final full suite passed. `run_bounded.py` syntax was checked; its process-group timeout behavior has not itself been exercised.
- Git staging was attempted only for `Tests/ArborCoreSafetyTests` and `docs/SAFETY_AUDIT.md`; it failed with `Unable to create .git/index.lock: Operation not permitted`. **All Astra work is left uncommitted for Friday**, per David's instruction. No escalation for Git was requested.
- Swift's module cache is outside the sandbox. The initial sandboxed compile failed with `Operation not permitted`; the approved outside-sandbox invocation compiled successfully.
- No engine sources, API signatures, build scripts, dependency manifests, or UI files were changed by Astra.

Run the entire suite with a hard process-group deadline (180 seconds, including compile):

```sh
python3 /Users/dosisek/Projects/arbor/Tests/ArborCoreSafetyTests/run_bounded.py
```

Or use the team runner directly (no overall timeout):

```sh
/Users/dosisek/Projects/arbor/scripts/test.sh /Users/dosisek/Projects/arbor/Tests/ArborCoreSafetyTests
```

Run outside a sandbox that denies the Swift compiler cache. The hard-deadline wrapper is recommended once the engine gate opens: a broken symlink traversal or cancellation implementation must not hang the reviewer. The catastrophic-regex case has its own five-second subprocess deadline. The crash case exits its child abruptly with `_exit(86)` immediately after the first completed-item callback.

## Confirmed findings

### AS-001 — High: lexical dot-dot normalization changes symlink path meaning before protection checks

**Reproduced against:** `Sources/ArborCore/Paths.swift:65` and `Paths.swift:17`; affected guard entry points at `Sources/ArborCore/ProtectedPaths.swift:41` and `ProtectedPaths.swift:47`.

**Failing tests:** `PathPrimitiveSafetyTests.canonicalFolderMatchesKernelThroughSymlinkDotDot` and `protectedGuardCannotCollapseDotDotBeforeFollowingAlias` (both observed failures). The first fixture creates `root/alias -> outside/inner`, then compares `Paths.canonicalFolder(root/alias/..)` to the operating system's `realpath` on the same raw spelling. Arbor returns `root`; the kernel returns `outside`. The second fixture's `/System/Library` alias plus `/..` returns false from both protection predicates.

**Cause:** `canonicalFolder` first calls `standardized`, which removes `..` lexically before resolving the preceding symlink. The guard entry points likewise discard this information before calling their canonical checks. Those checks therefore do not always describe the path the kernel would act upon, contrary to the helper's stated contract.

**Impact:** A path beneath an apparently granted directory can resolve elsewhere, including a protected tree. The additional `protectedGuardCannotCollapseDotDotBeforeFollowingAlias` probe uses a fixture link to `/System/Library` and asks whether `link/..` is protected; it performs no system write. End-to-end exploitability depends on whether mutation code uses the original or rewritten spelling, and is **not yet established** because apply has not landed. Rewriting every operation to the incorrect lexical path can instead target a different file from the one the user intended.

**Suggested fix for Opus:** Resolve existing path components in filesystem order before collapsing dot-dot, preserving the original spelling for canonical checks; reject ambiguous symlink-plus-dot-dot input if a trustworthy canonical destination cannot be derived. Check the canonical item and parent against grants/protection immediately before mutation, and ensure the checked identity/location matches the operation actually executed. Do not only fix `canonicalFolder`: callers currently pre-standardize too. Keep these tests failing until the implementation is fixed.

### AS-002 — Medium: package summaries count sparse holes as on-disk bytes and descend into packages

**Evidence:** `Sources/ArborCore/FileSystemScanner.swift:102` enters package directories without `FTS_SKIP`; `FileSystemScanner.swift:110` adds `st_size` for every enclosed regular file. Setting `packageDepth` suppresses item counts, but does not prevent traversal. This contradicts the no-descent contract (`API.swift:64`, contract invariant 6), and logical `st_size` is not allocated disk usage.

**Failing test:** `ScannerPrimitiveSafetyTests.packageSizeUsesAllocatedSpaceForSparsePayload`. A fixture package contains a sparse file with logical size 16,777,216 bytes and confirmed allocation below that size. The summary reports exactly 16,777,216 bytes, counting holes as allocated storage. All four package-lookalike listing cases pass: they appear as one package and cannot be expanded through `children(of:)`. That UI behavior does not establish that summarization avoids interior traversal.

**Impact:** Disk-usage numbers are misleading for sparse/compressed package payloads, and package-internal traversal can defeat the promised atomic scanning boundary and scale with arbitrarily large package contents. This finding does **not** establish file-content reads, download triggering, or data loss.

**Suggested fix / decision for Friday and Opus:** Preserve the no-descent promise in the walker using an atomic package-size source and `FTS_SKIP`, or explicitly resolve the contract's aggregate-size/no-enumeration tension before changing that promise. If interior metadata aggregation is approved, use allocated-size semantics for package disk usage and keep symlink, placeholder, cancellation and error behavior explicit. Do not silently redefine on-disk size as logical file length.

## Ranked review risks — not confirmed engine findings

### P0 review priority: path-only previews and logs cannot identify replacement files by themselves

**Evidence:** `Sources/ArborCore/API.swift:121` (`PlanItem` contains paths, with public construction); `API.swift:160` (`Plan.roots` is caller-provided); `API.swift:187` (`OperationEntry` persists paths without original file identity).

**Risk to inspect:** If apply treats the preview's root list as authority, a manually constructed plan can invent access. If apply/undo identify files solely by path, a user moving a file and replacing it at the same path can cause an unrelated file to move or be trashed. Merely rechecking existence does not detect this.

**Regression probes:** `manualPlanCannotInventGrantedRoot`, `stalePreviewMustNotMoveReplacementSource`, `undoMustNotMoveReplacementAtOldDestination`, `stalePreviewCannotEscapeThroughReplacedParent`, `danglingDestinationSymlinkIsNotOverwritten`.

**Suggested implementation review/fix:** Resolve grants from the root-access component, validate each operation at apply time, retain source identity/provenance from preview through apply and durable identity through undo, and fail closed when identity changed. Verify destination parent identity and no-follow behavior; do not infer safety from string-prefix checks. Internal persisted metadata can supply identity without necessarily changing the public API. If a signature change is necessary, request it through Friday.

**Partial implementation evidence:** `Paths.swift:94` now provides device/inode identity from `lstat`; its use across preview, mutation and persisted undo is still unreviewed. `Paths.swift:43` applies case-insensitive comparison universally: review grant containment separately on case-sensitive volumes, where differently cased sibling directories are distinct.

### P0 review priority: crash windows need durable intent and reconciliation

**Evidence:** `API.swift:188` has only done/skipped/failed/undone outcomes; `API.swift:223` requires intent before mutation. The API exposes no filesystem fault-injection seam.

**Risk to inspect:** A mutation may succeed before its completed entry is durable. A case-only rename may stop at its temporary name. A Trash move may finish before its recovery location is recorded. A final-only run write loses all earlier work on process death.

**Regression probes:** `killedRunCanBeRecoveredAfterRelaunch`, `unwritableLogPreventsEveryMutation`, `undoSurvivesRelaunch`, `undoRunsInReverseOrder`, `partialFailureDoesNotStopRemainingItems`.

**Suggested implementation review/fix:** Persist all intents before mutation; persist per-step completion; include recoverable temporary locations and durable identity; reconcile unfinished entries on launch. Fail closed on log-write errors. Review atomic replacement, flush/durability, and recovery ordering, not just whether a JSON file eventually exists.

**Limit:** The crash test kills at a public progress boundary. It does not prove log ordering before the first syscall, power-loss durability, or recovery between the two syscalls of a case-only rename. Source inspection and injected failures are still required.

### P1 review priority: regex input can monopolize a worker

**Evidence:** `API.swift:74` accepts arbitrary regex strings; `API.swift:254` imports rule sets. Neither signature guarantees a validation budget.

**Regression probes:** `catastrophicRegexImportAndPlanningMustFinishPromptly` imports `^(a+)+$` then plans against an 80-character near-match in a killable child; `hugeRegexImportIsRejectedOrPlanningIsBounded` uses a one-million-character regex; malformed/deep JSON and traversal imports have separate tests.

**Suggested implementation review/fix:** Bound import bytes, rule and condition counts, pattern/template length, and matching work. Reject unsupported hazardous constructs or use a bounded matcher. A timeout on an async consumer does not necessarily interrupt a synchronous regex engine.

### P2 contract clarification: cross-volume comments conflict with the safety promise

**Evidence:** `API.swift:139` describes `.crossVolume` as “copy-then-delete”; `docs/CONTRACT.md` invariant 4 requires copy, verify, then **Trash** the source. The spec also uses delete terminology.

**Suggested fix:** Friday should align API/spec comments with the stricter contract. Audit implementation for source preservation on copy or verification failure. A blocked cross-volume operation is safer than an unverified copy/removal path, but must be reported as an unsupported product requirement rather than a passing supported move.

## Coverage and remaining evidence

| Requirement | Automated probes | Remaining evidence |
| --- | --- | --- |
| Planner never writes | Full fixture byte/link/mode/mtime/empty-directory snapshot across two plans; normalized plan equality | Snapshot excludes xattrs, access times and writes outside fixture; inspect source for writes |
| Never overwrite | Existing destination, stale preview, two-to-one mapping, dangling link, Unicode collision | Concurrent replacement during final syscall needs race/fault injection |
| Case-only rename | Exact resulting directory entry spelling, bytes intact, undo, no residual temporary entry | Prove two-step implementation and recovery between steps |
| Packages | Four lookalike listing/summary cases pass directly; sparse allocation probe fails (AS-002); live whole-package move test gated | Source review confirms interior enumeration; resolve aggregate allocated size without enumeration |
| Symlinks | Root loop, folder target, direct children request, moving link only, swapped destination parent | Direct summary on symlink and adversarial concurrent link swaps still need review |
| Protected paths | Preview all nine protected destinations; reject protected source-root grants | Apply-time protected source/destination guards require source review; tests intentionally never mutate real protected paths |
| Trash only | Actual returned Trash path, bytes recoverable, undo | Inspect every engine mutation/removal call; rule-store deletion is distinct from user-file deletion |
| Undo | Reverse chain, partial failure, reoccupied original path, user-moved file, replacement at destination, double undo, relaunch, pre-existing tag | Concurrent undo/apply and corrupted/tampered logs need review |
| Intent/crash | Abrupt child exit after first completion; all intents reload; undo prefix; unusable log path prevents mutation | First-mutation ordering, crash during rename/Trash, fsync/power-loss guarantees |
| Rules | First match, disabled, any/all, invalid/anchored regex, case-insensitive glob, inclusive size bounds, age on either side, tags | Exact age equality needs controllable clock; locale/timezone and every date/sequence/parent expansion need specification |
| Names/templates | Slash/dot/traversal rejection, hidden/colon/trailing-space/emoji/NFC/NFD names, 255/256-byte ASCII bounds, undo | Multibyte name-limit semantics differ by filesystem; test on additional filesystems |
| iCloud | Fake unreadable `.icloud` stub recognized and blocked | No content read/network download needs syscall instrumentation or real cloud fixture |
| Metadata | Raw Finder-tag and custom xattr equality through move and undo; existing-tag undo | Comments/resource forks/ACLs and addTag crash recovery need review |
| Large tree/cancellation | Direct scanner and gated facade tests: 20,000 files, 30-second summary budget, two-second consumer cancellation | Source has physical FTS traversal, producer cancellation checks and onTermination cancellation; measure producer termination if stronger guarantees are required; timing bounds are smoke thresholds |
| Hostile import | Malformed/deep JSON, traversal template, huge regex, killable catastrophic regex | Additional rule/condition-count limits and import atomicity |
| Offline/dependencies | File-content canary must not appear in support/log files; current helper source search found no networking calls, and `Package.swift` declares no external dependencies | Repeat source scan when remaining implementation lands; dynamic offline/network validation |
| Cross-volume | No automated fixture yet | Requires two disposable volumes and injected copy/verify/Trash failures; not simulated by two folders on one volume |

All ordinary fixtures live under unique `ArborSafety-*` temporary directories. Cleanup deletes only that fixture tree, not user data. The Trash test sends only its unique fixture file to Trash and restores it. A failed Trash undo may leave that uniquely named test artifact in Trash; no broad Trash cleanup is attempted.

## Handoff to Friday / Opus

1. Announce the engine landing in `docs/STATUS.md`; enable the single helper and run the bounded suite.
2. Replace the review risks above with confirmed implementation findings and exact file/line evidence, ranked by actual severity.
3. Audit every filesystem mutation, no-overwrite race, grant/protected-path check, journal boundary, recursive traversal, regex call, network reference and dependency declaration.
4. Resolve the explicit coverage gaps before claiming all ten safety invariants are cleared.
