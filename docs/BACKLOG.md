# Backlog: nobody sits idle

Owner's standing order (2026-11-27): every pane stays busy until this ships. Maintained by the chief.

## The rule
1. When you finish an item: one line in `docs/STATUS.md`, then start the next item in your queue. Do not stop and wait.
2. Findings routed to you in `docs/STATUS.md` (Critical and High first) jump the queue.
3. Queue empty or blocked on someone else? Take a POOL item that fits your lane, or peer-review the newest commits from another pane (`git log`) and write what you find where findings go. Say what you picked in `docs/STATUS.md`.
4. Blocked on a decision only the chief or the owner can make? Write it in `docs/STATUS.md` starting with `BLOCKED:` and move to your next item meanwhile.
5. Ownership still holds (`docs/CONTRACT.md`). Peer review means reading and reporting, not editing someone else's files. Pairing means one pane owns the file and the other reviews each commit.

## Contract changes approved 2026-11-27 (read `Sources/SquaredAwayCore/API.swift` and the answers in `docs/CHANGES.md`)
`FileSnapshot`; `PlanItem.expectedSource`; issues `sourceChanged` and `invalidPlan`; `plan(manual:roots:)`; apply accepts only engine-issued, single-use plans and re-checks everything before each change; kernel no-overwrite rename; `OperationEntry.resultIdentity / sourceTrashPath / tagWasPresent`; outcomes `pending` and `needsRecovery`; `RunCompletion` on `OperationRun`; one mutation run at a time per support directory; undo by stored run ID; shared bounded rule limits.

## ENDGAME (chief, 2026-11-28 01:55): how this converges
No new features. The full release check can only go green on a tree nobody is changing, so:
- **Phase A, now:** close what is routed to you (list below). Findings first.
- **Phase B, FREEZE:** when the chief writes a `docs/STATUS.md` line starting `FREEZE`, commit what you have within five minutes and then change nothing in the repo until the line starting `THAW`. Read-only review is fine during the freeze.
- **Phase C:** the chief does the one-step internal rename (module, type, folder and script names) and proves the build and all suites on it.
- **Phase D:** fable runs the full `scripts/check.sh` on the quiet tree; mythos reruns its suite. Only fixes for red go in.
- **Phase E, THAW:** final state written up for the owner, who is away. Then the POOL.

Phase A list. opus: O8 build (approved), AS-020 if not already closed by 711c28f, O12 below, then O10, O11. sonnet: AS-021 (Medium), AS-022, SEC-047, O9-1 to O9-6, `scripts/smoke.sh` through the write-jail (the check refuses it otherwise), RA-1 to RA-4, RS-1 to RS-3, the recovery report UI, then S14 to S17. mythos: retest SEC-045, SEC-046, SEC-041; decide with opus whether listing 100,000 files in 5 to 7 seconds under load is a regression or the machine; review SEC-047's fix. fable: verify AS-020, then AS-021 and AS-022 when fixed; check `docs/screenshots/` for anything private (real paths, the user name, real folder names); keep the coverage map true. grok: finish G16, then keep the docs true to each change.
- **O12 (opus):** anything the engine writes to disk or leaves visible to a user must not carry the working name: temporary file-name prefixes, lock and lease file names, journal and bookmark file names, extended-attribute names, environment variables. Make them product-neutral or `squaredaway`-based NOW, before the owner's trial creates real data, and list every such name in `docs/STATUS.md` so the rename in Phase C knows what must not change again.

- **After v1, from fable-review's 10:53 remarks (chief, 2026-11-28):** (d) `.atMost` compares a child's name byte-wise with readdir's spelling (UserFiles.swift:45), so a decomposed name on HFS+ or an exFAT `._name` file could be refused although the inode matches; decide it with one HFS+ and one exFAT test-owned image holding an accented, attribute-carrying file and a refused publish. (f) `.atMost` proves only the top child of a folder copy; accepted for v1 (one item, Trash only).

- **After v1: exFAT and FAT32 disks (chief, 2026-11-28, AS-048).** Version 1 refuses them as destinations up front, because a file's inode changes once bytes are written there and RENAME_EXCL is unsupported, so the volume+inode identity model cannot hold. Supporting them needs another way to identify a copy (for example a content hash held on the open descriptor) and a publish that does not rely on RENAME_EXCL. Many USB sticks use these formats, so this is a likely early request.

- **After v1 (opus 16:29, Low):** an interrupted step settled by a grant-less read (recoverIfIdle) is named and left, and its copy folder is never retried later, because only FAILED steps' copy folders are retried (AS-038). Retry those too, under the same proofs, once grants are back.

## Name change (2026-11-28): the product is SquaredAway Files
Plain "SquaredAway" collides with a shipping app, so the owner added the qualifier. Details in `docs/CONTRACT.md`. sonnet: N3, change the user-facing name to `SquaredAway Files`, bundle `SquaredAway Files.app`, bundle id `dev.camozeroday.squaredawayfiles`, support folder `SquaredAway Files`; check every script handles the space in the name (quote paths). grok: N4, check "SquaredAway Files" and `squaredaway-files` (GitHub, Homebrew, App Store, nearby products), add the result to `docs/research/NAME_CHECK.md`, report a hard conflict with a `CONFLICT:` line, then update every doc to the full name. Everyone else: internal `Arbor*` identifiers stay.

## opus (engine lead: the critical path)
- O1. Planner: finish `RulePlanner`, add `plan(manual:roots:)`, fill `expectedSource`, register issued plans. Delete `Sources/SquaredAwayCore/APIShim.swift` in the same commit.
- O2. Journal (SQLite: WAL, synchronous FULL, versioned schema, directory 0700, file 0600, parameterized statements only) and the applier, to the normative contract on `PlanApplying`. Read `docs/SECURITY_REQUIREMENTS.md` first if Mythos has landed it.
- O3. Undo by stored run ID, per-entry completion, identity re-check, fail closed.
- O4. Single-run gate across instances and processes, cancellation, `RunCompletion`, a busy error in `SquaredAwayError`.
- O5. Review Sonnet's `RootAccess.swift` and `RuleSetStore.swift` (you are the engine lead; write review notes in `docs/CHANGES.md` under a heading for each file), then wire `SquaredAwayEngine.live(supportDirectory:)`.
- O6. Performance pass: 100,000-file tree, summaries, planner on 50,000 files; numbers in `docs/STATUS.md`.

## sonnet (app, plus two delegated engine files)
- S1. NOW: the app build is red on non-exhaustive switches (`Sources/SquaredAwayFiles/Model/Formatting.swift`) after the contract change. Handle `sourceChanged`, `invalidPlan`, outcomes `pending` / `needsRecovery`, and show `RunCompletion` (`cancelled`, `needsRecovery`) in the result sheet. Route inline rename, drag and drop and Move to Trash through `planner.plan(manual:roots:)`; add it to the mock.
- S2. Delegated engine work, new files you now own: `Sources/SquaredAwayCore/RootAccess.swift` (`RootAccessing`: security-scoped bookmarks, stale refresh, balanced start and stop, stored 0600 in the support directory, nothing kept after a root is removed) and `Sources/SquaredAwayCore/RuleSetStore.swift` (`RuleSetStoring`: versioned JSON files, atomic writes, bounded read before decoding, import and export, validation through Opus's `RuleValidator` and the shared limits), with tests in `Tests/SquaredAwayCoreTests/RootAccessTests.swift` and `Tests/SquaredAwayCoreTests/RuleSetStoreTests.swift`. Touch no other core file. Opus reviews both.
- S3. Fix app findings from Astra's preview audit and from Mythos as they are routed.
- S4. Remove the app-side safety policy in `ManualPlanBuilder` once the engine's manual planner lands; switch to `SquaredAwayEngine.live` when Opus lands it; smoke-test apply and undo on a temporary tree, never a real folder.
- S5. Your own rough list: Quick Look panel, drag and drop tested, live re-sort by size, undo leaving created folders.
- S6. `scripts/bundle.sh`: entitlements file and hardened-runtime flags for a sandboxed variant (minimum set: user-selected read-write, app-scope bookmarks), ad-hoc signed locally. Ask Mythos to review.

## sonnet, second queue (2026-11-28; first queue S1 to S6 and N1, N3 are done)
Chief's answers to your four questions: (1) Top level only is INTENDED for this release: a rule set acts on items directly inside each root, never inside subfolders. Say so in the preview header and the rule editor; recursion is a later, opt-in feature. (2) `{ext}` is always lowercase: routed to opus. (3) Refuse bare rule-set JSON with no version envelope (SR-F5), with a clear error. (4) New contract method `RootAccessing.lastRestoreIssues()` returning `[RootRestoreIssue]` (see API.swift; a default returns empty): implement it in `RootAccess.swift` and show a dismissible banner listing each dropped root and why.
- S7. Astra's app findings in `docs/SAFETY_AUDIT.md`: AS-003, AS-004, AS-005, AS-007 (High) and AS-006 (Medium). Her probes are `Tests/SquaredAwayCoreSafetyTests/AppModelHarness.swift`, run with `Tests/SquaredAwayCoreSafetyTests/run_app_model.sh`: they must pass. State the fixing commit per ID.
- S8. Mythos's findings owned by you in `docs/SECURITY_REVIEW.md`: SEC-031, SEC-032, SEC-037, SEC-038, and confirm SEC-036 is closed by S6.
- S9. The four answers above.
- S10. `scripts/smoke.sh`: an automated end-to-end run of the release bundle's own code paths on a temporary tree and a disposable support folder (plan, apply, undo, relaunch, undo history still there), exit non-zero on any mismatch. Astra adds it to `scripts/check.sh`.
- S11. Accessibility pass: every control labelled, full keyboard path through add folder, rule edit, preview, apply, undo; list what you checked in `docs/STATUS.md`. Then apply Grok's `docs/UX_COPY_REVIEW.md` when it lands.
- S12. Peer review: read Opus's `PlanApplier.swift`, `OperationUndoer.swift` and `Recovery.swift` as the caller of that API and write what is awkward, ambiguous or missing for the app under a heading in `docs/CHANGES.md`.

## fable (data-integrity tester, standing in for astra since 2026-11-28)
Owns Astra's paths and queue now: `Tests/SquaredAwayCoreSafetyTests/**`, `docs/SAFETY_AUDIT.md`, `docs/SAFETY_COVERAGE.md`, `scripts/check.sh`. Brief and handoff note: `docs/briefs/fable-safety.md`. Commits its own work.

## astra: STOOD DOWN from writing (usage limit hit 2026-11-28; Fable owns the paths below)
If you are Astra and your usage window has reset: do NOT edit any file. Fable now owns your test folder, audit, coverage map and `scripts/check.sh`. Your job is verification only: run `scripts/test.sh Tests/SquaredAwayCoreSafetyTests` (jailed) and `Tests/SquaredAwayCoreSafetyTests/run_app_model.sh`, and report pass and fail counts in one `docs/STATUS.md` line as a cross-vendor second run. Then wait for the chief. The old queue below is kept for Fable.

## astra's original queue (now Fable's) (independent safety tester; never edits `Sources/**`)
- A1. App preview audit (brief 2, step 2): every UI path that ends in a change.
- A2. `docs/SAFETY_COVERAGE.md` (brief 2, step 3) and the missing tests.
- A3. Migrate the suite to the approved contract: engine-issued previews, forged or replayed plan gives `invalidPlan`, swapped source gives `sourceChanged`, cancelled run returned with `.cancelled`, undo by ID, busy gate.
- A4. New file you own, `scripts/check.sh`: one command that builds release, runs all three suites, and fails on: debug strings (`SQUAREDAWAY_DEMO`, `SQUAREDAWAY_MOCK`) or network symbols in the release binary, tracked files that should not be tracked, any open High or Critical in `docs/SAFETY_AUDIT.md` or `docs/SECURITY_REVIEW.md`.
- A5. Review each Opus applier, journal and undo commit as it lands; do not wait for "done". Then Phase 2 of brief 1 on the live engine.

## mythos (security and durability; never edits `Sources/**`)
- M1. `docs/THREAT_MODEL.md`.
- M2. URGENT, before Opus writes the applier: `docs/SECURITY_REQUIREMENTS.md`. Concrete, checkable requirements for the applier, journal, undo, bookmarks and rule store: exact syscalls and flags, SQLite pragmas and open flags, file modes, limits, what must be re-checked when. Short. Opus and Sonnet build to it; you test to it.
- M3. Verify C-001 in the release binary; review the app surface (pasteboard and drop, Quick Look, `NSWorkspace`, SVG loading, any env var or launch argument).
- M4. Security tests and the durability harness against what exists now; extend as the engine lands.
- M5. Review each engine commit as it lands, Opus's and Sonnet's two core files included.
- M6. Review `scripts/*.sh` and Sonnet's entitlements.

## grok (docs, research, launch drafts; no code)
- G1. Name check. G2. Competing tools. G3. Launch kit drafts, each headed DRAFT, NOT FOR POSTING, checklist opens with the release gate.
- G4. `docs/USER_GUIDE.md`: first run, adding folders, writing a rule, reading a preview, applying, undoing, what each warning means. Plus `docs/FAQ.md` and `docs/TROUBLESHOOTING.md`.
- G5. Read every user-facing string in `Sources/SquaredAwayFiles/**` (read-only) and write `docs/UX_COPY_REVIEW.md` for Sonnet: unclear labels, inconsistent terms, error messages that do not say what to do next.
- G6. Update `docs/PRIVACY.md` and `docs/RULES.md` for the approved contract changes (the journal stores paths plus minimal identity and recovery metadata, never file contents).
- G7. When the live engine lands: re-check every doc against real behavior; `docs/examples/` starter rule sets.

## Test safety rule (chief, 2026-11-27): the test run must not be able to hurt this Mac
The suites attack a file-moving engine and run outside the agent sandboxes. A buggy engine plus a hostile fixture could move real files.
- Rule for every test author: a test that calls `apply` or `undo` may never have a link or path to a real user or system folder in its fixture. Real folders (`/System`, the home folder, `~/Library`) are for PLAN-ONLY tests, and the test says so in a comment. Astra and Mythos already do this; keep it that way and check each other.
- astra, A4 extension (mythos reviews): `scripts/check.sh` and `scripts/test.sh` runs go through a write-jail. Run each test binary under `sandbox-exec` with a profile that denies file writes everywhere except the test temp root, the repo's `.build`, `~/.Trash` and `/dev`. If `sandbox-exec` cannot be used here, say why in `docs/STATUS.md` and propose the next best guard. Opus owns `scripts/test.sh`: propose the change in `docs/CHANGES.md` rather than editing it.

## opus, second queue (2026-11-28; O1 to O6 and every routed High and Medium are done)
- O7. The three open Low security findings: SEC-046 (a last-line check at the syscall: `FileOps` refuses any name with more than one component), SEC-041 (regex budget must not be wall-clock on a busy machine: count work, or scale the budget, so a harmless preview is never refused), SEC-045 (journal growth). Chief's policy for SEC-045, overridable by the owner: keep every run from the last 90 days and at least the newest 200 runs; never prune a run that is pending or needs recovery; prune and checkpoint the WAL at engine start after a clean open; a pruned run is simply no longer undoable and the app says so.
- O8. Recovery the user can understand: for a run that ended `needsRecovery`, the engine should be able to say, per uncertain entry, where the file is now (found by identity at the source, the destination, or the Trash when readable) and what, if anything, can still be done. Propose the smallest API for that in `docs/CHANGES.md` (a read-only report plus a safe "check again"), then build it once the chief answers. Sonnet shows it.
- O9. Deep review of the app's engine use, as the engine author: `Sources/SquaredAwayFiles/Model/AppModel.swift` and friends. Anything that calls the engine in an order or under an assumption the engine does not promise (stale previews, cancel, quit during a run, two windows, relaunch mid-run). Findings in `docs/CHANGES.md` for sonnet.
- O10. Doc comments on every public type and method in `Sources/SquaredAwayCore` that lacks one, written for an outside contributor: what it promises, what it never does. No behavior change.
- O11. `Package.swift` and the folder layout: make sure a contributor with Xcode can `swift build` and `swift test` (three test targets, resources, Swift 5 mode, macOS 14). You cannot run SwiftPM here; check it by reading and say so.

## sonnet, third queue (2026-11-28; S1 to S12 done)
- S13. Run the SANDBOXED bundle for real (`scripts/bundle.sh --sandbox`) and exercise it through your debug driver or `scripts/smoke.sh`: add a folder through the bookmark path, relaunch, confirm access survives, preview, apply and undo on a temporary tree. Mythos lists "the sandboxed build has never been run" as a release blocker. Report exactly what works and what the sandbox refuses.
- S14. Screenshots for the owner, who is away and cannot see this Mac: render the real windows (tree with a folder open, rule editor, preview with a blocked and a warning item, result sheet, undo confirmation, Settings About with the maker's mark, the restore-issue banner) to PNG files in `docs/screenshots/` from a DEBUG build on a temporary tree, with a short `docs/screenshots/README.md` saying what each shows. No real folder names in any shot.
- S15. Apply `docs/UX_COPY_REVIEW.md` (Grok) to the app strings; list anything you chose not to change and why.
- S16. UI under load: 100,000 files in one folder and a 50,000-item preview. Does the tree stay responsive, does the preview sheet open, can apply be cancelled? Numbers in `docs/STATUS.md`; fix what stutters.
- S17. First-run experience: empty state with one clear action, the Full Disk Access explanation, what a user sees when a folder cannot be read. Then peer-review Opus's newest commits as the caller.

## grok, third queue (2026-11-28; G1 to G7 are done or drafted)
- G8. `docs/ARCHITECTURE.md` for contributors, written from the source (read-only): the modules and what each file owns, the path of one change from rule to preview to journal to apply to undo, where the safety checks sit, what the app may and may not do without the engine. Only what the code shows.
- G9. `docs/TESTING.md`: the three suites and who owns them, the write-jail and why, `SQUAREDAWAY_TEST_TEMP_ROOT`, the rule about real folders, how to run `scripts/test.sh` and `scripts/check.sh`, what the release check refuses.
- G10. Consistency sweep of every doc and every `.github` file: no leftover "Arbor" as a product name, never bare "SquaredAway", every launch draft headed DRAFT, NOT FOR POSTING, no real name, no placeholder left, links between docs resolve. List what you changed.
- G11. `docs/launch/homebrew-cask.rb.draft` (draft only, marked as such, with placeholders for URL and checksum) and `docs/NON_GOALS.md`: what the app deliberately does not do (permanent delete, overwrite, network, running scripts, acting inside subfolders in this release) and why.
- G12. When Sonnet lists its accessibility labels, review the wording of each label.

## grok, fourth queue (2026-11-28)
- G13. `docs/FIRST_TRIAL.md`, for the owner's own trial on real folders (the release gate requires it): a careful step-by-step plan. Start on a COPY of a messy folder, then a real low-stakes folder, then Downloads. For each stage: what to set up, which starter rule set to import, what to look for in the preview, what to check after apply (counts, spot checks, tags), how to undo, what would be a stop sign, and what to write down. Include how to find the journal and how to report a problem. Only what the app really does today; read `docs/SAFETY_AUDIT.md` and `docs/SECURITY_REVIEW.md` so known limits are stated.
- G14. Keep `docs/launch/RELEASE_NOTES_0.1.0.md` and the "Known limitations" list true as findings close or open: nothing is called fixed until Mythos or Fable has retested it.
- G15. `docs/GLOSSARY.md`: the words the app and docs use (root, rule set, preview, blocked, skipped, journal, run, undo, needs recovery, placeholder, package), one plain sentence each, matching the app's own strings.
- G16. Peer review: read Sonnet's app strings again after S15 and list anything still unclear in `docs/UX_COPY_REVIEW.md`.

## opus, post-v1 (2026-11-28 23:50; the chief's route is (b) for v1; docs only, nothing in Sources without a route)
- P1. The seen-once leftover, option (a), after v1. Recovery removes an EMPTY copy folder at the journaled temporary path, under the engine's own name for that run and step, inside the added folders, through the choke point, with nothing in it. It covers a stop after the folder is made and before its identity is journaled. Why it is safe: an empty folder with the engine's name holds nothing of anyone's, and removal goes to the Trash, not a delete. Changes it needs: the cleanup rule in `Recovery.ownCopyFolder` (today it requires the journaled folder identity). Fable's stop test would flip from "left and named" to "gone at the next launch". Mythos's file test stays as aligned under (b).
- P2. The empty copy file, which P1 does not cover. A stop after the copy file is made and before its identity is journaled leaves one empty file inside the folder. No identity was journaled for it, so recovery cannot prove by identity that it is the engine's own. It could be judged only by name, size and place: one zero-byte regular file at the exact copy name, one link, no user attributes, inside the journaled folder, decided by the choke point on its own descriptor. That is a separate rule with its own route, not part of P1. The engine writes no bytes before it journals the copy's identity (`FileOps` order: `makeFile`, `onCopyTarget`, then the copy), so such a file is always empty.
- P3. Soak speed. The soak is about 12% slower (1877 s against 1672 s; the first cycle's apply is 51% slower). Suspected cause, not measured: each single-item read opens its parent as a full `FileOps.Folder`, including `F_GETPATH`. Fix: skip `F_GETPATH` in `FileOps.observe` and reuse the source folder at apply. Measure before and after on the same soak; the 64 MB limit stays. Held until after the owner's trial.
- P4. An interrupted step settled by a history read with no grants leaves its copy folder named, and nothing retries it. `removeCopyFoldersOfFailedSteps` retries only failed steps. Fix: a retry for interrupted steps under the same proofs as P1 and P2, once grants are back.
- P5. Check on real hardware what the tests cannot: a real USB stick, power loss during a cross-volume move, and block-level clones (named as a limit). Network volumes are refused in v1. Any finding from the owner's trial comes back as a routed item.
- P6. Wording (fable 00:36, safe, not a finding): a LIVE undo refused because another disk is mounted over the copy's folder says the folder is no longer added and to add it again, although it IS added; the path-only containment check answers before FileOps.look. Fix: let look's 'away' answer name the mounted disk first. Engine frozen at 95e9f3d for v1, so after the owner's trial.
- P7. AS-056 (fable 01:28, Low, wording only, safe): on a SAME-disk step whose folder cannot be read, a refused live undo says the item 'is no longer at' its path (r--) or 'is not the one that was moved there' (--x), of an item that IS there and IS the one. Fix with P6: the same three-way look for the item of a same-disk step, 'could not be checked (Permission denied) ... undo again once it can be read'. Also check the recovery sheet's sentence after an interrupted undo with an r-- folder (the step shows none). After the owner's trial.

## POOL (anyone whose lane fits)
- Review `Package.swift` against the real file layout (opus or sonnet).
- A torture-tree generator for manual testing in a temp directory: symlink loops, packages, odd names, placeholders (astra or mythos, under your own test folder).
- Accessibility pass on the app with VoiceOver labels listed per view (sonnet builds, grok reviews wording).
- Read another pane's newest commits and report anything wrong.

## COPY (from sonnet's 2026-11-29 read of the AS-055 sentences, docs/UX_COPY_REVIEW.md; wording only, after the tag)
- Engine (opus): `FileOps.look` reasons: drop "record" and the circular "does not say which disk it is"; "once the copy can be read"; "change" not "step"; "Check Again" spelled as the button; the "where it could be looked for" sentence (RecoveryReporting.swift line 153).
- App (sonnet): `~/` for the home folder in the recovery explanation, and one line saying how to add a folder back (items 6 and 7 of the review). DONE in the working tree 2026-11-29 (RecoverySheet.swift), not built or probed yet: waits for the chief's relay that the machine is free.

## PACKAGING (the owner has the Apple Developer account, 2026-11-29)
- P8. `scripts/package.sh` plus `docs/SIGNING.md` (sonnet drafts, NOT RUN until the owner signs off). Sign the app with the owner's Developer ID Application identity, with the hardened runtime and the sandbox entitlements. Notarize with `xcrun notarytool submit --keychain-profile <name> --wait`, staple, build the DMG with `hdiutil`, staple the DMG, and check with `spctl -a -vv` and `stapler validate`. Every identity and profile name comes from arguments, never from the repo. SIGNING.md lists the owner's one-time steps: create the Developer ID Application certificate, then run `notarytool store-credentials` himself. No secret ever goes in the repo, the board or Notion.

- P9. The remaining engine sentences that still say 'step' or 'record' to a reader (opus 06:29: OperationLog.swift:86, OperationUndoer.swift:329, Recovery.swift:33 and the like). One wording commit after the owner's trial. Keep the words 'older version' that RecoveryReliabilityTests pins.
- P10. RecoverySheet's add-the-folder hint shows whenever the explanation contains 'add' and 'folder' anywhere, and the item's path counts too (fable 06:28 observation 2, suspected by reading, not run). Key the hint on the reason, not on the words. Sonnet, after the owner's trial, with P9.
- P11 (OWNER'S TRIAL, 2026-11-29, his first finding). The toolbar's Rule Set picker shows as an EMPTY pill with no words when no rule set exists: it looks broken. Fix: a placeholder ('No rule set') and, in the picker, 'Import Rule Set…' and 'New Rule Set…' items; Preview's disabled state should say why (hover text: 'Import or create a rule set first'). Sonnet, app only. Comes before P9 and P10 when the trial pass is done.
