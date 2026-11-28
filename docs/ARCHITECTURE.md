# Architecture

The app the user sees is SquaredAway Files. The Swift modules are `SquaredAwayCore` and `SquaredAwayFiles`. The built executable is `.build/local/SquaredAwayFiles`. This note was read from the source on 2026-11-28, after the rename in `eb01a07`. It is not a test report.

`Package.swift` builds two products and no third-party dependencies. `SquaredAwayCore` is the engine library. `SquaredAwayFiles` is the SwiftUI app and depends only on `SquaredAwayCore`. The engine files import Foundation, Darwin, or the system SQLite library. None of them import SwiftUI. The language mode on both targets is Swift 5. The platform is macOS 14.

A release build always uses `SquaredAwayEngine.live(supportDirectory:)`. A DEBUG build does the same unless `SQUAREDAWAY_MOCK=1`, which builds the in-memory mock. `SQUAREDAWAY_SUPPORT_DIR` is a DEBUG-only override of the support folder. Neither switch exists in a release build. See `EngineFactory` in `Sources/SquaredAwayFiles/AppInfo.swift`.

## What each part owns

`Sources/SquaredAwayCore/API.swift` is the public contract: the tree, the rule types, the plan, apply and undo, bookmarks, and the `SquaredAwayEngine` facade. Changing a signature there is a contract change.

| File | Owns |
|---|---|
| `SquaredAwayEngine.swift` | Wires the live engine: scanner, planner, applier, undoer, bookmarks, and the rule-set store, all under the support directory the app passes in. Creating it turns off dataless iCloud materialization for the process. |
| `FileSystemScanner.swift` | One level of children at a time. Does not follow symlinks, does not enter packages, does not read file contents. Folder summaries walk with `fts` in physical mode. |
| `ItemInfo.swift` | One item's metadata from `lstat`. Size is set only for a regular file that is not an iCloud stub. |
| `IgnoreList.swift` | Names left out of the tree and out of plans: `.DS_Store`, `._` files, Time Machine names, and the backup-snapshot pattern. |
| `RuleSetStore.swift` | Saved rule sets as `rulesets/<lowercase uuid>.json`. Import and export use the versioned envelope. Import assigns new ids. Export does not replace a file. |
| `RuleValidator.swift` | The shared limits and the matchers. A rule that fails here is not saved and is not planned. |
| `Template.swift` | Move and rename tokens. |
| `Glob.swift` | `nameGlob`, case-insensitive, with `*`, `?`, bracket sets, and backslash escapes. |
| `RulePlanner.swift` | The dry run. Reads top-level items, writes nothing, and registers the preview. Apply accepts only a preview this engine issued, once. |
| `SafetyGate.swift` | Whether one step may run. The planner uses it for the preview. Apply and undo build a new one from the current grants before each step. A plan's own root list does not grant access. |
| `ProtectedPaths.swift` | Places that cannot be a source or a destination. Three lists: whole trees, folders that cannot themselves be moved, and places nothing may be dropped into. |
| `Paths.swift` | Path spelling, canonical form, and identity. Safety comparisons go through here. |
| `PlanApplier.swift` | Apply. Logs the intent before the first change, re-checks each step, and cancels between items. |
| `FileOps.swift` | The only engine code that changes the disk. Renames use `RENAME_EXCL`. Removal is the Trash. Missing destination folders are created here, inside a grant. |
| `OperationLog.swift` | The journal: `Journal/operations.sqlite`, system SQLite, WAL. Paths plus identity, operation, and recovery metadata. Not file contents. |
| `OperationUndoer.swift` | Undo of a stored run, in reverse order, under the same one-run lease. It re-checks the recorded identity and does not overwrite. |
| `Recovery.swift` | A step that was started and never recorded as finished. What it cannot prove becomes `needsRecovery`, which undo does not act on. |
| `MutationLease.swift` | One apply or undo at a time for a support directory, including across processes, with an exclusive lock in the journal folder. |
| `RootAccess.swift` | Security-scoped bookmarks in `roots.plist`. The path stored there is for display. The bookmark is the permit. |
| `TagStore.swift` | Finder tags as an extended attribute, without following symlinks. |
| `ProcessPolicy.swift` | Process-wide: dataless iCloud files are not materialized. Apply and undo refuse if that could not be set. |
| `SQLiteDatabase.swift` | Bound parameters only. No SQL built by splicing values. |
| `SquaredAwayError.swift` | Errors that stop a call. A problem with one item does not throw. It becomes an issue on that item or a skipped log entry. |

The app target:

| File | Owns |
|---|---|
| `SquaredAwayFilesApp.swift` | The SwiftUI scene and commands. |
| `AppInfo.swift` | The user-facing name, bundle id, support folder, and `EngineFactory`. |
| `Model/AppModel.swift` | Holds the engine. Preview, apply, undo, and manual rename, move, and Trash all go through the engine's planner. |
| `Model/RuleDrafts.swift` | The rule editor's draft and its validation strings. |
| `Model/Formatting.swift` | Labels for preview rows and outcomes. |
| `Views/` | The window, sidebar, preview sheet, rule editor, settings, inspector, and undo sheet. |
| `Tree/` | The outline. A drop it allows is handed to `AppModel.requestMove`, which asks the engine for a manual plan. The outline also refuses a drop onto the current parent, onto itself, or into its own descendant before the engine sees it. That last check uses `hasPrefix`. |
| `Debug/DemoDriver.swift` | DEBUG only, and only when `SQUAREDAWAY_DEMO` is set. It can move files in its own snapshot directory. It is not in a release build. |
| `Mocks/` | DEBUG only. An in-memory engine for UI work. |

`AppModel.presentManual` calls `engine.planner.plan(manual:roots:)` for a direct rename, an accepted drop, and Trash. The comment on that function says the app keeps no safety policy of its own for those operations. The outline's drop filter runs first and can refuse a drag without asking the engine. `FileManager` in the app target is used to test whether a path exists, to find the support directory, and inside the DEBUG demo driver and the mock. The inspector can show a Quick Look of a downloaded file when the user asks. That is not a rule, and the engine still does not read file contents to decide a match.

## One change, from rule to undo

1. The user writes a rule. The editor's draft is not the stored file. Save and import both go through `RuleSetStore`, which validates the whole set and rejects it whole if it fails. The file on disk is the envelope `{"formatVersion": 1, "ruleSet": ...}`.

2. Preview calls `RulePlanner.plan`. It validates again, keeps only enabled rules, and lists the direct children of each root. Subfolders are not searched. The first enabled rule that matches wins. The template is expanded. `SafetyGate` fills issues from the current grants. Items that would collide are marked. The planner writes nothing. It registers the plan.

3. Apply accepts that plan only from the same engine, and only once. It takes the mutation lease. It writes the run to the journal before the first change. Before each step it builds a new `SafetyGate` from the grants at that moment and re-checks the source. `FileOps` does the rename, the copy-verify-then-trash for a cross-volume move, the tag write, or the Trash. A missing folder on the way is created only inside a grant, and the journal records it.

4. Undo loads the stored run, not a list the app assembled, and reverses it. Each entry is matched to the identity recorded when it ran. An occupied destination is left alone. A second apply or undo while one is running gets `SquaredAwayError.busy`.

## Where the safety checks sit

- Protected places and grants: `ProtectedPaths` and `SafetyGate`, asked by the planner and again by apply and undo.
- No overwrite: `renameatx_np` with `RENAME_EXCL` in `FileOps`.
- Symlinks are not followed: scanner, tag store, and the directory opens in `FileOps`.
- iCloud placeholders are not read by the engine, and the process policy asks the kernel not to materialize them.
- Packages are one item. The scanner does not enter them.
- The journal is written before the first change. `Recovery` covers a step that died in the middle.

`docs/SECURITY_REVIEW.md`, rewritten against engine `dcc0962`, marks SEC-044 and SEC-040 fixed at `2377c23` and retested. This note does not repeat that retest. Commit `2377c23`, read here, splits paths on the `/` byte in `Paths.components`, `parent`, and `lastComponent`, and compares "inside" on bytes in `Paths.isInside`. `Template.swift` refuses a rename whose UTF-8 contains that byte. The same review's opening, as of 09:45, says nothing is open in that review, and the review says to read that as nothing found yet. SEC-053 (High) and SEC-052 (Medium) were both found after three full greens, and both are fixed and retested. SEC-053 is fixed in `38bda54` and retested in `cad27dd`: a forged interrupted entry trashes nothing, outside or inside the added folders. A leftover stays unless it is this app's own unfinished copy, and the step says so. Mythos reports the security suite on the committed choke-point engine `1850f30` at 138 tests in 31 suites, all passing, with no known issue. This note did not run it. The safety audit header at 09:55 says no Medium or higher is open. That header lists, all Low, the remainder of AS-030, the AS-026 follow-up, AS-036, AS-037, and AS-035 (suspected only). Fable has since verified AS-036 and AS-037 fixed in `329cbd3` on the choke point `e90f3e5`: the copy folder stays when its folder is removed, and the look-alike at the old path is left alone. Fable later repeated that run on a quiet tree at `1850f30` (`76f229a`). That run replaces the caveat. It verified the AS-026 follow-up, confirmed AS-036 and AS-037 again, and left one known issue in the suite: the remainder of AS-030, still Low. On that run the acceptance read said the class was not closed. Five items were open then: a cross-volume copy could continue after the added folders change; cleanup could still remove a file someone else put in the copy folder, including after a successful publish and in recovery; an empty-folder check could be decided too early; a refused case-only rename could leave a file under a hidden temporary name, and in undo that name might not be journaled; a copy folder the engine could not remove might go unnamed. Ordinary rename, Move to Trash, and folder creation passed that read. Nothing in those five deletes a file. Fable-review later posted the class closed at `6b0791a`, with nothing open in that read. That read was of the source and ran nothing. Fable's safety suite on that commit was 159 tests in 29 suites, passing, with no known issue. Mythos's security suite on that commit was 144 tests in 31 suites, passing, with no known issue, and Mythos reports SEC-054 fixed and retested there: a killed folder copy no longer leaves a hidden copy folder. This note did not run them. The 09:55 audit header is behind that run. AS-035 stays suspected only, with no test. At that hour the same class, acting on a path that was checked a moment earlier, was not closed. Fable-review later posted it closed at `6b0791a`. The chief ordered one choke point for every action on a user file. That change is committed in `e90f3e5` (`Sources/SquaredAwayCore/UserFiles.swift`). Opus reports it is the only way the engine changes a user file: Move to Trash, a rename that does not replace, and creating a folder. Each action reads the added folders at that moment and re-proves the folder handles and the volume and inode before it acts. If it cannot prove them, it changes nothing. The journal records the copy's volume and inode (schema 3), and the version is read inside the migration transaction. A plain journal read with no added folders acts on nothing. Astra read `e90f3e5` and said the class was not closed. Fable-review later posted it closed at `6b0791a`. This note does not repeat those cases. Opus reports core 129 of 129 and security 138 passing with 2 known issues. Fable then verified AS-036 and AS-037 in `329cbd3`: the safety suite was 148 tests in 27 suites, passing, with 4 known issues, all Low. The copy folder stays when its folder is removed, and the look-alike at the old path is left alone. Fable later repeated that run on a quiet tree at `1850f30` (`76f229a`), and that run replaces the caveat. The suite was 149 tests in 28 suites, passing, with 1 known issue: the remainder of AS-030, still Low. The same run verified the AS-026 follow-up. Mythos's tripwire (`8683522`) follows the choke point as built: raw calls only in `UserFiles.swift` or on four reviewed primitive lines, and those primitives are called only from there. The wrapper is off. This document did not run it. Sonnet reports the app-model probes were 17 of 17, and the sandboxed Move to Trash apply and undo passed, on a scratch copy of `329cbd3`. Sonnet later reports an app check on a scratch copy of committed `6b0791a` (tree `20e536e`; Sources byte-identical to that commit): probes 17 of 17, and the sandboxed apply and undo passed. This document did not run that. `4af37b7` was the earlier mover re-proof, not this choke point. Mythos reports sanitizers on `4af37b7` found no reports. On the committed engine `1850f30`, Mythos reports both sanitizers at 138 tests with no reports. The address-sanitizer job was cut off by the restart and rerun. No sanitizer result for `6b0791a` is posted. This document did not run them. The fourth full check started at `6235db5` (engine `6b0791a`) and has not posted a result. The findings named below that are marked fixed stay marked fixed. The review marks SEC-050 fixed at `76c2a8d` and retested (`3dfe605`). SEC-051 is marked fixed at `64e523c` and `d6c82aa` and retested (`fe033d5`). A locked item is skipped with "[name] is locked, so it cannot be changed right now." A folder that cannot be written is skipped with "The folder [path] is read-only, so it cannot be changed right now." The review marks that retest in `fe033d5`. For a restore out of the Trash, `d6c82aa` does not ask the Trash folder whether it may be changed. It still checks whether the item itself is locked. The undo preview is a check at one moment, not a guarantee (`d368cc6`). A refusal the engine cannot see in advance is a limit of the check, not a new finding, as long as undo skips the step and says why. This note did not retest that. Those named fixes include SEC-048 (`99873c7`, retested on engine `694889c`, 116 tests in 25 suites), SEC-046 (`711c28f`), SEC-041 (`4eb7b42`), and SEC-045 (`9cb5950`: 90 days and at least the newest 200 finished runs, never an unfinished or needs-recovery run). The status table marks SEC-047 fixed at `5cac8ca` by reading. This note did not repeat those tests. The app's typed-rename check still searches for the `/` character, in `AppModel.requestRename` and in the rule editor. The review assigns that check to the app pane and says it is not yet verified. The outline still refuses a drop into a descendant with a character prefix, in `TreeController`. This pass did not retest those app checks.

## What the app may not do

The app may display the tree, edit drafts, and call the engine. It may not apply a plan the engine did not issue, and it may not move or delete by a path of its own in a release build. A hand-built plan cannot grant itself a folder: grants come from `RootAccess`. The mock engine is not part of a release build.
