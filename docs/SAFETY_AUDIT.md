# SquaredAway Files safety audit — Astra

## Current verdict

**TAGGED (Fable, 2026-11-29 13:29, from the chief's 13:28 line): `release-gate-green-7` is on commit 91dcb6c (seen with git; under `Sources`, `Tests`, `scripts` and `Resources` it does not differ from 898d841, the tree checked below). The chief states that the owner's copy `~/SquaredAwayTrial-v3` is this same code; I have not compared that copy myself. The UI stop is in force again. No finding is open in this audit.**

**TWELFTH FULL CHECK GREEN (Fable, 2026-11-29 13:26), the owner's trial changes are now inside a full check: HEAD 898d841 from start (12:51) to end (13:25), tree clean. Under `Sources`, `Tests`, `scripts` and `Resources` the tree is the one at 6c47b22 (no difference by git diff); the commits after it are docs and board lines. Against the tagged f7ec603 that is 15 files, ALL APP SIDE, the engine untouched: P11, the UX list U1 to U13 with the destination chooser, mythos's sentences, the B1 icon, AS-058's fix and its tests. `scripts/check.sh`, whole, one run, exit 0, every step PASS (release build, binary tripwires, bundle, smoke, jail canaries, the suites, the soak, the app model, the document gates before and after): core 157 tests in 17 suites, safety 194 in 37, security 162 in 31, app model 30 in 1, soak 1 (1633.7 s; eleventh 1626.0 s, tenth 1580.5 s). No failure and no known issue in any log. Soak: 3 cycles of 100,000 items, each undo restored 100,000; live heap 1849, 1861, 1863 KB (1 KB per cycle); footprint not judged. The seven cases of AS-058's test print "refused" inside the gate's app-model step. No finding is open in this audit. WHAT THIS CHECK DOES NOT SHOW: nobody has looked at the new screens as drawn (the gate's smoke passed, but it drives the engine path, not the new menus, the chooser panel or the icon in Finder); no sanitizer run on these app commits (mine to name, mythos's to run); real devices; Astra has read none of the UX batch. Decided limits in this build, all safe and unchanged: P6, P7 (AS-056), P9, P10, the leftover copy folder (b). The tag `release-gate-green-7` is the chief's to place. This is NOT permission to distribute; the owner's sign-off remains mandatory.**

**AS-058 FOUND AND VERIFIED FIXED (Fable, 2026-11-29 10:56): the new Choose button of the UX batch could store a picked folder as text read as another place; Low; fixed by sonnet at 6c47b22, red before and green after by my runs. SINCE THE TAG release-gate-green-6, main holds the owner's trial changes, ALL APP ONLY, the engine untouched: P11, the UX list U1 to U13 with the destination chooser, the app icon, AS-058's fix. The chief verified the batch at 50f53a2 in my place (build, app model 28, core 157) while my session was paused; I verified P11 (09:54) and 6c47b22 (10:56: build, app model 30 of 30, core 157 of 157). NONE OF THIS IS INSIDE A FULL CHECK: the safety and security suites and the soak have not run on it, and nobody has seen the new screens (the UI stop is in force while the owner uses the Mac). The twelfth full check waits for him to finish. No finding is open in this audit.**

**ASTRA HAS READ 52dc132 (Fable, 2026-11-29 10:00, from her 09:59 line): CLASS CLOSED by her independent second-vendor source read of 95e9f3d..52dc132. AS-057 (her C2) is fixed by her reading: one confirmation of the recorded parent for both definite answers, a failed confirmation is unknown, all six callers traced, no bypass. She built and ran nothing; the runs are mine (red on 95e9f3d's FileOps, green at 52dc132, the tenth and eleventh full checks) and mythos's (plain and both sanitizers). So the gap this audit named after each check, "Astra has not read 52dc132", is closed. SINCE THE TAG, on main: P11 (7a07943, app only, the owner's first trial finding) is verified by me WITHOUT UI (build, app model 18 of 18, core 157 of 157; 09:54) and is NOT inside any full check yet; the twelfth full check waits until the owner has finished at the Mac. No finding is open in this audit.**

**TAGGED AND PLACED (Fable, 2026-11-29 07:05, from the chief's 07:06 line): `release-gate-green-6` is on commit f7ec603, the owner's trial build (seen with git tag; its code is the tree checked below). The one observation in the paragraph below, the recovery sheet's hint keyed on words, is PLACED by the chief as BACKLOG P10, after the trial, with P9. Nothing is open for a decision. Decided limits in the trial build, all safe: P6, P7 (AS-056), P9, P10, the leftover copy folder (b). At 07:05 `docs/FIRST_TRIAL.md` still names release-gate-green-4, which has neither AS-057's fix nor the wording (opus's flag, his file; the chief routes it).**

**ELEVENTH FULL CHECK GREEN (Fable, 2026-11-29 07:02), the build meant for the owner's trial: HEAD e7dd5e5 from start (06:30) to end (07:02), tree clean but for board lines. Against the tagged 52dc132 the code differs by wording only: opus's ae60574 (sentences in `FileOps.swift`, `OperationUndoer.swift`, `Recovery.swift`, `RecoveryReporting.swift`; read by me, no condition, call or comparison differs), sonnet's 4e6b195 (`RecoverySheet.swift`: `~/` for the home folder and one hint line) and `scripts/package.sh` (a07a8c7; the gate does not run it). Tests are unchanged since 52dc132. `scripts/check.sh`, whole, one run, exit 0, every step PASS: core 157 tests in 17 suites, safety 194 in 37, security 162 in 31, app model 17 in 1, soak 1 (1626.0 s; tenth 1580.5 s, ninth 1633 s). No failure and no known issue in any log. Soak: 3 cycles of 100,000 items, each undo restored 100,000; live heap 1814, 1857, 1810 KB; peak footprint 391, 227, 204 MB, not judged. No finding is open in this audit. ONE OBSERVATION is unanswered, suspected by reading only, not run and not drawn, wording only: the recovery sheet's new hint ("To add the folder back: …") is shown when the explanation contains "add" and "folder" anywhere, and the explanation carries the item's path, so a path that holds both words could show the hint on a row it does not belong to; the hint changes nothing on disk. Decided limits in this build, all safe: P6, P7 (AS-056), P9 (the remaining "step" and "record" sentences), the leftover copy folder (b). Not in this check and not mine to claim: Astra's read of 52dc132 (after 09:57); sanitizer runs on the wording commits (mythos ran them on 52dc132 and did not ask for more for a change of words); the recovery sheet as drawn; real devices. The tag is the chief's to place. This is NOT permission to distribute; the owner's sign-off remains mandatory.**

**TENTH FULL CHECK GREEN (Fable, 2026-11-29 06:03) on the tree at 52dc132 (started 05:31 on HEAD 425ef26, ended 06:02 with HEAD 1b71689; between them and 52dc132 only docs differ: Sources, Tests, scripts, Package.swift and Resources are equal). `scripts/check.sh`, whole, one run, exit 0, every step PASS: core 157 tests in 17 suites, safety 194 in 37, security 162 in 31, app model 17 in 1, soak 1 (1580.5 s; ninth 1633 s, eighth 1877 s, seventh 1672 s). No failure and no known issue in any log. Soak: 3 cycles of 100,000 items, each undo restored 100,000; live heap 1803, 1820, 1820 KB, 0 KB per cycle from cycle 1 to the last; peak footprint 399, 264, 271 MB, not judged. No finding is open in this audit: AS-057 is verified fixed, AS-056 is placed as BACKLOG P7. This is the first full check that has AS-057's fix and the same-disk test (`anItemThatCannotBeReadOnTheSameDiskIsNotTakenAsGone`) inside it. Not in it and not mine to claim: Astra's read of 52dc132 (after 09:57); the sanitizer runs (mythos's, 05:29); the sandboxed app; a real USB stick, a failing disk, network volumes, power loss. TAGGED by the chief at 06:06: `release-gate-green-5` on commit 2f53a38 (engine 52dc132; I read the tag at 06:05 by my clock). Wording-only edits for the owner's trial build come next and get an eleventh full check; this paragraph is about 52dc132 only. This is NOT permission to distribute; the owner's sign-off remains mandatory.**

**AS-057 (ASTRA'S C2, LOW) IS VERIFIED FIXED AT 52dc132 (Fable, 2026-11-29 05:31): the new cases fail on 95e9f3d's `FileOps.swift` (26 issues, a patched copy, removed) and pass at 52dc132. No finding is open in this audit. The tenth full check on 52dc132 has NOT finished; the tag is still `release-gate-green-4` on the engine without this fix. The next paragraph was written at 05:20, before my red run.**

**HISTORY: AS-057 (ASTRA'S C2, LOW) IS FIXED AT 52dc132 AND GREEN BY TEST; RED BEFORE THE FIX IS NOT YET SHOWN BY ME (Fable, 2026-11-29 05:20). On the tree at 52dc132: core suite 157 tests in 17 suites PASS (it holds the new displaced-folder cases in `CopyLookTests`), safety suite 194 tests in 37 suites PASS, no known issue. The tag `release-gate-green-4` is still on fa2dd0a (engine 95e9f3d), which does NOT have this fix; the tenth full check on 52dc132 has not run. Still to come: mythos's plain and sanitizer runs, Astra's read of 52dc132 (after 09:57), my red run on a patched copy of 95e9f3d, the tenth full check. The paragraphs below were written before C2.**

**NOTHING IS OPEN FOR A DECISION (Fable, 2026-11-29 01:54): the chief placed AS-056 at 01:29 as BACKLOG P7, after the owner's trial. The tagged v1 (release-gate-green-4, engine 95e9f3d) carries three decided limits a user can meet, all safe: the two untrue refusal sentences of AS-056 (P7), the "folder is no longer added" refusal under a mounted-over copy (P6), and the empty copy folder left after a stop before its identity is journaled (b). The paragraph below is how AS-056 was reported.**

**HISTORY: ONE OBSERVATION WAS OPEN FOR A DECISION (Fable, 2026-11-29 01:27), nothing else open: AS-056, Low, wording only, seen on the tagged engine 95e9f3d: on one disk, when the folder an item was moved into cannot be searched or read, undo is refused correctly but says the item "is no longer at" its place or "is not the one that was moved there". Nothing is changed; the step stays to be undone and the undo finishes once the folder is readable. The chief places it (with BACKLOG P6, or accepted for v1). The ninth-check paragraph below was written before it.**

**NINTH FULL CHECK GREEN (Fable, 2026-11-29 01:18) on HEAD fa2dd0a, engine and scripts identical to 95e9f3d: `scripts/check.sh` exit 0, every step PASS; core 153, safety 193, security 162, app model 17, soak 1; no known issue in any suite. Live heap flat (1850, 1878, 1857 KB over three cycles of 100000 items); peak footprint 445, 376, 282 MB reported, not judged. The soak took 1633 s (eighth 1877 s, seventh 1672 s; one run each): the slow first cycle of the eighth did not repeat. The AS-055 test without its wrapper is inside this checked commit. NO FINDING IS OPEN IN THIS FILE. Not covered: the collided disk cases in a whole run (Mythos's runs had them; my runs of the two disk suites alone were on 85fd7ee), sanitizer runs (Mythos), the sandboxed app (Sonnet), Astra's read of 95e9f3d, an injected I/O error and a volume without a UUID for AS-055 (Opus's core tests, not read by me), rendered windows, real privacy prompts, real iCloud placeholders, power loss, a real failing disk, a real USB stick, block-level clones, network volumes. Decided limits that stand: the leftover copy folder after a stop before its identity is journaled (b), and the wording of a live undo under a mounted-over copy (backlog P6). It is not a clearance to distribute.**

**AS-055 VERIFIED FIXED at 95e9f3d (Fable, 2026-11-29 00:33). NO FINDING IS OPEN IN THIS FILE. All 15 cases of `UnreadableCopyTests` pass without the known-issue wrapper: a copy that cannot be read or proved is never taken as gone; the step stays to be undone or needs checking, names the copy and gives the true reason; once the copy can be read again the undo finishes. Every case was seen failing on 85fd7ee first. When this was written no full check had run on 95e9f3d (the ninth, above, has since); the tag `release-gate-green-3` is on d530e45 (engine 85fd7ee), which HAS this fault. Not covered by my test: an error that appears only at the action, read errors other than "permission denied", a volume without a UUID (opus's core tests name these; I have not run or read them). The paragraphs below are the history.**

**HISTORY: ONE FINDING WAS OPEN (Fable, 2026-11-29 00:20): AS-055, Low, Astra's C1, reproduced by test on the frozen engine 85fd7ee and carried as a known issue: a copy that cannot be read or proved (its folder may be listed but not entered, or another disk is mounted over it) is taken as gone, so undo and the next launch can record "undone" or "nothing was done" while the copy is still on the other disk and is not named. Nothing is deleted or moved wrongly. The chief decided at 00:01 that it is fixed for v1; opus codes the agreed plan. The tag `release-gate-green-3` stands by the tag rule (nothing above Low open). The eighth-check paragraph below was true when written; its sentence "no finding is open" is superseded by this one.**

**EIGHTH FULL CHECK GREEN (Fable, 2026-11-28 20:45) on HEAD d530e45, engine and scripts identical to 85fd7ee: `scripts/check.sh` exit 0, 21 of 21 steps; core 148, safety 190, security 161, app model 17, soak 1. Live heap flat (1847 -> 1849 KB over three cycles of 100000 items); peak footprint 509, 430, 233 MB reported, not judged. The soak took 1877 s against 1672 s in the seventh check (about 12 percent longer; the first cycle much slower, the other two within a few percent; one run each, so a comparison, not a finding). The guards for AS-051 to AS-054 are inside this checked commit. NO FINDING IS OPEN IN THIS FILE. Not covered: the collided disk cases in a whole run (my runs of the two disk suites alone are that evidence), sanitizer runs (Mythos), the sandboxed app (Sonnet), Astra's and fable-review's reads of 85fd7ee, rendered windows, real privacy prompts, real iCloud placeholders, power loss, a real USB stick, block-level clones, network volumes. It is not a clearance to distribute.**

**AS-051, AS-052, AS-053 AND AS-054 VERIFIED FIXED at 85fd7ee (Fable, 2026-11-28 19:53). NO FINDING IS OPEN IN THIS FILE. Every guard was seen failing on the tagged engine 2b5b775 first and passes on 85fd7ee with its known-issue wrapper removed. The two disk suites were also run ALONE, where the numbers collide: `SwappedDiskTests`: all four cases collided and all four are refused in the undo preview and by undo, naming the copy or the disk; the other disk's file is untouched and the run's file stays on the Mac. `RemountedVolumeTests`: in all four cases the volume number changed and the undo finished cleanly, with the copy gone from the disk. Safety suite on 85fd7ee: 190 tests in 36 suites, PASS, no known issue. WHAT THE FIX COSTS, to be said plainly: an item is now known by its volume's UUID and its inode, and a journal record without that UUID proves nothing; so EVERY step journaled before 85fd7ee, same-disk renames included, can no longer be undone by the app, and says so ("recorded without the lasting identity of its disk (by an older version)"). Nobody outside has such a journal. NAMED LIMIT (Opus): disks cloned block for block share the UUID and the inode numbers. NO FULL CHECK HAS RUN ON 85fd7ee. The paragraphs below are the history.**

**HISTORY: FOUR OPEN FINDINGS ON THE TAGGED ENGINE 2b5b775 (Fable, 2026-11-28 19:01), all reproduced by test and carried as known issues; the owner decided at 19:04 that all are fixed now: AS-051 and AS-052 (Medium, an unplugged disk), AS-053 (Medium by effect, very narrow window; Astra's AC9 remainder) and AS-054 (Low; Astra's X4 coverage gap). The tag `release-gate-green-2` stands only as the record of the seventh check (chief 19:05). The paragraph below gives the first two.**

**AS-051 AND AS-052, BOTH FOUND AFTER THE SEVENTH GREEN (Fable, 2026-11-28 18:42): AS-051 (Medium) and AS-052 (Medium, flagged for a higher ranking). Both come from one root: an item is known by volume number and inode, and neither survives a disk being unplugged. AS-052: with another disk at the same place, undo takes a file with matching numbers for the run's item and sends a file to the Trash that should not go there; nothing is destroyed. Both are carried as known issues; the safety suite is 186 tests with them. The seventh green and the tag `release-gate-green-2` do not cover either.**

**SUPERSEDED IN ITS COUNT (18:03): AS-051, Medium: after a disk is unplugged and plugged in again under a new volume number, undoing a move onto it leaves the copy on the disk and reports a clean undo. Reproduced on the committed engine 2b5b775, the commit that check ran on; nothing is lost; carried as a known issue. The sentence "NO FINDING IS OPEN IN THIS FILE" in the paragraph below was true when written and is superseded. THE SEVENTH GREEN DOES NOT COVER THIS: no test looked there before.**

**SEVENTH FULL CHECK GREEN (Fable, 2026-11-28 17:58) on HEAD 2034c75, engine and scripts identical to 2b5b775: `scripts/check.sh` exit 0, 21 of 21 steps; core 142, safety 184, security 157, app model 17, soak 1 (live heap 1737 -> 1753 KB over three cycles of 100000 items; peak footprint 433, 343, 215 MB reported, not judged). The AS-049 and AS-050 guards and Mythos's new fences are inside this checked commit. NO FINDING IS OPEN IN THIS FILE. Not covered by any check of mine: sanitizer runs (Mythos's evidence), Astra's read of 87e69ab and 2b5b775, rendered windows, real privacy prompts, real iCloud placeholders, power loss, a real USB stick, network volumes, undo after a volume is taken away and mounted again, the sandboxed app (Sonnet's evidence). It is not a clearance to distribute. The paragraph below is the state just before this check.**

**STATE AT 2b5b775 (Fable, 2026-11-28 17:18): NO FINDING IS OPEN IN THIS FILE. AS-050 (fable-review's X5, Low) reproduced on 87e69ab and verified fixed at 2b5b775. Safety suite on 2b5b775: 184 tests in 33 suites, PASS, no known issue. NO FULL CHECK HAS RUN ON 2b5b775: the sixth green below is for 87e69ab, which still had AS-050. The seventh full check is to come.**

**SIXTH FULL CHECK GREEN (Fable, 2026-11-28 17:07) on HEAD 5081233, engine 87e69ab: `scripts/check.sh` exit 0; core 142, safety 183, security 155, app model 17, soak 1 (live heap flat at about 1.8 MB over three cycles of 100000 items; peak footprint 501, 396, 226 MB reported, not judged). NO FINDING IS OPEN IN THIS FILE: AS-049 is closed by the decision in 87e69ab and guarded. This green does NOT cover: the AS-049 guard itself (committed after the check; it passed on 87e69ab in a scratch copy of the committed tree at 16:35; a whole-suite run with it at 17:08 also passed, 183 tests, but Opus's X5 edits to two engine files were in the tree by the end of that run, so that run is not evidence about a commit), any sanitizer run or fence by Mythos on 87e69ab, fable-review's X5 (a preview opens each source item), Astra's read of 87e69ab, rendered windows, real privacy prompts, real iCloud placeholders, power loss, a real USB stick, network volumes. It is not a clearance to distribute. The paragraphs below are superseded where they differ.**

**SUPERSEDED (16:08): ONE OPEN FINDING, AS-049, Medium, for a decision: a move OFF an exFAT or FAT32 volume cannot be undone and nothing says so before apply (the undo preview itself is now truthful). AS-048 is closed by the v1 decision: exFAT and FAT destinations are refused before anything is made. AS-046 (AC8) holds as a narrowed claim (proved empty). Safety suite on 53d615f: 183 tests in 32 suites, PASS, no known issue. No full check has run on 53d615f. The paragraphs below are superseded where they differ.**

**SUPERSEDED (15:22): AS-048, Medium, reproduced on the committed engine fa75120: nothing can be moved onto an exFAT or FAT32 volume and each attempt leaves a hidden copy folder there; originals stay. Carried as a known issue. Also at 15:22: fable-review's T1 is closed with four tests that fail when the copy's own proofs are taken out (scratch control), and T2 by nesting the two seam-setting suites in one serialized parent with a fence test. Safety suite: 181 tests in 32 suites, PASS, with 14 known issues, all in the AS-048 test. The paragraph below still holds for what it names.**

**STATE AT fa75120 (Fable, 2026-11-28 15:07): AS-043, AS-045, AS-046 (AC8) and AS-047 (AC9) VERIFIED FIXED on the committed tree; AC8 and AC9 guards also seen failing on a scratch copy with the proofs taken out. Safety suite: 176 tests in 29 suites, PASS, no known issue. NOT SETTLED: the AC8 fix is being changed (its mode and creation-date tests refuse the engine's own folders on exFAT; chief 15:07), so AS-046 must be verified again on Opus's next commit, together with real moves onto exFAT and HFS+ images. No full check has run on fa75120. The paragraph below is superseded.**

**SUPERSEDED (14:42): AS-045, Low (fable-review's R1), reproduced on the committed engine 66266e2 and carried as a known issue: recovery records an unfinished copy as "Copied and verified" and the step as done. With it the safety suite has 172 tests. AS-043 (Low, observation; fable-review's R2) is routed to the same commit by the chief at 14:40. Not mine to test and not in this file: SEC-056 / AC8 and AC9 (source findings by Mythos and fable-review at 14:39).**

**AS-044 (Astra's AC7) VERIFIED FIXED at 66266e2 (Fable, 2026-11-28 14:39): guard through Opus's seam passes on the committed engine and fails on a scratch copy with the old lookup put back. Safety suite on 66266e2: 171 tests in 29 suites, PASS, no known issue. No full check has run on 66266e2. Still open: AS-043 (Low, observation).**

**AS-039, AS-040, AS-041 AND AS-042 VERIFIED FIXED at bc8fc33 (Fable, 2026-11-28 14:14). The two paragraphs below are superseded. All five tests pass with their wrappers removed on the committed tree; the whole safety suite is 170 tests in 29 suites, PASS, no known issue. No finding above Low is open in this file. One Low observation is open: AS-043 (wording, and what it means for journals written before schema 4). No full check has run on bc8fc33: the fifth green (4090508) is older than these fixes. Not tested by me: S1 and S2 (window not reachable); they are closed by Opus's change as read, not by a test of mine.**

**SUPERSEDED (14:08): AS-042, Medium, from fable-review's sweep (S3): undo acts on whatever the recorded result points to; reproduced for a move and for a tag in a scratch copy of the committed tree. S1 and S2 of that sweep have no test (their window cannot be reached from outside).**

**THREE OPEN FINDINGS (Fable, 2026-11-28 14:05), all from Astra's second-vendor read of 0d432c9, all reproduced by test on that commit, which is the commit of the fifth green run: AS-039 (Medium: apply records whatever is at the destination as its result, and undo then trashes it), AS-040 (Medium: recovery adopts a same-inode file on another volume, and undo then trashes it), AS-041 (Low: Check Again settles an item whose folder was removed meanwhile). In the two Mediums a file the run never made goes to the Trash; nothing is destroyed. THE FIFTH GREEN BELOW DOES NOT COVER THEM: it ran before these tests existed. The sentence "NO FINDING IS OPEN IN THIS FILE" in the next paragraph is superseded.**

**FIFTH FULL RELEASE CHECK: GREEN (Fable, 2026-11-28 13:30). `scripts/check.sh` with the soak ran on HEAD 4090508 (engine 0d432c9), started 13:01 on a tree with nothing modified, exit 0, every check passed: core 129/129, safety 163/163, security 146/146, app-model probes 17/17, smoke passed, both audit gates at start and end, release-binary tripwires; soak: every cycle restored 100,000 files, judged live heap 1800 / 1811 / 1811 KB (flat), peak footprint in a cycle 429 / 375 / 193 MB (reported, not judged; lower than the fourth check's 471 / 487 / 487 MB, so that number varies from run to run). Only docs changed during the run. It is the first full green that covers opus 8017bf8 (AS-038, SEC-055) and 0d432c9 and every safety test added after the fourth green. NO FINDING IS OPEN IN THIS FILE. It is not a clearance to distribute: the owner's trial and sign-off remain, and rendered windows, real privacy prompts, real iCloud placeholders and power loss are outside every automated check.**

**State at 12:36, engine 8017bf8 (opus: AS-038 and Mythos's SEC-055), tree quiet and committed: SAFETY SUITE 163 tests in 29 suites PASS, NO KNOWN ISSUE. AS-038 is verified fixed. NO FINDING IS OPEN IN THIS FILE. The fourth full check (below) ran on 6b0791a and does not cover 8017bf8 or the tests added after it; a fifth full check is planned by the chief.**

**Added after the fourth green (12:20), on engine 6b0791a: four tests for the gaps named below, all passing: R12 (two first opens of a schema 1 journal both succeed and the journal is upgraded once), R13 (recovery leaves a copy folder whose journaled volume does not match), AS-035 (undo does not trash a created folder once its root is removed; this one is deterministic), and the rest of F5. The last one produced ONE OPEN ITEM, AS-038, Low, an observation for a decision: a copy folder left after a refusal stays for good, even once the folder is added again; it is named in the step's message. Safety suite is 162 tests. These four are not in a full check run.**

**FOURTH FULL RELEASE CHECK: GREEN (Fable, 2026-11-28 12:14). `scripts/check.sh` with the soak ran on HEAD 6235db5 (engine 6b0791a), started 11:44 on a tree with nothing modified, exit 0, every check passed: core 129/129, safety 159/159, security 144/144, app-model probes 17/17, smoke passed, both audit gates at start and end, release-binary tripwires; soak: every cycle restored 100,000 files, judged live heap 1825 / 1807 / 1808 KB (flat), peak footprint in a cycle 471 / 487 / 487 MB (reported, not judged; higher than the third check's 425 / 462 / 297 MB). Only docs changed during the run. It is the first full green that covers the choke point and everything after fe033d5. It is not a clearance to distribute: the owner's trial and sign-off remain, and rendered windows, real privacy prompts, real iCloud placeholders and power loss are outside every automated check. No finding with a test of mine is open in this file; R12, R13, AS-035 and recovery later finding a copy folder left after a refusal still have no test of mine.**

**State at 11:35, engine 6b0791a (opus: P1, remarks a, b and e, the test seam, SEC-054), tree quiet and committed: SAFETY SUITE 159 tests in 29 suites PASS, NO KNOWN ISSUE (2264d8c). NO FINDING WITH A TEST OF MINE IS OPEN IN THIS FILE. Added on 6b0791a, all passing: the stranded branch of a case-only rename driven through opus's seam, in apply and in undo (the file really sits under its hidden name; it is listed in one place, Check Again settles it, undo puts it back); F2's second place (a copy folder that gained a file is left after the publish, and the step says so); F2's third place (recovery removes its own empty copy folder and leaves one that holds something else). Of the "no test" list in the next paragraph, the stranded branch and F2's other two places are now covered; R12, R13 and AS-035 are not. No full release check has run since fe033d5.**

**Superseded state, 10:53, engine 5f75484 (opus: one choke point for every change to a user file, e90f3e5; Check Again and the read-only preview, 1850f30; F1 to F5, 5f75484), tree quiet and committed: SAFETY SUITE 155 tests in 29 suites PASS, NO KNOWN ISSUE (00b0fa4). NO FINDING WITH A TEST OF MINE IS OPEN IN THIS FILE. Verified fixed since the paragraph below was written, each with its test passing after the known-issue wrapper was removed: AS-036 and AS-037 (e90f3e5), the AS-026 follow-up in all three forms (1850f30), and the remainder of AS-030 (5f75484: the file someone else put in the copy folder stays, and the refusal says the folder "holds something this step did not put there").**

**What this does NOT say. (1) The acceptance cases from Astra's and fable-review's source reads (AC1 to AC3, F1 to F5) have guard tests of mine that pass on 5f75484, but I wrote them while the fixes were already in the tree and never saw one fail, so that those cases were broken before rests on the two readers' source evidence, not on my runs. (2) No test of mine reaches the "stranded" branch of a case-only rename (both steps failing after the proofs), F2's other two places (cleanup after a publish, and recovery), R12, R13, or AS-035 (suspected only). (3) Whether the class is closed is fable-review's acceptance read of 5f75484, not this file. (4) No full release check has run on any engine since fe033d5; the three green runs do not cover the choke point.**

**Superseded state, 09:55, engine 4af37b7, safety suite 147 tests PASS with 5 known issues. NO MEDIUM OR HIGHER IS OPEN IN THIS FILE. Open, all Low: the remainder of AS-030 (the cleanup removes a file someone else put in the mover's copy folder), the AS-026 follow-up (a preview changes an existing journal's mode and switches on its write-ahead log), AS-036 and AS-037 (the mover's cleanup of its own copy folder, from Astra's read of 38bda54), and AS-035 (suspected only, no test). NOT YET TESTED BY ME, from Astra's reads: recovery's grants frozen for a whole batch, the copy folder's identity without its volume (R13), two first opens migrating at once (R12), "Check Again" (R11), and the v1 journal cases. The engine is about to be rebuilt around one choke point (chief, 09:55); every status below will need re-testing on that commit.**

**Verified fixed since the third green run, each with its test passing after the known-issue wrapper was removed: AS-026 (missing and damaged journal), AS-027, AS-028 (both paths; whole step blocked, copy and original both left intact, the same undo finishes once the folder is added again) and AS-029 in a07ce18; AS-031 in 38bda54; AS-032, AS-033, AS-034 and the publishing part of AS-030 in 4af37b7. The status lines inside those sections below still read OPEN and are superseded by this paragraph.**

**The third full check was GREEN at fe033d5 (2026-11-28 08:55, every check passed: core 126/126, safety 132/132, security 134/134, app-model probes 16/16, soak live heap flat at 1.8 MB) and is the first green that covers the undo preview. It was run BEFORE these four were found and does not cover them. Not a clearance to distribute.**

**AS-001 to AS-025 are fixed and independently verified with their tests. AS-025 (Low) was found in the undo preview and fixed in de02c94.**

**State at the two green runs (Fable, 2026-11-28 06:21): AS-001 to AS-024 are fixed and independently verified with their tests (AS-024 was found and fixed after the green gate). The full release check (`scripts/check.sh`, with the 100,000-file soak) was GREEN on all 21 checks at commit 7c48584 on a frozen tree (2026-11-28 04:38; tag `release-gate-green-1`): core 118/118, safety 110/110, security 123/123, app-model probes 13/13, smoke passed, both audit gates, release-binary tripwires. This is not a release clearance: the gate itself says it is not permission to distribute, the owner's trial and sign-off remain, and the limits listed in `docs/SAFETY_COVERAGE.md` stand.**

A confirming run was GREEN again on all 21 checks at 07:02 (started at 372c851; core 118/118, safety 110/110, security 126/126, app-model 14/14), covering the changes made after the first green: opus 19e9e17 and b216644, sonnet 5dd7ec7 and 19b4181. In it the soak's judged live heap was flat (1.76 / 1.79 / 1.78 MB), which supersedes the growth noted below.

What the first green did and did not say (details in `docs/STATUS.md`, 04:38):
- The soak passes on Mythos's measure of 7079c2d (live heap sampled after each cycle; rule and 64 MB limit unchanged), accepted by the chief. On the earlier measure (resident size sampled mid-cycle) the 02:59 run was red. Peak memory during a 100,000-file cycle was 381 to 455 MB.
- Live heap grew 9.1 MB per 100,000-file cycle in that run. Mythos reports the cause (04:42, its own probes): the autoreleased name list from `FileManager.contentsOfDirectory`, held until the calling thread idles; not a leak. I have not measured that myself. A one-line engine change is routed to Opus.
- Peer review of Opus's SEC-049 fix (ebf62ef, the plan registry keeps a fingerprint per issued item and apply acts on the handed item) for file integrity, by reading: no regression found. Every field the old comparison checked is in the fingerprint; subsets keep issued order; repeated and unknown items are refused. `ruleName` is outside the fingerprint and is used only at planning, never by the applier or the journal. A large older preview can be evicted from the registry and is then refused at apply, which changes nothing on disk. My plan-authority tests (forged, edited, cleared blocker, replayed, other engine) pass on it.

File and line references in the sections below were written before the internal rename (eb01a07) and before later edits; the names were rewritten mechanically and the line numbers are historical.

The live factory landed in cb0b006; `SafetyRuntime.engineAvailable` is now true. Test execution uses `scripts/check.sh` and the fail-closed `write_jail.py` wrapper. Compilation is outside the jail; each test binary and its descendants may write only its dedicated temp root, `.build`, the user's Trash, and `/dev`. The wrapper's owned canaries verify denied outside write, source rename and symlink escape before any test runs. Foundation ignores TMPDIR under this sandbox on this Mac, so fixtures must use `SQUAREDAWAY_TEST_TEMP_ROOT` explicitly.

The validation history below predates the live factory unless explicitly dated otherwise. Skipped tests are not passes. New work stays uncommitted for Friday.

## Validation evidence

- First compile exposed a Swift Testing macro/key-path interaction in `allSatisfy(\.isBlocked)`; test closures now avoid that compiler issue.
- The local runner compiled the first 46 test declarations successfully: **1 API-only test executed and passed, 45 engine-dependent declarations skipped**. Parameterized cases are additional to declaration counts.
- Expanded API suite: 51 declarations compiled; 1 executed/passed, 50 skipped. After path helpers landed, the 55-declaration run compiled and **failed as intended: 4 passed, 1 failed, 50 skipped**. `canonicalFolderMatchesKernelThroughSymlinkDotDot` returned the fixture's `root` where POSIX `realpath` returned its `outside` directory.
- Final expanded source set contains **62 test declarations**. The targeted five-test path-helper run compiled and produced **3 passes, 2 failures (3 failed assertions)**: canonicalization disagrees with `realpath`, and both protected-drop/protected-destination checks incorrectly accept a symlink-plus-dot-dot spelling resolving into `/System`. The 50 live-engine declarations remain gated; these numbers must not be reported as engine passes.
- The targeted six-test scanner run compiled and produced **5 passes, 1 failure**. Symlinks, all four package-lookalike cases, unreadable placeholder metadata, metadata ignores and the 20,000-file/cancellation case passed. Sparse package allocation failed (AS-002). The large-tree test took 4.900 seconds including fixture creation, summary, cancellation and cleanup; this is not the summary-only timing.
- Across the observed API/path/scanner runs, 12 declarations executed: **9 passed and 3 failed**, with the 50 facade-dependent declarations still unexecuted. This is aggregate evidence from separate runs, not a claim that the final full suite passed. `run_bounded.py` syntax was checked; its process-group timeout behavior has not itself been exercised.
- Git staging was attempted only for `Tests/SquaredAwayCoreSafetyTests` and `docs/SAFETY_AUDIT.md`; it failed with `Unable to create .git/index.lock: Operation not permitted`. **All Astra work is left uncommitted for Friday**, per David's instruction. No escalation for Git was requested.
- Swift's module cache is outside the sandbox. The initial sandboxed compile failed with `Operation not permitted`; the approved outside-sandbox invocation compiled successfully.
- No engine sources, API signatures, build scripts, dependency manifests, or UI files were changed by Astra.

Run the complete release/build/test/audit gate:

```sh
/Users/dosisek/Projects/arbor/scripts/check.sh
```

`--self-test` validates the gate's parsers on synthetic data; `--preflight` checks only tracked-file hygiene and review findings. Neither is release evidence. Default execution records bounded subprocess logs under `.build/local/check`. The app-model runner also uses the write jail. Do not directly execute an unjailed test binary. `run_bounded.py` refuses the team runner until Opus installs the proposed `scripts/test.sh` jail hook (see CHANGES.md). Compile outside an agent sandbox that denies Swift's cache; this does not authorize running test binaries without the write jail.

## Confirmed findings

### AS-001 — High: lexical dot-dot normalization changes symlink path meaning before protection checks

**Status:** FIXED — independently reverified after 105f640 (rewritten history) on 2026-11-27.


**Reproduced against:** `Sources/SquaredAwayCore/Paths.swift:65` and `Paths.swift:17`; affected guard entry points at `Sources/SquaredAwayCore/ProtectedPaths.swift:41` and `ProtectedPaths.swift:47`.

**Failing tests:** `PathPrimitiveSafetyTests.canonicalFolderMatchesKernelThroughSymlinkDotDot` and `protectedGuardCannotCollapseDotDotBeforeFollowingAlias` (both observed failures). The first fixture creates `root/alias -> outside/inner`, then compares `Paths.canonicalFolder(root/alias/..)` to the operating system's `realpath` on the same raw spelling. Arbor returns `root`; the kernel returns `outside`. The second fixture's `/System/Library` alias plus `/..` returns false from both protection predicates.

**Cause:** `canonicalFolder` first calls `standardized`, which removes `..` lexically before resolving the preceding symlink. The guard entry points likewise discard this information before calling their canonical checks. Those checks therefore do not always describe the path the kernel would act upon, contrary to the helper's stated contract.

**Impact:** A path beneath an apparently granted directory can resolve elsewhere, including a protected tree. The additional `protectedGuardCannotCollapseDotDotBeforeFollowingAlias` probe uses a fixture link to `/System/Library` and asks whether `link/..` is protected; it performs no system write. End-to-end exploitability depends on whether mutation code uses the original or rewritten spelling, and is **not yet established** because apply has not landed. Rewriting every operation to the incorrect lexical path can instead target a different file from the one the user intended.

**Suggested fix for Opus:** Resolve existing path components in filesystem order before collapsing dot-dot, preserving the original spelling for canonical checks; reject ambiguous symlink-plus-dot-dot input if a trustworthy canonical destination cannot be derived. Check the canonical item and parent against grants/protection immediately before mutation, and ensure the checked identity/location matches the operation actually executed. Do not only fix `canonicalFolder`: callers currently pre-standardize too. Keep these tests failing until the implementation is fixed.

### AS-002 — Medium: package summaries count sparse holes as on-disk bytes and descend into packages

**Status:** FIXED — independently reverified after 59fda3d under Friday's approved metadata-accounting contract.


**Evidence:** `Sources/SquaredAwayCore/FileSystemScanner.swift:102` enters package directories without `FTS_SKIP`; `FileSystemScanner.swift:110` adds `st_size` for every enclosed regular file. Setting `packageDepth` suppresses item counts, but does not prevent traversal. This contradicts the no-descent contract (`API.swift:64`, contract invariant 6), and logical `st_size` is not allocated disk usage.

**Failing test:** `ScannerPrimitiveSafetyTests.packageSizeUsesAllocatedSpaceForSparsePayload`. A fixture package contains a sparse file with logical size 16,777,216 bytes and confirmed allocation below that size. The summary reports exactly 16,777,216 bytes, counting holes as allocated storage. All four package-lookalike listing cases pass: they appear as one package and cannot be expanded through `children(of:)`. That UI behavior does not establish that summarization avoids interior traversal.

**Impact:** Disk-usage numbers are misleading for sparse/compressed package payloads, and package-internal traversal can defeat the promised atomic scanning boundary and scale with arbitrarily large package contents. This finding does **not** establish file-content reads, download triggering, or data loss.

**Suggested fix / decision for Friday and Opus:** Preserve the no-descent promise in the walker using an atomic package-size source and `FTS_SKIP`, or explicitly resolve the contract's aggregate-size/no-enumeration tension before changing that promise. If interior metadata aggregation is approved, use allocated-size semantics for package disk usage and keep symlink, placeholder, cancellation and error behavior explicit. Do not silently redefine on-disk size as logical file length.

## Historical API review risks — proposals now approved

### P0 review priority: path-only previews and logs cannot identify replacement files by themselves

**Evidence:** `Sources/SquaredAwayCore/API.swift:121` (`PlanItem` contains paths, with public construction); `API.swift:160` (`Plan.roots` is caller-provided); `API.swift:187` (`OperationEntry` persists paths without original file identity).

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

All ordinary fixtures live under unique `SquaredAwaySafety-*` temporary directories. Cleanup deletes only that fixture tree, not user data. The Trash test sends only its unique fixture file to Trash and restores it. A failed Trash undo may leave that uniquely named test artifact in Trash; no broad Trash cleanup is attempted.

## Handoff to Friday / Opus

1. Announce the engine landing in `docs/STATUS.md`; enable the single helper and run the bounded suite.
2. Replace the review risks above with confirmed implementation findings and exact file/line evidence, ranked by actual severity.
3. Audit every filesystem mutation, no-overwrite race, grant/protected-path check, journal boundary, recursive traversal, regex call, network reference and dependency declaration.
4. Resolve the explicit coverage gaps before claiming all ten safety invariants are cleared.

## Brief 2 — app-layer preview audit (read-only source review)

Scope: release-reachable event paths in `Sources/SquaredAwayFiles/`. The current `EngineFactory.make` still returns the in-memory mock (`AppInfo.swift:53`); these findings are integration blockers before switching to live, not reports of observed loss of real files. No app source was edited. The findings below are source-confirmed; deterministic model probes are being added separately where feasible.

| UI entry point | Trace to engine | Preview / concurrency verdict |
| --- | --- | --- |
| Toolbar Preview / Organize > Preview Rules / cmd-R | `ContentView.swift:41`, `SquaredAwayFilesApp.swift:69` → `AppModel.previewActiveRuleSet:242` → `planner.plan:250` → `present:284` → `ContentView` plan sheet at :20 | Rule preview is visible before apply. Captures set/root before awaiting; only this entry point reserves `isPlanning`. Pending planning is not part of `isBusy` (AS-004). |
| Apply button / Return in preview | `PlanSheet.swift:87` → `AppModel.apply:293` → `applier.apply:299` | Requires on-screen flag, preview phase and applicable count. Phase switches synchronously before launching Task, so ordinary double-click/repeated Apply cannot start two applies from the same session. No freshness check (AS-003). |
| Drag/drop inside tree | `TreeController.validateDrop:301` → `acceptDrop:318` → `onDropMove` → `AppModel.requestMove:270` → `ManualPlanBuilder.move:22` → `present` | Visible preview exists; does **not** call engine planner. Drop validation restricts drag source and ancestry, but app-side path checks are not engine authorization. |
| Inline rename / Return in tree / Organize Rename | `TreeView.keyDown:75`, `SquaredAwayFilesApp.swift:74` → `TreeController.beginRename:369`, `endRename:395` → `AppModel.requestRename:260` → `ManualPlanBuilder.rename:15` → `present` | Visible preview exists and field text is reset before callback. Does **not** call engine planner. Whitespace/colon normalization is an app policy, not the filename contract. |
| cmd-delete / Organize Trash / context-menu Trash | `SquaredAwayFilesApp.swift:75`, `TreeView.swift:115` → `AppModel.trashCommand:384` / `requestTrash:275` → `ManualPlanBuilder.trash:31` → `present` | Visible preview exists; text focus routes cmd-delete to text editing. Does **not** call engine planner. Manual Trash deliberately suppresses placeholder blocking (:32); needs an explicit policy decision before live. |
| Undo Last Run toolbar / Organize menu / cmd-Z outside text | `ContentView.swift:44`, `SquaredAwayFilesApp.swift:78` → `AppModel.requestUndoLastRun:329` → `undoer.lastRun:333` → `UndoSheet.confirm:35` → `confirmUndo:351` → `undoer.undo:356` | Uses a separate visible reverse-operation confirmation, appropriately not the forward rule planner. Pending lastRun tasks can overwrite a working confirmation (AS-004). Text cmd-Z routes to the text responder. |
| Undo This Run on result | `PlanSheet.swift:196` → `AppModel.undoFromResult:346` → `requestUndoLastRun` | Shows confirmation, but looks up the latest run rather than passing the displayed run ID (AS-006). |
| Double click tree / Space Quick Look | `TreeView.swift:82` / :73 → `toggleQuickLook:128` | Does not apply a plan. Quick Look uses cached placeholder/link metadata (:123); a file evicted/replaced after scanning is a remaining read-safety check for live integration. |
| Second main window | `SquaredAwayFilesApp.swift:10` uses `Window`, not `WindowGroup`; `AppDelegate.model` is shared at :24 | No ordinary second independent main-window model path found. Multiple processes/engine instances still require the proposed engine mutation gate. |

Blocked items remain visible (red, struck-through, explicit Skipped label: `PlanSheet.swift:104,123`), and the all-blocked/no-change count disables Apply. Mixed plans pass all entries, including blockers, to the engine; the engine must honor them and recompute new blockers. `UndoSheet.swift:60` shows restored/skipped counts and lists every skipped entry with its message (:78); it does not hide partial undo behind a success-only message.

No release user-file rename/move/Trash/delete call bypassing the engine was found in the app-source mutation search. The mock rule-store JSON export writes through its engine API using `.withoutOverwriting` (`MockEngine.swift:327`) after an explicit save panel; this is configuration export, not file organization. DEBUG-only screenshot writes in `Debug/DemoDriver.swift` are outside the release path and belong to Mythos's existing C-001 verification. Root bookmarks, rule saves and UserDefaults are configuration state and should be explicitly distinguished from invariant 1's organized-file mutation promise.

### AS-003 — High: Apply remains enabled for stale previews

**Status:** FIXED — source-identity freshness regression now PASS in the jailed nine-test AppModel run; Sonnet working tree, AppModel SHA-256 prefix b9a543cf9d84b3d6.


**Evidence:** `PlanSheet.swift:91` disables Apply only when the sheet is not on screen or the applicable count is zero. `AppModel.swift:294` checks visibility/phase/count, then passes the captured plan straight to `applier.apply:299`. `TreeController.swift:95` refreshes tree generations but does not invalidate `planSession`; no file-change observation or source-version comparison is connected to the preview. A stale selected `FileNode` is also used for manual planning.

**Reproduction:** Preview a rename/Trash operation, then replace its source or occupy its destination using another process while the sheet remains open. The app still offers Apply with the original counts and no stale warning. Current mock prevents real-file changes; whether live apply refuses the new object depends on the outstanding P0 API proposals.

**Fix for sonnet:** Bind the visible preview to engine-issued source revisions/grants. Mark it stale and disable Apply when known tree/grant/scope changes occur; offer a fresh preview rather than silently updating operations under an already approved sheet. Require authoritative engine revalidation at apply regardless of UI observation. Test source replacement, newly occupied destination, root removal and changed selected scope.

**Latest retest (2026-11-28):** Sonnet's in-progress patch disables Apply while stale/revalidating and adds foreground revalidation, but `PlanSession.signature` compares only operation and issues, omitting `expectedSource`. New `AppModelSafetyTests.replacementAtSamePathMakesRevalidatedPreviewStale` returns a fresh plan with identical paths/issues and a different inode; the preview remains non-stale and Apply reaches the probe engine (two failed assertions). Compare source snapshots as well as the visible operation set. Engine source-identity rechecks remain a separate last line of defense; this finding concerns the requested UI freshness behavior.

**Subsequent verification:** Sonnet added `expectedSource` to the signature. All nine probes now pass, including same-path replacement, apply/undo shutdown, request overlap and exact-run undo. The app blocks stale or pending previews; it revalidates on foreground activation and invalidates known scope changes. This is not continuous observation of every external write; authoritative engine checks still guard changes made between UI observations. Rendered AppKit behavior remains outside this harness.

### AS-004 — High: pending async UI requests can replace a working undo session or overlap sheets

**Status:** FIXED — independent jailed AppModel regression PASS, 2026-11-28; Sonnet working tree (AppModel SHA-256 prefix c94cf3af9bba4bbb). S7 implementation committed in a763c8c.


**Evidence:** `AppModel.isBusy:97` excludes `isPlanning` and pending last-run/manual requests. `requestUndoLastRun:330` checks busy **before** launching a Task; each task awaits `lastRun` then unconditionally assigns `undoSession:338`. `confirmUndo:351` only checks the current session phase. `present:285` checks only `planSession`, not undo/editor or a request generation. Manual entry points likewise do not reserve pending state before awaiting.

**Adversarial schedule:** Issue two Undo Last Run requests before either `lastRun` returns. First response creates the confirmation; confirm it, entering `.working`. The second response then replaces that working session with a new `.confirm`, making another confirm possible while undo is already in flight. Separately, start rule planning, request undo while it awaits, then complete both: both `planSession` and `undoSession` can be non-nil. No second window is required; menu/key repetition suffices for the pending-request race. This does not assert that normal double-clicking Apply bypasses its synchronous phase guard.

**Fix for sonnet:** Reserve a single action state synchronously before any await; include planning/manual/last-run lookup in busy. Give requests and sessions generation IDs, discard outdated completions, require the intended session ID when applying/confirming, and never replace a working session. Disable conflicting menu commands as well as buttons. Engine-side serialization remains required independently.

### AS-005 — High: quitting releases access and terminates without waiting for active mutation work

**Status:** FIXED — independent jailed AppModel regression PASS, 2026-11-28; Sonnet working tree (AppModel SHA-256 prefix c94cf3af9bba4bbb). S7 implementation committed in a763c8c.


**Evidence:** `AppModel.shutdown:114` calls `applyTask?.cancel()` then immediately `roots.stopAccessingAll()`, without awaiting `applyTask.value`. Undo tasks at :354 are not retained at all. `SquaredAwayFilesApp.applicationShouldTerminate:43` approves termination as soon as that shutdown returns.

**Impact:** Cancel is cooperative. A live copy, Trash move, journal checkpoint or undo can still be running when scoped access is revoked and the process exits. This converts an ordinary user Quit into an avoidable recovery/crash boundary, and makes the UI cancellation claim stronger than its actual coordination.

**Fix for sonnet:** Retain both mutation tasks; request cancellation, await their safe completion/checkpoint, then stop scoped access and approve termination. Keep the app alive with a stopping state while the engine reaches a safe boundary; if forced quit is offered, disclose that recovery is required. Do not invent a timeout that implies cancellation finished.

### AS-006 — Medium: “Undo This Run” resolves a different run by recency

**Status:** FIXED — independent jailed AppModel regression PASS, 2026-11-28; Sonnet working tree (AppModel SHA-256 prefix c94cf3af9bba4bbb). S7 implementation committed in a763c8c.


**Evidence:** `PlanSheet.swift:196` displays Undo This Run for `run`, but passes no run identity. `AppModel.undoFromResult:346` closes that result and calls `requestUndoLastRun`, which reloads whichever run is now most recent.

**Impact:** With another engine/process or a delayed competing run, the action offers to reverse different work. The subsequent confirmation does show the loaded run, so this is a wrong-target handoff rather than silent undo without confirmation.

**Fix for sonnet:** Pass the displayed `OperationRun.id` (or the immutable displayed run) into the undo-request method and load/validate that exact persisted run. Keep Undo Last Run as a separate recency-based action.

### AS-007 — High before live integration: manual previews use a second, weaker path policy

**Status:** FIXED — source verified in 00b3c97; ManualPlanBuilder removed and all three manual actions route through planner.plan(manual:roots:).


**Evidence:** `ManualPlanBuilder.swift:64` checks grants with lexical `standardizedFileURL` and `hasPrefix`; :50 checks collisions/protection without canonical parent identity; rename never runs the destination grant check used by move. :32 skips placeholder checking for Trash. `AppModel.swift:258` creates this app builder instead of using `engine.planner`.

**Impact:** A folder replaced by a symlink can produce an apparently safe manual move preview whose destination resolves outside the grant. Fixing core `ProtectedPaths` does not fix this separately compiled app `ProtectedPaths` helper in `Mocks/MockEngine.swift:339`. The visible preview exists, but its blockers can disagree with the rule planner and the eventual live applier. No current real-file mutation is claimed.

**Fix for sonnet/Friday:** Accept the existing manual-planning API proposal; route rename/drop/Trash through it, preserve fresh identity evidence, and retire app-owned safety decisions. Until then keep real manual mutations disabled or require live apply to reject unissued plans. Explicitly decide the placeholder Trash policy instead of bypassing the common blocker implicitly.

### AS-008 — High: apply keeps acting on a root revoked during the run

**Status:** FIXED — f7f9571, independently reverified in the jailed 11-test plan/identity batch on 2026-11-28. The original reproduction against 19745c8 is preserved below.

**Owner:** opus. **Where:** `Sources/SquaredAwayCore/PlanApplier.swift:36` constructs `SafetyGate(grantedRoots: await grantedRoots())` once, outside the operation loop; `:46` passes that stale gate to every step. `Sources/SquaredAwayCore/OperationUndoer.swift:35` uses the same once-per-run pattern (source observation; concurrent undo revocation not yet reproduced).

**Regression:** `PlanAuthoritySafetyTests.removingRootDuringRunPreventsTheNextMutation`. An engine-issued preview renames two files inside its unique jailed fixture. The progress callback pauses after the first rename; the test awaits `roots.removeRoot` before releasing the second step. The second entry is **done**, the original second source is gone, and its destination exists. Three safety assertions fail. No real folder is used. The latch is bounded to avoid a hung engine stranding the suite.

**Impact:** Explicit revocation does not take effect for subsequent changes in an already-running batch, contrary to the approved API requirement that current grants be checked immediately before each operation. The snapshot also survives the awaits for durable journal writes. This is an authorization failure; this reproduction establishes an unexpected rename, not permanent data loss.

**Suggested fix:** Fetch current grants within each operation boundary and fail closed if the source or destination is no longer granted. Apply equivalent checks to every undo entry and created-folder cleanup. If a revoke can race between the final check and mutation, coordinate grant revocation with active mutation ownership or otherwise define a linearizable boundary. Do not rely on the UI to prevent callers from revoking a grant. Keep the regression red until the engine changes.

## A4 jailed verification and A5 live evidence — 2026-11-28

- `scripts/check.sh --self-test`: PASS. macOS write-jail canaries: PASS. Nested sandbox installation under the agent sandbox fails with EPERM and the wrapper refuses to execute tests; approved outside-agent execution installs the test jail successfully.
- Release builds and debug/network binary tripwires PASS in the observed full runs. Concurrent edits make these mixed runs ineligible as final release evidence; the fingerprint gate catches that.
- Live safety declarations: **78 total, 73 passed, 1 failed (AS-008), 4 skipped**. Two skips are subprocess entry points exercised by parent tests; two are real cross-volume tests with no second device configured. The latter remain a coverage blocker. All prior ordinary live scenarios pass after correcting fixture URL comparisons to compare canonical paths instead of trailing-slash-sensitive URL values.
- Actual AppModel: **7 tests, 3 pass, 4 fail** (AS-004/005/006, five assertions), executed inside the jail.
- Core and security suites were compiled and attempted inside the jail. Their temp helpers still selected Foundation's normal temp directory, which macOS correctly refused. Their owners must adopt `SQUAREDAWAY_TEST_TEMP_ROOT`; the security live gate was still off in this snapshot. These failures are not engine defects and do not justify allowing the entire user temp folder.
- Source review confirms Mythos's existing SEC-007 path-based Trash/tag window, SEC-020 missing fullfsync, SEC-021 recovery/liveness and SEC-025 undo-journal window; these are cross-referenced rather than duplicated. AS-008 is independently added above.
- Work remains UNCOMMITTED for Friday. Mythos reviews the jail; Opus owns the proposed team-runner hook.

### Subsequent A4/A5 observations

The final full run picked up Mythos's newly enabled live suite and explicit temp helper. It reported 90 declarations and 24 issues, including a five-minute deep-tree limit and missing child-log artifacts; the overall suite returned after 396.8 seconds but wrapper cleanup then stalled. Only the verified check-owned process group was terminated. The owned leftover fixture is `/private/tmp/SquaredAway-write-jail-g01oi0yx`; do not remove arbitrary temp roots. Mythos received the log path. The wrapper now bounds cleanup at 15 seconds; check bounds each test process group at 900 seconds. Those changes passed the parser and kernel-canary self-tests; no broad rerun is claimed.

A subsequent targeted jailed AppModel run has **9 declarations: 8 pass, 1 fails**. Both apply-shutdown and undo-shutdown now retain access until the controlled work completes; overlapping request and exact-result undo regressions pass. AS-004/005/006 are closed against the inspected working tree, and the new same-path source-replacement case keeps AS-003 open.

Final targeted app retest: **9/9 PASS** after the snapshot-signature fix. AS-003 is now verified fixed against the working tree; AS-004/005/006 map to a763c8c. The full release gate remains blocked by AS-008 and the independently maintained security findings and coverage gaps.

## Phase 2 — file integrity and reliability review (2026-11-28)

Scope: the app's own move/rename/tag/Trash bookkeeping, durable ordering, interrupted-run reporting, undo identity and one-run lock. The latest chief instruction reserves the separate security test directory and review to Mythos; no further inspection of those files is part of this pass. Baseline: journal/recovery 9491444 plus per-step grant fix f7f9571 and jailed team runner f039ef8. Tests below use only newly created jail fixtures.

### AS-009 — Medium: partial undo is marked fully undone and disappears from the app's retry path

**Status:** FIXED — 853f7dc, independently reverified in the jailed recovery batch. Original reproduction: `RecoveryReliabilityTests.partialUndoRemainsAvailableForRetry` in the jailed runner.

**Owner:** opus. **Where:** `OperationUndoer.swift:64` always calls `markRunUndone`; `OperationLog.swift:275` unconditionally sets `is_undone=1`.

**Reproduction:** Apply two renames, then create a new file at one original name. Undo correctly restores one file and skips the collision, preserving both versions. However, `lastRun()` returns `isUndone == true` while an entry is still `.done`. The app's Undo Last Run refuses such a run as already undone. The regression resolves the collision and proves an explicit retry by stored ID still restores the remaining file; the false aggregate flag is what blocks the normal app path. One failed assertion.

**Impact:** No bytes are lost by this reproduction. A partially reversed run is falsely presented as fully reversed, hiding a valid retry and leaving files in their organized locations.

**Suggested fix:** Derive aggregate undo completion from persisted entry states, not the fact that an undo attempt finished. Keep the run available while any reversible or unresolved entry remains; report partial success consistently.

### AS-010 — High: closing a run as needsRecovery prevents reconciliation of a completed file move

**Status:** FIXED — 853f7dc, independently reverified in the jailed recovery batch. Original reproduction: `RecoveryReliabilityTests.finishedNeedsRecoveryRunReconcilesStartedMove` in the jailed runner.

**Owner:** opus. **Where:** `PlanApplier.swift:52-57` attempts `finishRun(...needsRecovery)` after a journal write error; `OperationLog.swift:258-260` makes the run `finished`; `recoverInterrupted` at `OperationLog.swift:349` considers only `state='running'` for started/pending apply entries. `OperationUndoer.swift:59-60` ignores their public pending state.

**Reproduction:** Seed the exact persisted boundary using real OperationLog calls: write intent, mark the rename started, perform the fixture rename, then close the run as needsRecovery. A fresh engine reads it. Despite the original identity being present at the recorded destination, the entry stays pending; undo restores zero files and leaves the source absent. Three failed assertions. This deterministically models the boundary after a completion write fails and the later finishRun write succeeds; it does not claim to inject a hardware or SQLite failure.

**Impact:** A successfully moved file loses automatic undo/reconciliation even though the journal contains enough identity and path information. The file remains intact at its destination; this is recovery failure, not demonstrated permanent byte loss.

**Suggested fix:** Reconcile unresolved apply entries under the lease even when their run was closed as needsRecovery, or leave those runs recoverable until every entry reaches an honest terminal state. Do not expose pending entries as a finished and fully undone operation. Preserve uncertainty when the filesystem cannot establish the result.

### AS-011 — Medium: interrupted cross-volume undo is marked complete before the remaining copy is handled

**Status:** FIXED — 853f7dc, independently reverified in the jailed recovery batch. Original reproduction: `RecoveryReliabilityTests.interruptedCrossVolumeUndoKeepsOutstandingCopyVisible` in the jailed runner.

**Owner:** opus. **Where:** `Recovery.swift:80` returns `.undone` whenever the original is at fromPath. `OperationUndoer.reverseCrossVolume` restores that original before calling `trashCopyIfOurs`, so a process exit between those two actions leaves the verified copy too.

**Reproduction:** Construct the recovery checkpoint with the original back at its source and its recorded copy still at the destination, then settle the `.undoing`, crossVolume entry. It is classified `.undone`; later undo ignores it. The test is a recovery-state unit fixture on one filesystem, not a claim of full physical two-volume coverage. Both copies are intact. One failed assertion.

**Impact:** The journal forgets the remaining copy and reports completed undo even though the pre-run layout has not been restored. This is duplicated files and false completion, not permanent data loss.

**Suggested fix:** Model original restoration and copy disposition separately. Only mark the entry undone when all required stages are settled; otherwise retain a resumable or needsRecovery state without moving an unverified object.

### Positive evidence and review limits

- `interruptedTrashWithUnknownLocationReportsUncertainty` PASS: missing destination-location evidence becomes needsRecovery and leaves the retained fixture contents untouched. This is a state-boundary test; the existing Trash integration test covers actual Trash and undo. The interval between Trash succeeding and its resulting path being durably recorded still requires honest uncertainty when lookup is unavailable.
- `processExitReleasesMutationLease` PASS: a child process holds the same journal lease, the parent gets typed busy, the child exits via _exit without Swift defers, then the parent can acquire the lease. No real user paths are supplied.
- `PlanApplier` writes the full intended entry list before mutation; per-step started records precede the move/tag/Trash calls. `OperationUndoer` writes undoing before each reverse operation. `RulePlanner` produces snapshots and registered previews without mutating the fixture. These ordering observations do not prove power-loss durability or close AS-010.
- Initial new batch: five correctness tests ran, two PASS and three FAIL (five assertions); one child entry point is skipped in the parent runner and executed by its lock test. Engine sources are unchanged by Astra. New work is UNCOMMITTED for Friday.

Independent recheck after 853f7dc: seven recovery/lock correctness tests PASS; one child entry point is skipped by the parent run and exercised by its process-lock test. Added interrupted case-only rename (recorded temp location restores the original inode) and interrupted tag completion (undo removes only the added tag, preserving earlier tags and contents); both PASS. Evidence: `.build/local/recovery-reliability.log` (subsequent focused runs replace that log).

### AS-012 — Medium: a locked copy prevents cleanup, but undo reports success and marks the entry undone

**Status:** FIXED — 15187bd, independently verified by Fable on 2026-11-28: `copyCleanupFailureIsReportedInsteadOfCompletingUndo` PASS in the full jailed suite (`.build/local/fable-safety-full.log`) and again in a focused run. New `copyCleanupRetryAfterUnlockFinishesWithoutRepeatingRestore` PASS: after the lock is lifted a second undo trashes only the copy (into the test-owned disk image's Trash), the original keeps its inode and bytes, and the run becomes undone. Originally reproduced after 853f7dc.

**Owner:** opus. **Where:** `OperationUndoer.reverseCrossVolume` calls `trashCopyIfOurs` and returns success; `trashCopyIfOurs` suppresses the Trash error with `try?`. The outer undo then increments restored and marks the entry undone.

**Reproduction:** Seed a valid post-copy checkpoint in the real journal: the original is still in place and a recorded verified copy remains. Lock only that disposable copy using UF_IMMUTABLE, then call the live undoer. Both files remain intact; undo nevertheless reports one restored/no skipped and persists `isUndone=true`. The regression expects an incomplete, retryable result and fails two assertions. The lock flag is cleared in defer and the jail fixture cleans up normally. This is a journal-stage correctness fixture on one filesystem; it does not claim to perform a two-volume transfer.

**Impact:** Ordinary locked-file or permission errors silently leave duplicate files while the app reports completed undo and hides retry. No bytes were deleted in the reproduction. This is distinct from AS-011's interrupted-state classification, which now passes.

**Suggested fix:** Propagate a failed required copy cleanup as an incomplete undo, with the copy path and reason retained. Only mark the entry undone after both original restoration and required copy disposition complete. A retry after unlocking must be able to finish the outstanding cleanup without repeating a completed restoration.

### Phase 2 source review map

| File | Correctness checks and result |
| --- | --- |
| PlanApplier.swift | Full intent precedes steps; current grants reloaded per step (AS-008 fixed); cancelled runs return cancelled; journal-error closure led to AS-010, fixed and reverified. Existing live tests cover move/rename/tag/Trash, same-file checks and cancelled runs. |
| OperationUndoer.swift | Uses persisted entries by run ID, reverses order, journals undoing before mutation; partial aggregate state led to AS-009 (fixed). Required copy cleanup still suppresses errors (AS-012 open). |
| OperationLog.swift | Transactions persist intent and per-entry state; idle recovery uses the mutation lease. Finished-needsRecovery entries now reconcile (AS-010 fixed). Power-loss behavior is not proved by these CLI checkpoints. |
| Recovery.swift | Recorded case-rename temporary location restores the same inode; interrupted tag undo preserves earlier tags; unknown Trash location reports needsRecovery. Cross-volume residual-copy classification fixed by AS-011. |
| MutationLease.swift | Independent child/parent test proves typed busy while held and acquisition after abrupt holder exit. This tests one shared support directory, not every possible filesystem implementation. |
| RulePlanner.swift | First-match/top-level behavior and shared validation reviewed; registered source snapshots and conflict handling exercised by the existing suite; planner purity snapshots pass. No new file-loss finding established in this file. |

Final complete Astra run for this pass: **87 declarations: 81 PASS, AS-012 FAIL, five explicit skips** (three child entry points exercised by parents; two optional second-volume cases). Evidence is retained in `.build/local/astra-correctness-full.log`. The scoped core run has 99 passes/one fixture-creation failure; app-model probes have 9/9 passes. No full all-team green check is claimed under the latest scope restriction.

## Phase 3 — Fable (standing in for Astra), 2026-11-28

Baseline: HEAD 9e290eb (Astra's `PersistenceCorrectnessTests.swift` committed as found). Full jailed safety suite at that point: **96 tests, 93 PASS, 3 FAIL** (the three findings below; one of them was found by Astra's uncommitted file and never read). Log: `.build/local/fable-safety-full.log`.

### Review of the newest engine commits

| Commit | Question | Result |
| --- | --- | --- |
| 15187bd copy/flush/verify | Can a copy be trusted before it is complete, or cleanup failure hide? | copyfile EXCL+NOFOLLOW into `.arbor-partial-<run>-<entry>`, F_FULLFSYNC per file and folder, recursive compare of type, bytes, link text and the original's xattrs before rename and Trash. Undo now throws when the copy cannot be trashed (AS-012 fixed, retry verified). `copiedFolderRetainsFilesLinksAndMetadata` PASS. Limits: ACLs and file flags are not compared; if `listxattr` fails on the original the xattr check passes vacuously (suspected Low, no reproduction). |
| 338d0ac regex budget | Can a slow pattern make a rule silently skip files? | **No.** A per-name timeout and the per-plan budget both throw `invalidRule` naming the rule, and `RulePlanner.swift:37` propagates it with `try`, so the whole preview fails visibly. `exhaustedRegexBudgetReportsTheRuleInsteadOfReturningNoMatch` and `ordinaryRegexPreviewIncludesEveryMatchingFile` (50/50 files) PASS. The budget is wall-clock: on a very loaded machine an ordinary pattern could fail a preview (a loud false failure, not a skip). |
| af43b63 no-materialize | Does anything now fail or skip silently? | Apply and undo call `requireSafeProcess()` first and refuse with a typed error. Local files rename and undo normally; a stub is blocked with a message. `noMaterializePolicyAllowsLocalFileWorkAndExplainsPlaceholderSkip` PASS. **Not testable here:** a real dataless file inside a folder moved cross-volume (the copy should now fail and keep the source); needs a real iCloud fixture. |

### AS-013 — Medium: a root removed by another instance stays granted after reload

**Severity reason:** the engine keeps write authority over a folder the user removed, but only with two instances (or two `RootAccess` objects) on one support folder, and the app's own list no longer shows it.

**Status:** FIXED — d5bac42, verified by Fable 2026-11-28: `reloadingRemovedRootClearsTheActiveRootCache` PASS in the full jailed suite (100/100); diff read: every active ID not re-granted in the current restore is stopped. **Owner:** sonnet (`RootAccess.swift`), opus reviews. **Where (original):** `Sources/SquaredAwayCore/RootAccess.swift:93-138`: `restoreRoots()` activates every stored root but never stops an active root that is no longer stored; `currentRoots()` (:145), the planner's and applier's grant set, still returns it. The unresolvable branch (:102) also leaves a previously active root active.

**Failing test:** `PersistenceCorrectnessTests.reloadingRemovedRootClearsTheActiveRootCache`. Instance A adds a fixture root, instance B removes it, A reloads: `restoreRoots()` returns `[]` but `currentRoots()` is non-empty.

**Impact:** a preview held by A before the reload, or any caller, can still change files in a folder the user removed, until A quits.

**Fix:** at the end of `restoreRoots()`, stop access for every active ID that is not in the granted result (removed, dropped or unresolvable), so `currentRoots()` always equals the returned list.

### AS-014 — Low: an unreadable rules folder is reported as "no saved rule sets"

**Severity reason:** no user file is touched and the saved rules stay intact on disk, but the user is told they have none.

**Status:** FIXED — d5bac42, verified by Fable 2026-11-28: `unreadableRulesDirectoryReportsAnError` PASS; only ENOENT now means "nothing saved". **Owner:** sonnet (`RuleSetStore.swift`). **Where (original):** `Sources/SquaredAwayCore/RuleSetStore.swift:41-42`: `catch { return [] }` treats every directory error (EACCES, EIO, not a directory) like "nothing saved yet".

**Failing test:** `PersistenceCorrectnessTests.unreadableRulesDirectoryReportsAnError` (folder mode 0, load returns 0 sets with no error).

**Fix:** return `[]` only for ENOENT; throw `invalidRuleSet`/a storage error otherwise so the app can say "your rules could not be read".

### AS-015 — Low: leftover temp files can hide every saved rule set

**Severity reason:** needs many interrupted saves; no data is lost, rules silently vanish from the list.

**Status:** FIXED — d5bac42, verified by Fable 2026-11-28: `leftoverTemporaryFilesDoNotHideSavedRules` PASS; names are filtered before the cap, and the store sweeps only its own hour-old `.<uuid>.json.tmp-<uuid>` regular files. **Owner:** sonnet. **Where (original):** `RuleSetStore.swift:44` caps the listing with `names.sorted().prefix(maximumStoredFiles)` **before** filtering valid names. Atomic-write temps (`RootAccess.swift:371`, `.<id>.json.tmp-<uuid>`) are never swept and sort before every hex file name.

**Failing test:** `PersistenceCorrectnessTests.leftoverTemporaryFilesDoNotHideSavedRules` (1,000 hidden leftovers, one valid saved set; loadAll returns `[]`).

**Fix:** filter to valid `<uuid>.json` names first, then apply the cap (and report when it truncates). Optionally remove the store's own stale `.tmp-` files at load.

### AS-016 — Medium: the identity re-check runs before the journal write, not immediately before the change

**Severity reason:** a file the user never previewed is moved and reported done, contrary to `sourceChanged`. It takes a concurrent replacement at the same name (an app's atomic save does exactly this), and nothing is overwritten or lost; undo moves it back.

**Status:** FIXED for source identity — b5a4576, verified by Fable 2026-11-28: `sourceReplacedWhileStartIsJournaledIsNotMoved` PASS; diff read: `requireSameSource()` runs after `onStart` in all three move paths and `verifiedTarget` runs again after `markStarted` for Trash and tag, with no await before the syscall. The grant half of this finding is NOT fixed and continues as AS-017. **Owner:** opus. **Where (original):** `Sources/SquaredAwayCore/FileOps.swift:223-228` (Mover re-checks source identity and grant) then `:235` `await onCreatedFolder` and `:253/:261` `await onStart`. Each is a journal transaction with full fsync, and only after them does `renameSource` rename **by name** in the folder. `PlanApplier.swift:119-121`: the Trash step runs `verifiedTarget` and then `await log.markStarted`, then `FileOps.trash(target)` by path. A grant revoked during that await is also not seen (residual of AS-008).

**Failing test:** `CheckToChangeWindowTests.sourceReplacedWhileStartIsJournaledIsNotMoved`. A second SQLite connection holds `BEGIN IMMEDIATE` on the fixture journal, so the engine's start write blocks after the re-check. The test renames the previewed `a.txt` aside and writes a different file at `a.txt`, then releases. Result: the replacement is at `b.txt`, `a.txt` is gone, outcome `.done` (three failed assertions). The previewed original is untouched at its parked name. Deterministic, fixture-only, nothing trashed.

**Impact:** moves and renames act on whatever holds the name when the journal write returns. For Trash (same ordering, by source reading, not run: it would reach a Trash) the replacement goes to the Trash and the entry becomes needsRecovery, so the user has to fetch it by hand. This window is a journal fsync, milliseconds and longer under load, not the "last microseconds" SEC-042 describes.

**Fix:** journal the start first (it already records the original identity), then build a fresh gate and re-check identity and grants, then make the change with no `await` in between. On a failed re-check, finish the entry as skipped/sourceChanged; recovery already settles a started entry whose original never left. Apply the same order to created-folder recording and the cross-volume source-Trash step.

**Undo is not affected (source reading):** `OperationUndoer.swift:45` journals `undoing` before calling `Mover.move`, whose hooks are no-ops in undo, so its identity re-check sits directly before the rename. The fix should keep undo this way.

### AS-017 — Low: a folder removed during the journal start write is still acted on for that one step

**Severity reason:** one in-flight step at most (the next step re-reads grants, AS-008), and it needs a removal to land inside a journal write; nothing is overwritten and undo works. It is still a change in a folder the user had already removed.

**Status:** FIXED — dcc0962 (apply: moves, Trash, tag) and 074881d (undo), verified by Fable 2026-11-28 01:44: `rootRemovedWhileStartIsJournaledIsNotActedOn` PASS in the full jailed suite (108/108); diffs read. The fix introduced an ordering slip inside the Mover, tracked separately as AS-020. **Owner:** opus. **Where (original):** `PlanApplier.swift:49` builds the gate before the step; after `onStart`/`markStarted` returns, b5a4576 re-checks identity but against the same gate (`verifiedTarget(source, gate: gate)`, `Mover.gate`), so grants are not read again.

**Failing test:** `CheckToChangeWindowTests.rootRemovedWhileStartIsJournaledIsNotActedOn`. With the journal write lock held, the test removes the fixture root through `engine.roots.removeRoot`, then releases. Result: outcome `.done`, the folder now holds `b.txt` instead of `a.txt` (three failed assertions).

**Undo has the same ordering (source reading, not run):** `OperationUndoer.swift:43-45` builds the gate, then awaits `markUndoing`, then reverses. Undo's identity re-check is immediate (see AS-016), but its grant check uses the gate from before that write.

**Fix:** after each journal write, re-read `grantedRoots()` and check source and destination against that fresh set together with the identity re-check (for example pass the applier's grant closure into the Mover and call it in `requireSameSource`). In undo, build the gate after `markUndoing`.

**Also reviewed, no finding:** `trashEmptyCreatedFolders` (`OperationUndoer.swift:150-160`) only trashes a folder the run created when it is still the same folder, still granted, not protected and empty apart from `.DS_Store`; it uses the Trash, not removal, with no await between the emptiness check and the call.

### AS-018 — Low: a failed journal write after the cross-volume Trash step is reported as "the original is still at…"

**Severity reason:** the user is told the wrong place for their file and the journal loses the Trash location, but nothing is lost (verified copy at the destination, original intact in the Trash) and it needs a journal write to fail at one specific call.

**Status:** FIXED — dcc0962, verified by Fable 2026-11-28 01:44: `failedTrashLocationWriteIsNotReportedAsOriginalStillInPlace` PASS in the full jailed suite, and the run did not print its "lost the race" note, so the journal write did fail and the run came back needsRecovery without the false sentence. Diff read: the journal write is outside the Trash `catch`. **Owner:** opus. **Where (original):** `Sources/SquaredAwayCore/FileOps.swift:294-299`. One `do/catch` wraps both `FileOps.trash(srcReal)` and `try await onSourceTrashed(trashed)` (the journal write of the Trash path). Any error from the journal write is caught there and turned into the note "Copied and verified; the original could not be moved to the Trash and is still at …", and the entry is then finished `.done`.

**Failing test:** `JournalFailureHonestyTests.failedTrashLocationWriteIsNotReportedAsOriginalStillInPlace`. A real two-volume move on test-owned disk images; a second SQLite connection takes the journal write lock the moment the copy gets its final name and holds it past the engine's 5 s busy timeout. Observed: the original is gone from its folder (it is in the image's Trash), `sourceTrashPath` is nil, run `.completed`, entry `.done`, and the message says the original "is still at" its old path (two failed assertions). Timing-dependent by design: if the lock loses the race the test prints a note and proves nothing; it won on the first run here.

**Impact:** a false statement about where the file is, and undo no longer knows the original is in the Trash (by source reading it would copy the file back from the destination and leave the original in the Trash as a second copy; not run). It also breaks the engine's own rule that losing the log stops the run.

**Fix:** catch only the Trash failure for the "still at" note. Let an `operationLog` error from `onSourceTrashed` propagate (the run becomes needsRecovery), or finish the entry as needsRecovery with the Trash path in its message.

### AS-019 — Low: a rule preview silently leaves out a matched file it cannot act on

**Severity reason:** nothing on disk changes and the file is safe, but the preview does not tell the user that a file their rule matched was skipped, or why.

**Status:** FIXED — 32de317 (with the chief's `cannotApply(reason:)` in API.swift, d6c700f), verified by Fable 2026-11-28 01:44: `matchedItemWithImpossibleNameIsShownBlockedNotDropped` PASS; diff read: both planners keep the item, blocked, with the reason, and the case is in `isBlocking`. The manual planner now returns a blocked item where it used to throw; the older tests that accepted either still pass. **Owner:** opus (planner), chief. **Where (original):** `Sources/SquaredAwayCore/RulePlanner.swift:41`, `guard verdict.refusal == nil else { continue }`. Refusals come from `SafetyGate.swift:79, 82, 125, 143` (unusable tag, tag on a link or special file, new name over 255 bytes, special file to another disk). The manual planner throws for the same cases, so only rule previews drop items.

**Failing test:** `PlanConflictSafetyTests.matchedItemWithImpossibleNameIsShownBlockedNotDropped`. Two `.txt` files match a rename rule `{name}-sorted.{ext}`; one has a 254-byte name, so its new name would be too long. The preview shows 1 item, not 2 (two failed assertions).

**Fix:** keep the item in the preview with a blocking issue that carries the refusal sentence (proposed `case cannotApply(reason: String)`), so it is listed as Skipped with its reason.

### AS-020 — Low: in the Mover the identity re-check runs before the await that fetches grants

**Severity reason:** it reopens the AS-016 gap, but only as wide as one await on the folder-access actor (normally microseconds); nothing is overwritten and undo works.

**Status:** FIXED — 711c28f (Mover) and d4203ca (Trash, tag), verified by Fable 2026-11-28: `identityIsCheckedAfterTheLastAwaitBeforeTheRename` PASS in a jailed run with the other window tests (8/8); diff read: the grant read is now the last await and the identity check follows it with no suspension point before the syscall. **Owner:** opus. **Where (original):** `Sources/SquaredAwayCore/FileOps.swift:253-264`, `requireStillAllowed` (added in dcc0962): identity check at :254-257, then `await currentGrants()` at :259, then the rename or copy. The Trash and tag paths in `PlanApplier.swift` have the right order (grants awaited first, identity checked last).

**Failing test:** `CheckToChangeWindowTests.identityIsCheckedAfterTheLastAwaitBeforeTheRename`. No timing: the test's grants closure swaps `a.txt` for a different file while the Mover awaits it. Result: the never-checked replacement is at `b.txt` (two failed assertions).

**Fix:** in `requireStillAllowed`, fetch the grants first and do the identity check last, with no await between it and the syscall.

### AS-021 — Medium: a run cut short by Quit, a crash or power loss is never reported

**Severity reason:** no file is lost and undo still works, but a half-done run is invisible unless the user thinks to press Undo, and Quit cancels a running apply without asking.

**Status:** FIXED — 5cac8ca, verified by Fable 2026-11-28: app-model probes `launchReadsTheLastRun` and the new `launchReportsOnlyARunThatDidNotFinish` (cancelled and needsRecovery are reported, completed is not) PASS; diff read: `start()` now calls `checkLastRun()` (reads the newest runs, which settles interrupted work, and sets `interruptedRun` unless already shown), and `applicationShouldTerminate` asks before quitting during an apply or undo. Sonnet's `docs/screenshots/09-interrupted-run-banner.png` shows the banner after a hard kill (270 of 4,000 done); that run is Sonnet's evidence, not mine. Not verified by me: the rendered banner and the quit alert in a live window. Residual, Low, no ID: if the journal cannot be read at launch the check is skipped silently (`try?`); Undo then reports the error. **Owner:** sonnet (app). **Where (original):** `Sources/SquaredAwayFiles/Model/AppModel.swift:184-204`: `start()` restores folders and rules and never asks the engine about the last run. The only journal read in the app is `requestUndoLastRun` (:555-558). `SquaredAwayFilesApp.swift:48-54` -> `shutdown()` (`AppModel.swift:245-253`) cancels a running apply with no confirmation; the engine returns a `.cancelled` run, and the app exits before the user can see it.

**Failing test:** `AppModelSafetyTests.launchReadsTheLastRun` (app-model probes): after `start()` the probe engine has had zero journal reads.

**Impact:** after Cmd-Q during a long apply, a crash or a power cut, the next launch looks normal while some files moved and others did not. By source reading (not run): the engine settles interrupted work only when the journal is read or before the next apply or undo (`OperationLog.swift:341-353`), so until then a file caught in the middle of a case-only rename can stay under its hidden temporary name `.arbor-case-<run>-<entry>`.

**Fix:** in `start()`, after the folders are restored, read the last run (this also settles interrupted work under the lease) and show a banner when the newest run did not complete and was not already shown to the user: how many changes were made, with Review and Undo. Before quitting during an apply, ask first.

### AS-022 — Low: opening and saving a rule trims spaces out of its conditions

**Severity reason:** the rule matches more files than before with no edit by the user (worse with a Trash action), but every item still appears in the preview.

**Status:** FIXED — 5cac8ca, verified by Fable 2026-11-28: `uneditedConditionSurvivesTheEditorExactly` PASS (5/5 cases); diff read: an unedited stored text is kept exactly, only text the user changed is trimmed. **Owner:** sonnet. **Where (original):** `Sources/SquaredAwayFiles/Model/RuleDrafts.swift:78-88`: `condition` trims the text of "name contains", "name matches pattern" and "has tag". The engine matches spaces as written (`RuleValidator.swift:113, 158`).

**Failing test:** `AppModelSafetyTests.uneditedConditionSurvivesTheEditorExactly`: `nameContains(" copy")` comes back as `nameContains("copy")`, which also matches `copyright.pdf`; same for `"copy "` and the pattern `" draft*"` (3 of 5 cases fail).

**Fix:** keep the text as stored; trim only what the user types into an empty field, or reject leading and trailing spaces with a message.

### AS-023 — Low: the rule editor accepts numbers that crash the app on save

**Severity reason:** no file is at risk (the editor is a sheet, so no run is in flight); the app would quit and unsaved rule edits would be lost. The crash itself is by source reading, not run.

**Status:** FIXED — 5cac8ca, verified by Fable 2026-11-28: `absurdNumbersAreRefusedBeforeConversion` PASS (4/4 kinds); diff read: validation refuses non-finite and oversized values and the conversions clamp before `Int64(...)`/`Int(...)`. **Owner:** sonnet. **Where (original):** `RuleDrafts.swift:84-87`: `Int64(number * Double(unit.rawValue))` and `Int(number)` trap in Swift for values outside the integer range; `validationError` (:102-105) only rejects negatives.

**Failing test:** `AppModelSafetyTests.absurdNumbersAreRefusedBeforeConversion`: a size or day count of 1e30 passes validation for all four kinds. The test checks validation only and never performs the conversion.

**Fix:** reject values above a sane limit in `validationError` (the engine's own limits), and convert with a checked initializer.

### AS-024 — Low: after "Check Again", the undo confirmation lists fewer changes than undo will reverse

**Severity reason:** the user confirms a shorter list than what is then reversed. Everything reversed belongs to that same run and nothing is overwritten, and it only arises after a run that ended uncertain plus a "Check Again" that settled more steps.

**Status:** FIXED — 5dd7ec7, verified by Fable 2026-11-28 06:21: `undoAfterCheckAgainListsWhatTheJournalNowHolds` PASS, app-model probes 14/14; diff read: the sheet re-reads the run by id after "Check Again", and undo from the recovery sheet and from the launch banner re-reads it right before the confirmation opens. Residual, no ID: if that journal read fails, or the run is older than the newest 25, the older copy is used. Sonnet reports a live check on a real crash (1,745 of 4,000 done, confirmation listed 1,745); that is Sonnet's evidence, not mine. **Owner:** sonnet. **Where (original):** `Sources/SquaredAwayFiles/Model/AppModel.swift:320-324` `undoFromRecovery()` passes `recoverySession.run`, the copy of the run captured when the recovery sheet opened (`RecoverySession.run`, :67-72). `checkRecoveryAgain()` (:306-317) lets the engine settle provable steps in the journal but never refreshes that copy. `UndoSession.restorable` (:63) is built from the copy, while the engine reverses by the stored run id.

**Failing test:** `AppModelSafetyTests.undoAfterCheckAgainListsWhatTheJournalNowHolds` (app-model probes): a run with one done and one needs-recovery step; "Check Again" settles the second in the probe journal; the confirmation then lists 1 change, the journal holds 2.

**Fix:** after `checkAgain` returns, read the run again from the journal (for example from `recentRuns`, by id) and use that for the sheet and for the undo confirmation; do the same before any undo confirmation opened from a copy that may be old.

### AS-025 — Low: the undo preview says a change cannot be put back when undo then puts it back (steps that depend on each other)

**Severity reason:** the confirmation tells the user a wrong thing about their files ("K cannot be put back right now"), and they may decide not to undo because of it. Nothing is lost or overwritten: in every case I produced the preview errs on the careful side, and undo itself is unchanged and correct. I found no case where the preview promises more than undo does; that is not proof there is none.

**Status:** FIXED — de02c94, verified by Fable 2026-11-28 08:00: with the known-issue wrappers removed, both tests below PASS (preview blocks nothing, undo restores 2 of 2), and the two guard tests PASS (`aStepThatDependsOnABlockedReversalStaysBlocked`, `aStepInsideAFolderWhoseRenameCannotBeReversedStaysBlocked`: when the reversal a step depends on is blocked, the step stays blocked and undo skips both). `UndoPreviewSafetyTests` 14 of 14. Diff read (76c2a8d and de02c94 together): the preview carries expected changes forward in an in-memory view; undo passes an empty view, so undo's own lookups are the journal's paths as before, and it still acts only through `Mover.move`, which re-checks at the syscall. The new containment-first check (SEC-050) and the Trash-place check only refuse earlier or more often than before. What the view cannot settle exactly (a place another step frees, a cross-volume copy, another spelling of a changed place) is blocked, so the preview can still be more careful than undo. CORRECTION (08:05): I first wrote here that, by reading, it does not promise more than undo does. That was wrong beyond the carry-forward itself: Mythos showed (SEC-051, Low, 3dfe605) that the preview promises a step that undo then skips when the item or a folder is locked or read-only, because the shared check never asked whether a place may be changed. For the carry-forward alone, Mythos's fuzz test reports 0 over-promises in about 900 runs; that evidence is Mythos's. Found on opus bfe4f63. **Owner:** opus (engine). **Where (original):** `Sources/SquaredAwayCore/UndoPreviewing.swift:18-31`. The preview runs `reversal(of:gate:)` for every entry against the disk as it is now. Undo runs the same check, but one entry at a time, last change first, after the earlier reversals have already changed the disk. When undoing one step is what makes the next one possible, the two disagree.

**Failing tests** (`UndoPreviewSafetyTests`, both take a preview and then run the real undo). Both failed outright when written; they are now wrapped in `withKnownIssue("AS-025 …")` so this Low finding does not turn the suite red (the same way Mythos carries SEC-050). The run prints them as known issues, and when the engine is fixed the wrapper fails on purpose until I remove it:
- `aTaggedFileInsideARenamedFolderPreviewsAsUndoWillAct`, ordinary rules: a folder and a folder inside it are both added; one rule tags `Docs/note.txt`, another renames `Docs`. Apply: 2 of 2 done. Preview: the tag step is blocked ("It is no longer at …/Docs/note.txt"). Undo: restores 2, skips 0, because it renames the folder back first.
- `aTagAndARenameOfTheSameFilePreviewAsUndoWillAct`, a two-step manual plan (tag `a.txt`, rename it to `b.txt`): same result, 1 blocked in the preview, 0 skipped by undo.

**Reach:** the first case needs nested added folders, with the inner one planned first; I tested it at the engine, not through the app's windows. The second cannot be built in the app today (it plans one manual change at a time) but the public API allows it. A chain of renames (`a` to `b`, then `c` to `a`) is refused at planning, so it cannot arise (`aChainOfRenamesPreviewsAsUndoWillAct` passes and records that).

**Fix:** let the preview walk the entries in undo order and carry forward what each reversal it expects to succeed will change (this item will be back at this path, this path will be free), so a later entry is checked against the state undo will actually meet. If that is more than the release should take, the smaller honest fix: when an entry is blocked only because its item or place is one that another entry of the same run is about to change, do not list it as blocked with a flat "cannot"; say it depends on the other change.

### Astra's independent read (2026-11-28 08:48), tested by Fable 09:05: AS-026 to AS-029

Astra, back and read-only, posted four review cases against the undo changes. All four reproduce. Each test is in `Tests/SquaredAwayCoreSafetyTests/UndoPreviewSafetyTests.swift`, failed outright when written, and is now wrapped in `withKnownIssue` so the suite stays green and the wrapper fails on purpose once the engine is fixed. Found after the third green run; that run does not cover them.

### AS-026 — Low: asking for an undo preview can create the journal, or move a damaged journal aside

**Severity reason:** the contract says a preview "writes nothing (not even the journal)". Only the app's own support files are involved, never a user file; and in the app the journal is opened at launch, before any preview can be asked, so the reach is the engine's API.

**Status:** OPEN. **Owner:** opus. **Where:** `Sources/SquaredAwayCore/OperationLog.swift:323` `peekRun` goes through `database()` (:103-125), which creates the Journal folder and database, enables the write-ahead log, and on a damaged file calls `setAside`.

**Failing tests:** `aPreviewOnAnEngineWithNoJournalCreatesNothing` (a preview for an unknown run on an engine that never journaled: answers "no such run" and leaves a new `Journal/operations.sqlite` and `-wal`); `aPreviewDoesNotSetASideADamagedJournal` (the damaged file is renamed to `journal.corrupt-….sqlite` by the preview).

**Fix:** let `peekRun` answer "no such run" when no journal file exists, and open an existing one read-only without the set-aside; or, if that is more than it is worth, say in the contract that the first journal access of a process may create or set aside the journal.

### AS-027 — Low: the preview promises a cross-volume cleanup that a visible lock will refuse

**Severity reason:** the confirmation counts a step as restorable and undo then skips it. Nothing is lost; undo says why and can be repeated (AS-012). A lock flag is visible in advance, so this is not covered by the documented limit.

**Status:** OPEN. **Owner:** opus. **Where:** `Sources/SquaredAwayCore/OperationUndoer.swift:166-168` returns `.trashCopy` without looking at the copy, and :153-158 returns a move "then trash the copy" the same way; the cleanup itself is `trashCopyIfOurs` (:216-221).

**Failing test:** `aLockedCopyThatCannotBeCleanedUpIsNotPromised`: original already back, verified copy locked. Preview blocks 0; undo restores 0 and skips 1 ("could not be moved to the Trash").

**Fix:** in the shared check, when a reversal ends by trashing the copy, apply the same lock and write-access checks to the copy and its folder.

### AS-028 — Medium: undo sends the verified copy to the Trash from a folder that is no longer added

**Severity reason:** the engine acts on a file outside the folders the user has added, every time, not in a race. It is limited to the copy this run made (identity checked), it goes to the Trash and is recoverable, and the original is back; that is why it is not higher.

**Status:** OPEN. **Owner:** opus. **Where:** `Sources/SquaredAwayCore/OperationUndoer.swift:216-221` `trashCopyIfOurs` checks that the copy is the recorded one and never asks whether its folder is still added. The top of `reversal` checks only `fromPath` for these two paths.

**Failing test:** `aCopyInARemovedFolderIsLeftAlone`: original back in added folder A, verified copy in folder B, B added then removed. Preview blocks 0; undo reports restored 1 and the copy is gone from B (into the test image's Trash). This exercises the "original already back" branch. Added 09:15, `afterACrossVolumeMoveACopyInARemovedFolderIsLeftAlone`: the ordinary path, a real cross-volume move between two test images and then the destination folder removed. Undo restores the original from its volume's Trash (restored 1, skipped 0) and then sends the copy to the Trash from the removed folder. So the finding holds on the path every cross-volume undo takes, not only at the AS-012 checkpoint.

**Reach, not established:** in the sandboxed app a removed folder also loses its access grant, so the Trash step may simply fail there and be reported; I have no run that shows it.

**Fix:** before trashing the copy, ask the same containment question as for every other path (`requireInside` on `toPath`), in the shared check so the preview blocks it too; a copy in a removed folder is left alone with "It is outside the folders you added."

### AS-029 — Low: undo refuses to copy a dangling link back across volumes (introduced by 64e523c)

**Severity reason:** undo refuses a step the system allows, so a link stays on the other volume when it could have come back. Nothing is lost. It needs a link whose target cannot be read, moved to another volume, with the original gone from the Trash.

**Status:** OPEN. **Owner:** opus. **Where:** `Sources/SquaredAwayCore/FileOps.swift:135-137` `requireReadable` calls `faccessat(R_OK)`, which follows the link; called from `checkChangeable` (:410) for a copy to another volume. The copy itself never follows links.

**Failing test:** `aDanglingLinkIsCopiedBackAcrossVolumes`: preview blocks 1 and undo skips 1 with "Whether link-… may be changed cannot be checked right now". The same test then shows the refusal is the check's and not the system's: the mover, called without that check as apply uses it, copies the same link back.

**Fix:** ask read access without following the link (`AT_SYMLINK_NOFOLLOW`), or do not ask it for a link.

### Astra's class review R6 to R10 (2026-11-28 09:24), tested by Fable 09:35: AS-030 to AS-035

The question for the whole class: after its last pause and before it acts, does the engine still have authority over the exact object it is about to act on? Tests are in `Tests/SquaredAwayCoreSafetyTests/MoverAuthorityTests.swift`. Each drives the real `Mover` through its own hooks (the points where apply writes the journal), so the outside change happens at a known point; no timing is involved. All are carried as known issues. In live use each needs someone or something else to change the disk or the added folders while one journal write is in progress; a journal write can take long when another connection holds the lock (as AS-016 showed). R5 is Mythos's SEC-053 (recovery), not repeated here.

### AS-030 — Medium: a temporary copy replaced after verification is published, and the original goes to the Trash (R7)

**Severity reason:** the destination name ends up on a file that was never verified and the original is sent to the Trash, while the run reports the step as done. The original is recoverable from the Trash and the verified copy was only moved aside, so nothing is destroyed; it needs another actor in the window. Same class and rating as AS-016.

**Status:** OPEN. **Owner:** opus. **Where:** `Sources/SquaredAwayCore/FileOps.swift:479-482`: the copy's identity is read at :479, `onCopied` is awaited at :480, and :481 renames whatever is at the temporary name by then; :488 trashes the original.

**Failing test:** `aTempReplacedAfterVerificationIsNotPublished` (two test images): inside `onCopied` the verified copy is parked and other bytes are written at the temporary name. Result: the destination name holds "REPLACEMENT", the original is gone from its place, no error.

**Fix:** after the last await, check that the object at the temporary name is still the verified copy (same inode) before the rename; otherwise stop, leave both alone and report.

### AS-031 — Low: a file that already had the temporary name is sent to the Trash when the copy fails (R7, second branch)

**Severity reason:** a file the mover did not make is moved to the Trash. It must carry the exact hidden temporary name of this run and entry, so in practice it is a leftover of the engine's own earlier attempt or a deliberate plant; recoverable.

**Status:** OPEN. **Owner:** opus. **Where:** `FileOps.swift:474-478`: on any copy error, whatever exists at the temporary name is trashed.

**Failing test:** `aTempThatWasThereBeforeIsNotTrashedWhenTheCopyFails`: a file is placed at `.squaredaway-partial-<tag>` first; the copy refuses with "File exists" and the file is then gone from its place.

**Fix:** trash the temporary file only if this attempt created it (remember that the exclusive create succeeded, or compare the inode).

### AS-032 — Low: after the copy is journaled, the mover publishes it and trashes the original without asking the grants again (R6)

**Severity reason:** a folder removed during that one journal write is still acted on for the rest of that one step; the same shape and rating as AS-017.

**Status:** OPEN. **Owner:** opus. **Where:** `FileOps.swift:480-488`: the last grant read is `requireStillAllowed` at :473, before the copy.

**Failing test:** `foldersRemovedWhileTheCopyIsJournaledStopTheMove`: both folders are removed from the grants inside `onCopied`; the copy is still given its name and the original still goes to the Trash.

**Fix:** call the same re-check after `onCopied`, before the rename and before the Trash step.

### AS-033 — Low: destination folders are created before the current grants are asked (R8)

**Severity reason:** empty folders appear in a folder that is no longer added; no file is touched, and the folders are journaled as created by the run.

**Status:** OPEN. **Owner:** opus. **Where:** `FileOps.swift:442` `openOrCreateFolder(…, gate: gate)` uses the gate the mover was built with; the first fresh grant read is after `onStart`.

**Failing test:** `noFolderIsCreatedOnceTheGrantIsGone`: a mover whose current grants are empty refuses the move, and `new/sub` has been created.

**Fix:** ask the current grants before creating any folder, and create only under a grant that is current then.

### AS-034 — Low: a folder relocated outside the added folder during the journal write is still acted on (R10)

**Severity reason:** the file moved is the identity-checked one and ends up in the folder the plan named, but that folder (or the one it came from) is by then outside the added folders, and the journal records a place that is no longer true, so undo cannot find it. Nothing is lost; it needs someone moving a folder during one journal write.

**Status:** OPEN. **Owner:** opus. **Where:** `FileOps.swift:423-436` `requireStillAllowed` compares the paths recorded when the folders were opened; the rename at :465 goes through the open folder handles, wherever those folders are now.

**Failing tests:** `aSourceFolderMovedOutOfTheAddedFolderIsNotActedOn` (the file is taken out of the relocated folder into the added folder) and `aDestinationFolderMovedOutOfTheAddedFolderGetsNothing` (the file follows the relocated folder out of the added folder). In both the bytes exist exactly once.

**Fix:** after the last await, ask each open folder handle where it is now (`F_GETPATH`) and require that place to be granted, not the recorded path.

### Astra's second-vendor read of 0d432c9 (2026-11-28 13:57), tested by Fable 14:05: AS-039 to AS-041

All three reproduce on the committed engine 0d432c9 (the commit of the fifth green run). Each test is carried as a known issue. In the first two the choke point works as built; what is wrong is the object the caller tells it to expect.

### AS-039 — Medium: apply journals whatever is at the destination as its result, and undo then sends that file to the Trash (Astra's AC4)

**Severity reason:** undo acts on a file the run never made. It goes to the Trash and is recoverable, and it needs someone to swap the published copy for another file in the short stretch between the publish and the journal write; same class and rating as AS-030.

**Status:** VERIFIED FIXED at bc8fc33 (Fable, 14:14). `aFileThatReplacedThePublishedCopyIsNeverAdoptedOrTrashed` passes without its wrapper: the step is recorded needsRecovery ("Moved, but what is at … now is not the item that was moved there, so undo leaves it alone"), undo restores 0, the replacement is still at the destination, the engine's copy is still where it was parked. Note what this costs: the original is in the Trash and is NOT put back by this undo (the test prints "original back: no"); the step says so and stays for Check Again. **Was:** OPEN. **Owner:** opus. **Where (Astra's read):** `FileOps.swift:576` publishes the proven copy and returns only a message; `PlanApplier.swift:149` snapshots whatever is at the destination afterwards and records it as the result; undo (`OperationUndoer.swift:195-207`, `:265-274`) trusts that record.

**Failing test:** `RefusalHonestyTests.aFileThatReplacedThePublishedCopyIsNeverAdoptedOrTrashed`: a real cross-volume move on two test images; in the first grants read after the destination name appears, the published copy is parked and another file ("REPLACEMENT") put at the name; the grants stay valid. Apply records the step done; undo reports restored 1, and the replacement is gone from the destination. The parked verified copy is untouched.

**Fix:** carry the proven copy's volume and inode out of the mover and record that, or compare the snapshot with it and leave a mismatch unproven.

### AS-040 — Medium: recovery adopts a file on another volume that has the same inode number as this run's copy, and undo then sends it to the Trash (Astra's AC5)

**Severity reason:** an unrelated file is promoted to "this run's verified copy" and a later undo trashes it. Recoverable from the Trash. It needs an interrupted cross-volume step and, at the destination path, another volume holding a file with the same inode number (a disk swapped in at the same place), or a journal that names such a number.

**Status:** VERIFIED FIXED at bc8fc33 (Fable, 14:14). The journal now records the copy's own volume (`copy_device`, schema 4). `anUnrelatedFileWithTheSameInodeNumberOnAnotherVolumeIsNotAdopted` passes without its wrapper, and its fixture now journals a volume (the source's) so that only the inode number matches: recovery records the step skipped, undo restores 0, the unrelated file is untouched. **Was:** OPEN. **Owner:** opus. **Where:** `Recovery.swift:33-36` compares the copy by inode only (`holds(_:inode:)`); `:47-49` and `:53-57` promote that snapshot to the finished result. The journal has had the copy folder's volume (`temp_device`) since schema 3, but this check does not use it.

**Failing test:** `RefusalHonestyTests.anUnrelatedFileWithTheSameInodeNumberOnAnotherVolumeIsNotAdopted`: an interrupted cross-volume step whose journal names a copy folder on the source's volume and a copy inode equal to the inode of an unrelated file on a second test image, which sits at the destination path. After recovery the step is done ("Copied and verified…"); undo reports restored 1 and the unrelated file is gone. Limit: the matching number is written into the journal by the test; no disk is swapped in.

**Fix:** prove the copy by volume and inode; records without a volume stay unproven.

### AS-041 — Low: Check Again settles an item whose folder was removed while an earlier item was being recorded (Astra's AC6)

**Severity reason:** no file is touched. The recovery sheet records an item as done in a folder that is no longer added, so it can again offer an undo the engine will refuse.

**Status:** VERIFIED FIXED at bc8fc33 (Fable, 14:14). `checkAgainDoesNotSettleAnItemWhoseFolderWasRemovedMeanwhile` passes without its wrapper: the second item stays needsRecovery and the report says its place "is not inside the folders you added, so it was not looked at. Add that folder again, then Check Again." **Was:** OPEN. **Owner:** opus. **Where:** `RecoveryReporting.swift:20` reads the added folders once for the whole batch; the later items are checked against that list after awaited journal writes.

**Failing test:** `CheckAgainSafetyTests.checkAgainDoesNotSettleAnItemWhoseFolderWasRemovedMeanwhile`: two unproven steps in two added folders; a second connection holds the journal's write lock while Check Again runs; the second folder is removed from the grants during the wait. The call waited 0.68 s, and the second step was recorded done.

**Fix:** read the added folders again and recompute each item after the previous awaited write.

### AS-058 — Low: the Choose button could store a picked folder as text that is read as another place

**Severity reason:** nothing is moved wrongly without the user seeing it first: the preview lists the real destination of every item before Apply, and only folders the user added can be reached. What was wrong is that a folder picked with the mouse could become a rule that points somewhere else, which is the opposite of what picking is for. It needs a folder with an unusual name inside the folder being organized.

**Status:** VERIFIED FIXED at 6c47b22 (Fable, 2026-11-29 10:56): RED before, GREEN after, both by my own runs of the app-model probe (command line, inside the write jail, no window). RED at 10:38 on the code of 50f53a2: all 7 cases were stored as they stand, 7 issues. GREEN at 10:56 on 6c47b22: the 7 are refused with "That folder's name has a character the rules read as a pattern. Rename it or type another path."; the 3 ordinary cases are still taken; the whole probe 30 of 30, core suite 157 of 157, build clean. **Owner:** sonnet (chief 10:37). **Found by:** Fable, reading U3 (5e35ce0) at 10:27; mythos found the same flaw apart (his U3-1) and added the trim case. **Where (at 5e35ce0):** `Sources/SquaredAwayFiles/Model/RuleDrafts.swift`, `Destination.choose`: it returned the picked folder's path below the selected folder as the destination text and did not ask whether that text is plain. The engine reads a destination that is `~` or starts with `~/` as the user's home folder and fills in `{tokens}` per item (`RulePlanner.swift:133-136`); the editor trims spaces from both ends before the text becomes a rule.

**Failing test:** `AppModelHarness.aPickedFolderIsNeverStoredAsTextReadAsAnotherPlace`, 7 cases picked inside the selected folder: a folder under one literally named `~` (`~/Desktop/Sorted`), a folder named `~`, `Bills/{year}`, `{name}`, `a{ext}b`, a name with a leading space, a name with a trailing space. With it, `anOrdinaryPickedFolderIsStillTaken` (3 cases: a space inside a name, a space at the start of an inner name, a plain nested folder) so the fix cannot simply refuse everything.

**Impact, in plain words:** you pick a folder with Choose, and the rule sends files to a different folder: your home folder's copy of that path if the picked one sat under a stray folder named `~`, a new folder per file if its name held something like `{year}`, or a folder without the space. The preview would have shown it.

**Fix (as built):** Choose stores the text only when it is plain (no token, no leading `~`, no `.` or `..` part) and unchanged by the editor's own trim; otherwise it refuses and says so. No engine change.

**In no full check yet:** the twelfth full check has not run. **Not shown by anyone:** the panel and the refusal on screen. **Limit that stays:** such a folder cannot be chosen as a destination at all until the engine offers a way to write a literal name; typing it has the same meaning as before.

### AS-057 — Low: a look through a folder that was swapped out during the look is taken as an answer about the recorded place (Astra's C2)

**Severity reason:** nothing is deleted or moved wrongly, and the original is where it should be. What can go wrong is the record: an undo can be settled as "undone" while the copy the run made is still at its recorded name. It needs a rename of the copy's folder in the instant between the engine opening that folder and asking it for the copy, which a person does not do by hand; another program working in the same folder could.

**Status:** VERIFIED FIXED at 52dc132 (Fable, 2026-11-29 05:31): RED before, GREEN after. READ AND CLOSED BY ITS FINDER: Astra, 2026-11-29 09:59, source read of 95e9f3d..52dc132, class closed (she ran nothing). RED, seen by me at 05:30 on a patched copy, not a commit (the tree of 52dc132 with 95e9f3d's `FileOps.swift` put back, core suite, `CopyLookTests` only, removed afterwards): 9 tests, 26 issues, every one of them in the two displaced-folder cases and none anywhere else: the look 2 of 12 cases, an undo stopped mid-way 2 of 12, a live undo 4 of 4, the move stopped after its verified copy 1, the report's copy 2 and original 2; 13 cases in all, the same count opus reported. On the old code, a live undo through the swapped folder with another file at the copy's name gave no message, and the expectations "the step stays done" and "the run is not undone" both failed (at the first look and at the last); the second undo then restored 0. With the copy still inside the renamed folder the old code did refuse, with other words than the true reason. GREEN: the paragraph that follows. What follows was written at 05:20 and 05:22, before my red run. FIXED at 52dc132 (opus, 2026-11-29 05:15); GREEN BY TEST after the fix (Fable, 05:20): core suite 157 tests in 17 suites and safety suite 194 tests in 37 suites, both PASS on the tree at 52dc132, no known issue. **Not yet shown by me:** that the new cases FAIL on 95e9f3d. Until then this is "fixed and green", not "verified fixed" in the sense of this audit (a failing test first). **Reported by opus, not seen by me (his 05:15 and 05:22 lines):** with 95e9f3d's `FileOps.swift` under the new `CopyLookTests`, all 13 new cases failed with 26 issues (the look 2, the stopped undo 2, the live undo 4, the stopped move's verified copy 1, the report's copy 2 and original 2); he then restored the fix and compared it byte for byte. My own run of the same thing waits for the machine. Astra reported it from the source and said it was not reproduced at run time. **Owner:** opus (chief 05:02: fixed now, the C1 way; plan agreed by Astra and fable-review 05:03-05:06). **Found by:** Astra, source read of 85fd7ee..95e9f3d, 2026-11-29 04:59. Class read of the fix: fable-review 05:15, closed by his source read. **Where (at 95e9f3d):** `FileOps.swift:131-136`, the branch of `FileOps.look` for a name that was found: it returned "present" from the folder it held without checking that this folder was still the one at the recorded path. Only the "not found" branch (`:137-145`) checked that. A different item seen there is treated as "the copy is gone" by `OperationUndoer.swift:223/:304` and `Recovery.swift:203`, and `Recovery.swift:254` then settles the undo as undone.

**Failing test (opus's, in the core suite, not in mine):** `CopyLookTests`, the cases `parentReplacedOverAnother` (the copy's folder renamed away, a new folder at its path holds the copy, another file takes the copy's name in the old folder) and `parentReplacedWithCopy` (the folder renamed away still holding the copy; the new folder is empty), made with the engine's test seam between the open and the lookup. They run through the look itself (12 cases), a live undo at its first and at its last look (4 cases), an undo stopped mid-way (12 cases), a move stopped after its verified copy, and the recovery report's two looks (2 + 2). All pass at 52dc132.

**Impact, in plain words:** if another program renames the folder holding the copy at exactly the wrong instant during an undo, History could say "undone" while the second copy of the file is still on the disk.

**Fix (as built):** one check inside the look, used for both definite answers: the recorded folder, opened again the same way, must be the folder that was asked (same disk by its UUID, same inode, the same names missing below it). If not, the answer is "unknown" ("… changed while it was checked"), and unknown is never undone and never skipped. No caller was changed.

**Limit that stays, stated in the source:** a change AFTER that second check is not seen.

**Not tested by me:** I wrote no test for this. The cases need the engine's seam to place the rename between two system calls; my suite has no way to do that without it.

### AS-056 — Low, OBSERVATION for a decision: on one disk, a refused undo says the item "is no longer at" its place, or "is not the one that was moved there", when it only could not be read

**Severity reason:** nothing is done wrongly: the undo is refused, nothing is restored, the preview and the undo agree, the step stays to be undone, and once the folder is readable again the same undo finishes. Only the sentence is untrue. It tells the user that a file is gone, or was replaced, when the file is there and is the one; a person could go looking for a lost file that is not lost. Same family as the wording the chief placed in BACKLOG P6 (a refusal that is safe and gives a wrong reason), and the words-only remainder of AS-055's rule ("cannot be read" is not "is not there") on the same-disk path, which AS-055's fix did not touch.

**Status:** PLACED BY THE CHIEF (2026-11-29 01:29): BACKLOG P7, with P6, after the owner's trial; the engine stays at 95e9f3d and the tag `release-gate-green-4` stands. So v1 as tagged HAS this wording; `docs/FIRST_TRIAL.md` tells the owner that a refused undo has changed nothing and to report the sentence (opus 2995878). Where it comes from, by opus's reading (01:29): `OperationUndoer.located` (`OperationUndoer.swift:345-350`) still reads the item by path. **Was:** OPEN as an observation, seen by Fable 2026-11-29 01:27 on the tagged engine 95e9f3d; not carried as a known issue, because no test expectation fails: the test pins the behaviour, not the wording. **Owner:** the chief, to place (fix with P6, or accept for v1). **Found by:** Fable, pool, by test.

**Where it shows:** `UnreadableCopyTests.anItemThatCannotBeReadOnTheSameDiskIsNotTakenAsGone` (9 cases, all pass), in its printed lines. An item moved into a folder on the same disk; the folder then loses search permission (r--) or read permission (--x). Live undo, r--: "It is no longer at <the path where it is>." Live undo, --x: "The item at <path> is not the one that was moved there; it was left alone." After an interrupted undo with the r-- folder the step is needsRecovery with no sentence on the step at all (the recovery sheet was not asked by this test); after an interrupted move it says "Interrupted mid-step; where this item is cannot be proven, so undo leaves it alone.", which is true.

**Impact, in plain words:** if a folder's permissions are odd, Undo declines (correctly) but may say the file is no longer there. It is.

**Fix, if wanted:** use the same three-way look for the item of a same-disk step as AS-055 gave the copy: "could not be checked (Permission denied) … undo again once it can be read."

### AS-055 — Low: a copy that cannot be read or proved is taken as gone, and the step is settled as if nothing were left (Astra's C1)

**Severity reason:** nothing is deleted, moved wrongly or lost: the original is at its place and the copy stays where it is. What is wrong is the record: the app says the change was undone (or that nothing was done) while a copy of the user's item is still on the other disk, and nothing names it. It needs an unusual state: a folder that may be listed but not entered, or another disk mounted on top of the copy.

**Status:** VERIFIED FIXED at 95e9f3d (Fable, 2026-11-29 00:33): all 15 cases pass with the known-issue wrapper removed. In the nine hidden cases the copy is still there and the step is never undone or skipped: live undo is refused (restored 0, preview and undo agree) with "The copy this run made at … could not be checked (Permission denied), so this change cannot be undone right now. The original is back. Undo again once it can be read."; an interrupted undo stays done with "The undo stopped before it dealt with the copy … which could not be checked (…); undo again once it can be read."; an interrupted move is needsRecovery with "the verified copy may be at …, which could not be checked (…), so undo leaves it alone." The reasons are now the true ones ("Permission denied", "the folder … cannot be opened", "another disk is mounted at …"). Added with the fix: in the four permission cases of undo, once the folder is readable again the same undo finishes (restored 1, step undone, the copy in that disk's Trash). One wording left, safe, an observation and not a finding: live undo with a disk mounted over the copy is still refused as "in a folder that is no longer added" (the folder IS added; the containment check from the path alone answers before the look). **Was:** OPEN, reproduced by Fable 2026-11-29 00:15 on the frozen engine 85fd7ee (a scratch copy of the committed tree), carried as a known issue. **Owner:** opus (chief 00:01: fixed for v1; plan agreed by fable-review 00:05 and Astra 00:06, chief 00:07). **Found by:** Astra, source read, 2026-11-28 23:59; confirmed from the source by fable-review 00:02, who added the mount-over case and the forward (interrupted move) case. **Where:** `FileOps.swift:76/:80` turn every failed read into "nothing there", and `:77/:81` can return an identity without a volume; `OperationUndoer.swift:219-220` (preview) and `:296-298` (action) then return as for a copy that is gone, and `:59` marks the step undone; `Recovery.swift:191-201` settles an interrupted undo as undone; `Recovery.swift:54-62` settles an interrupted move as skipped.

**Failing test:** `UnreadableCopyTests.aCopyThatCannotBeReadIsNotTakenAsGone`, 15 cases, journal seeded with the engine's own calls, the original on the shared test image and its verified copy on another volume. What 85fd7ee did, case by case (the copy was STILL THERE afterwards in all nine hidden cases, the original untouched in all fifteen):

| the copy | live undo | next launch after an interrupted undo | next launch after an interrupted move |
|---|---|---|---|
| its folder opens but cannot be searched (mode r--) | **undone**, restored 1, preview blocked 0, nothing said | **undone**, nothing said | **skipped**, "the original was not moved", copy not named |
| its folder cannot be opened (mode --x) | refused, copy named (with the words for a disk that is away) | stays done, copy named (same words) | **skipped**, copy not named |
| a folder with another disk mounted over it | refused ("in a folder that is no longer added"; promised before the mount) | **undone**, nothing said | **skipped**, copy not named |
| readable (control) | undone, the copy in that disk's Trash | stays done | done, "Copied and verified" |
| truly gone from its own disk (control) | undone | undone | skipped |

The six cases in bold are the finding. The refusals in the other three hidden cases are safe but give a wrong reason (fable-review 00:02, for the fix to correct in passing).

**Impact, in plain words:** after an undo, or after the app was stopped in the middle of one, History can say "undone" while a second copy of the file is still sitting on the other disk, and the app never mentions it. After a move that was stopped at the wrong moment, History can say nothing was done while the finished copy is there.

**Fix (opus's agreed plan):** one look at the copy that answers absent, present, away or unknown. Gone only when the kernel says "no such file" through a folder held open on the copy's own volume; any other error, a folder that cannot be opened, or an answer without a usable volume is unknown. Unknown is never undone and never skipped: the step stays to be undone or needs checking, and names the copy.

**Not tested by me:** an error that appears only at the action after the preview succeeded; a read error other than "permission denied" (it needs a seam); a volume that reports no UUID; a changed parent name during the look (that last one became Astra's C2, AS-057 above).

### AS-054 — Low: recovery and the undo of a stored tag step change a volume the engine refuses to change (Astra's X4 coverage gap)

**Severity reason:** what is changed is small and recoverable: the engine's own empty copy folder goes to that volume's Trash, or a tag the engine itself set is taken off again. But the stated rule of v1 is that nothing is changed on a volume it cannot check, and these two paths do not ask.

**Status:** VERIFIED FIXED at 85fd7ee (Fable, 2026-11-28 19:53): the volume is asked inside the choke point and in the undo preview. Both tests pass without their wrappers on ExFAT and MS-DOS FAT32 images: recovery leaves the copy folder at its place and the step says "Something is left at …; it was not removed (This disk is formatted as exFAT, which SquaredAway Files cannot check safely yet, so nothing was changed on it.)"; the undo preview blocks the stored tag step, undo restores 0 and the tag is still on the file. **Was:** OPEN, reproduced by Fable 2026-11-28 19:01 on the tagged engine 2b5b775 (scratch copy of the committed tree). **Owner:** opus (owner's decision 19:04: fixed now). **Found by:** Astra, source read, 18:56. **Where (Astra):** the volume question is asked in the gate and the mover; `Recovery.swift:143-146` and the undo of a tag (`OperationUndoer.swift:141-150`) go straight to the action.

**Failing tests,** each on ExFAT and MS-DOS FAT32 images, journals seeded with the engine's own calls: `RefusalHonestyTests.recoveryChangesNothingOnAVolumeTheEngineRefuses`: an interrupted step with an empty, engine-named, correctly journaled copy folder on that volume; at the next launch the folder is gone from its place and the step says "The unfinished copy at … was moved to the Trash." `ForeignVolumeTests.undoOfAStoredTagStepChangesNothingOnAVolumeTheEngineRefuses`: a finished tag step on a file there; the undo preview blocks 0, undo reports restored 1, and the tag is gone. Both carried as known issues. Mythos has his own recovery guard in the security suite.

**Fix:** ask the volume question at every place that changes something, these included; the folder is left and named, the tag step is blocked in the undo preview with the sentence that names the format.

### AS-053 — Medium by effect, very narrow window: a look-alike link with an attribute of its own is taken for the copy, published, and trashed by the undo (Astra's AC9 remainder)

**Severity reason:** as AS-047: something that is not the engine's copy gets the destination name and later goes to the Trash; recoverable, nothing overwritten, and it needs another program to replace the copy inside the engine's hidden folder between two system calls. Links only. The user's own link is not lost.

**Status:** VERIFIED FIXED at 85fd7ee (Fable, 2026-11-28 19:53): a link copy's user attributes must equal the original's both ways. The test passes without its wrapper: the step is recorded failed ("The copy of the link is not proved equal to the original link, so it was left alone."), the look-alike does not get the destination name and is still where it was put after the undo, and the user's link is at its place. **Was:** OPEN, reproduced by Fable 2026-11-28 19:01 on the tagged engine 2b5b775 (scratch copy of the committed tree). **Owner:** opus. **Found by:** Astra, source read, 18:56. **Where (Astra):** `FileOps.linkIdentity` (`FileOps.swift:263-264`) requires every attribute of the original on the candidate, and does not refuse attributes the candidate has and the original does not.

**Failing test:** `MoverAuthorityTests.aLookAlikeLinkWithAnAttributeOfItsOwnIsNotTakenForTheCopy`, through the seam `UserFiles.betweenLinkCopyAndIdentity`, with the real planner, applier and undoer: the engine's copy of a link is parked and another link takes its name, with the same text, the original's attribute and one more of its own. The step is recorded done, the look-alike has the destination name, and the undo restores 1 and sends the look-alike to the Trash. The user's link is back at its place. Carried as a known issue.

**Fix (Astra):** on the same descriptors, also require every user attribute of the candidate to be on the original, with only the accepted system ones excepted.

### AS-052 — Medium, flagged for a higher ranking: with ANOTHER disk at the same place, undo takes a file with the same volume and inode numbers for the run's item

**Severity reason:** an item goes to the Trash on the strength of numbers that match on another disk, the class of AS-040. Nothing is destroyed: each file is at its place or in a Trash (seen). I flag it for a higher ranking because in the second case below what goes to the Trash is the user's only copy in view, undo reports a clean undo, and it happened without my arranging anything.

**Status:** VERIFIED FIXED at 85fd7ee (Fable, 2026-11-28 19:53): an item is known by its volume's UUID and its inode, never by the mount number. `SwappedDiskTests` run ALONE on the committed tree: all four cases collided in volume number and inode, and in all four the undo preview blocks the step and undo restores 0, with "The copy this run made was at …, on a disk that is not the one plugged in there now, so this change cannot be undone right now. The original is in the Trash. Plug that disk in to undo it." (a move onto the disk) or "The disk at … is not the one this item came from, so it was not put back there." (a move off it). The other disk's file is untouched; the run's file stays on the Mac. **Was:** OPEN, reproduced by Fable 2026-11-28 18:42 on the committed engine 2b5b775, which carries the tag `release-gate-green-2` (scratch copy of the committed tree; three runs). **Owner:** chief to rank, opus to fix. **Reasoned first by:** Mythos, 18:04. **Since when:** by reading, as long as items are known by volume number and inode; not tested on older commits.

**Failing test:** `SwappedDiskTests.undoWhenAnotherDiskIsAtTheSamePlace` (APFS and HFS+ images; real planner, applier, undo preview and undo with a fresh undoer). A move is made; the disk is unplugged; another disk of the same format, with the same folder and its own file under the same name, is plugged in at the same place. In every run the place came back under the SAME volume number, although it is another disk: the freed number is reused at once.

- **A move ONTO the disk** (the other disk's file was given the inode number of the run's copy, by using up numbers on that disk): undo reports restored 1 and skipped none; the other disk's own file, never part of the run, is in that disk's Trash; the original is back on the Mac.
- **A move OFF the disk** (nothing arranged: both disks were prepared the same way, one folder then one file, so the other disk's file has the inode number the run's original had): undo reports restored 1 and skipped none, the preview blocked 0; the other disk's file is untouched; the run's file is gone from where the move put it and is in the Trash of the Mac's volume, while the original sits in the unplugged disk's Trash.

**Why, shown by contrast:** undo looks for the run's copy, or for "the original, already back", by volume number and inode. A volume number names a mount, not a disk, and inode numbers repeat on disks prepared alike. In the three runs of this suite alone the place came back under the same volume number every time. In a fourth run, together with another suite that mounts images, the place came back under ANOTHER number for the move off the disk, with the same inode numbers (17 and 17, 19 and 19): there the undo preview blocked the step and undo refused it ("… already exists, and nothing is ever overwritten."), and the run's file stayed on the Mac. So the engine is right whenever the numbers differ, and wrong exactly when both collide.

**Fix:** record something that names the disk itself with every journaled identity (the volume's UUID), and in the undo preview block any step whose volume is not that disk, saying which disk is expected. A message alone, my first proposal for AS-051, does not cover this.

**Not tested:** a real USB stick; two disks cloned from each other; a folder; exFAT and FAT are refused whole in v1 and so are not affected.

### AS-051 — Medium: after a disk is unplugged and plugged in again under a new volume number, undoing a move onto it leaves the copy on the disk and reports a clean undo

**Severity reason:** nothing is lost. But the trigger is ordinary use (move to an external disk, unplug, plug in, undo), and the record says the change was taken back while the file is still on that disk. Someone who undid the move and hands the disk on believes the file is not on it.

**Status:** VERIFIED FIXED at 85fd7ee (Fable, 2026-11-28 19:53). `RemountedVolumeTests` run ALONE on the committed tree: in all four cases the disk came back under another volume number and the undo is complete: restored 1, the file back at its place and the copy gone from the disk. The interrupted undo (`UnpluggedDuringUndoTests`) passes without its wrapper: with the copy's disk unplugged or replaced, the step stays `done` (to be undone again), is not undone, and says "The undo stopped before it dealt with the copy this run made at …, which is on a disk that is not the one plugged in there now; plug that disk in and undo again to finish." **Was:** OPEN, reproduced by Fable 2026-11-28 18:03 on the committed engine 2b5b775, the commit of the seventh green (scratch copy of the committed tree). **Owner:** chief to rank, opus to fix. **Since when:** by reading, since bc8fc33 (the copy is known by volume number and inode); not tested on older commits.

**Failing test:** `RemountedVolumeTests.undoAfterTheDiskWasTakenAwayAndMountedAgain` (APFS and HFS+ images, a move onto the disk and a move off it; real planner, applier, undo preview and undo, with a fresh journal handle and undoer as after a relaunch; another image is mounted between detach and attach so the disk comes back under a new volume number). For a move ONTO the disk, in two runs on both formats: the volume number changed, the undo preview blocked 0, undo reported restored 1 and skipped none, the run is marked undone and the step undone with no message, and the file is at BOTH places. Carried as a known issue. For a move OFF the disk the undo is clean.

**Why, by reading only:** the copy on the disk no longer matches the journaled volume number, so the cleanup treats it as not this run's copy and leaves it. That rule is right (it is the AS-040 fix). What is missing is saying so.

**The same fault in an interrupted undo (Astra, 19:19; reproduced by Fable 19:37 on the tagged engine 2b5b775):** `UnpluggedDuringUndoTests.anInterruptedUndoIsNotSettledAsUndoneWhileItsCopyIsOnADiskThatIsAway`, journal seeded with the engine's own calls up to `markUndoing`: the original is back, the verified copy is still on the disk, and the app stopped there. With the copy's disk UNPLUGGED, the next launch settles the step as `undone`, with no message: the copy was never dealt with and nothing names it. With ANOTHER disk at the place whose own file has the same numbers, the step is settled `done` (to be retried), again with no message; that retry would then act on the other disk's file (AS-052). Carried as a known issue. What must be true: the step stays open (not undone) and its message names the copy that is on the disk that is away.

**Fix:** when the copy cannot be proven after the original is back, the step must not be reported cleanly undone, and its message must name the copy left at its path (as AS-028 does for a copy in a folder that is no longer added); the undo preview should say the same before. Knowing a disk by something that survives a re-plug (the volume's UUID) would let the undo finish, and is a bigger change.

### AS-050 — Low: the preview of a move or a rename opens the item it only plans to act on (fable-review's X5)

**Severity reason:** nothing is moved, changed or lost, and the items it matters for are rare. But the contract says an iCloud placeholder is never read and a pipe, device or socket is never opened, and the open has a visible effect: it released a writer that was waiting on a pipe, so a mere preview changed what another program was waiting on. Whether an open alone fetches an iCloud placeholder I cannot say; no test can hold a real one.

**Status:** VERIFIED FIXED at 2b5b775 (Fable, 2026-11-28 17:18). **Found by:** fable-review, source read of 87e69ab, 16:32; introduced by 87e69ab (the volume question was asked through the source item). **Fix (opus):** the volume is asked through the item's folder, and the helper opens only folders.

**Test:** `PreviewOpensNothingTests.aPreviewDoesNotOpenTheItemItPlans` (move, rename, trash, tag; real planner, preview only). The item is a named pipe with a writer waiting on it; the writer's open returns only when somebody opens the pipe for reading. **On the committed 87e69ab (scratch copy): 2 of 4 FAIL**: the preview of a move and of a rename opened the item; Trash and tag did not, which also shows the witness tells the paths apart. **On committed 2b5b775: all four PASS.**

**Not covered:** undo's preflight and the mover's fallback for a source in the Trash (the two other places Opus changed) have no test of mine; a real iCloud placeholder; a device or a socket.

### AS-049 — Medium, OPEN for a decision: a move OFF an exFAT or FAT32 volume cannot be undone, and nothing says so before apply

**Severity reason:** nothing is lost: the file is whole at its new place and the original is in that volume's Trash. But the app makes a change it cannot take back, and the plan shown before apply gives no warning. Undo is the promise the product makes.

**Status:** VERIFIED FIXED at 87e69ab BY DECISION (Fable, 2026-11-28 17:07): a volume without persistent identities or a rename that refuses to replace is refused for EVERY step on it, a move OFF it included, so the app no longer makes this change at all. `ForeignVolumeTests` is the guard, on ExFAT and MS-DOS FAT32 images: a move off is blocked in the preview with "This disk is formatted as exFAT (or FAT), which SquaredAway Files cannot check safely yet, so nothing was changed on it.", recorded skipped at apply, the file stays on the volume and nothing is at the destination; the mover called directly refuses a file and a folder the same way; the Trash and a tag on such a volume are blocked in the preview. HFS+ works throughout, and the undo of a move off restores 1. What a user cannot do in v1: use an exFAT or FAT disk at all, as source or destination. NOT TESTED: network shares, which Opus reads as refused too on this Mac. **History:** OPEN (Fable, 2026-11-28 16:08). **Owner:** chief to decide, then opus. **On fa75120:** apply moved the file off, the undo preview blocked 0 (it promised the undo), and undo then restored 0 with "Moving … failed: Operation not supported." **On 53d615f:** the undo preview is now truthful: it blocks the step with "This disk is formatted as exFAT (or FAT), which SquaredAway Files cannot check safely yet, so nothing was moved there.", and undo skips it with the same sentence. What is left open: the move off is still made, and the preview BEFORE apply does not say it cannot be undone.

**Test:** `ForeignVolumeTests.aMoveOffAVolumeThatIsNotAPFSAndItsUndo` (real planner, applier, undo preview, undo; ExFAT, MS-DOS FAT32, HFS+). It requires the file whole at exactly one place and the preview and undo to agree; both hold on 53d615f. It does NOT yet fail on the open point, because what v1 should do there is not decided. HFS+: undo restores 1.

**For the decision:** (1) refuse any change whose source OR destination is on exFAT or FAT, in the preview, with the same sentence; or (2) allow the move off and say in the preview before apply that it cannot be undone. I lean to (1). When it is decided I turn it into a guard.

**Also seen, an observation, not a finding yet:** after an exFAT image was taken away and mounted again, its volume number was different in one of three runs (16777247 -> 16777243); the inode numbers stayed. The journal identifies items by volume number and inode. By reading, undo after such a re-plug would then refuse the step as unproven (the message for that names a disk mounted again). I have not driven that through the engine, on any volume type.

### AS-048 — Medium: nothing can be moved onto an exFAT or FAT32 volume, and each attempt leaves a hidden copy folder there

**Severity reason:** no loss: the original stays in place and whole, and nothing is doubled under the user's names. But a common kind of destination (USB sticks, camera cards) does not work at all, and every attempt leaves a hidden folder `.squaredaway-partial-…` holding a copy on that volume.

**Status:** VERIFIED FIXED at 53d615f BY THE v1 DECISION (chief 15:57): such a destination is REFUSED, not supported (Fable, 2026-11-28 16:08). The test is now a guard: on ExFAT and MS-DOS FAT32 the preview shows both moves blocked with "This disk is formatted as exFAT (or FAT), which SquaredAway Files cannot check safely yet, so nothing was moved there.", apply records them skipped with the same sentence, the mover called directly refuses the same way, and NOTHING is made on that volume (its folder stays empty); the originals stay. A rename or a move ON such a volume is refused with the same sentence. HFS+ still works in every case. What a user still cannot do in v1: use an exFAT or FAT disk as a destination at all. **Was:** OPEN, reproduced by Fable 2026-11-28 15:21 on the committed engine fa75120 (scratch copy of the committed tree). **Owner:** chief to decide, then opus. **Since when:** unknown. No test used such a volume before, and all five green full checks were APFS only.

**Failing test:** `ForeignVolumeTests.aFileAndAFolderMoveOntoAVolumeThatIsNotAPFS` (ExFAT, MS-DOS FAT32, HFS+; real Mover; destination a test-owned image inside the write-jail; the two FAT kinds are a known issue, HFS+ must pass and does). On exFAT and FAT32: the file move stops with "The copy at … is not the one this step made."; the folder move stops with "Moving … failed: Operation not supported."; two hidden copy folders are left; both originals are in place.

**Causes, each read on the same volume by the same test:** (1) an empty file's inode number changes once bytes are written (seen 18446744073709551611 -> 11), so the target the engine made and journaled can never equal the finished copy; (2) a rename that refuses to replace (`RENAME_EXCL`) is not supported there, and the publish uses it. On HFS+ the inode stays and that rename works.

**What did not refuse:** the AC8 proof. On these images a folder made with mode 0700 reads back mode 700, this user, born 0 s after the call (once -1 s on FAT32, at the edge of the one-second allowance). A stick mounted another way may differ; not tested.

**For the decision:** (a) make it work (identify the copy by something that survives writing, publish without `RENAME_EXCL` under another proof), or (b) refuse such a destination before anything is made there, with a plain sentence, so nothing is left behind. I lean to (b) now and (a) later. Either way the leftover folders of a refused move need the same later cleanup that AS-038 gave to failed steps; I have not tested whether recovery removes these.

### AS-046 — Medium by effect, very narrow window: a folder that takes the name of a folder the engine just made is used as the engine's own (fable-review's AC8, Mythos's SEC-056)

**Severity reason:** someone else's folder is filled, used to publish the move, or sent to the Trash; the Trash is recoverable and nothing is overwritten. It needs another program to put a folder at the engine's hidden name between two system calls.

**Status at 53d615f (Fable, 2026-11-28 16:08): THE CLAIM IS NARROWED BY DECISION, and verified as narrowed.** A new folder is now PROVED EMPTY, not proved made by the engine. A folder holding anything at the name is still never used, filled or trashed ("was not empty when this step opened it, so it was left alone and nothing was put into it"); both `holdsAFile` cases pass. An EMPTY folder at the name is USED by design: the move finishes, and for the copy folder that empty folder ends in the Trash like the engine's own; both `emptyButOlder` cases are now a record of that, not a refusal. The tests are renamed `aFolderAtTheNewCopyFoldersNameIsUsedOnlyIfEmpty` and `aFolderAtTheNameOfAFolderCopysTopIsUsedOnlyIfEmpty`. Residual, accepted by the chief: someone else's EMPTY folder, put at the engine's hidden name in that instant, can be used and trashed. NOT tested by me: Opus's new cleanup rule ("accounted for all the way down"); his nine core tests cover it by his line, which I have not run. **Earlier status:** VERIFIED FIXED at fa75120 (Fable, 2026-11-28 15:07), **AND THE FIX IS BEING CHANGED** (chief 15:07, opus 15:06: the mode and creation-date tests refuse the engine's own folders on exFAT; they will be dropped, keeping "empty" and ownership where honoured). **Where:** `UserFiles.makeFolder` made the folder with `mkdirat` and then opened it by name. **Fix at fa75120:** what was opened must prove on its own handle that it is empty, this user's, no wider in mode than asked, and born no earlier than the call.

**Tests** (`MoverAuthorityTests`, through the seam `UserFiles.betweenFolderCreateAndOpen`; the engine's new folder is parked and another is put at its name; two kinds each: holding a file, and empty but older): `aFolderThatTookTheNameOfTheNewCopyFolderIsNeverUsedOrTrashed` (the hidden copy folder) and `aFolderThatTookTheNameOfAFolderCopysTopIsNeverAdoptedFilledOrTrashed` (the top of a folder's copy, the one journaled as the copy target). **On committed fa75120: all four cases PASS**: refused with "is not the one this step just made, so it was left alone", the other folder as it was, nothing at the destination, the original in place.

**Control** (scratch copy of the committed tree with that proof taken out, removed afterwards; a patched copy, not a commit): all four FAIL. Copy folder holding a file: the copy is made inside the other folder and published from it, the original is trashed. Copy folder, empty but older: the same, and the other folder is then sent to the Trash. Top of a folder copy holding a file: the move fails its compare and the other folder, with its file, is gone from its place (sent to the Trash with the copy folder, as Mythos read it). Top, empty but older: adopted, filled and published.

**What the announced change means for these tests:** the two "empty but older" cases will be accepted by design once the creation-date test is dropped. An empty folder holds nothing of anyone's; in the control it ended in the Trash after the move. I will turn those two cases into a record of what the engine then does, and keep "holding a file" as the guard. Not tested: the third caller (a destination folder the run creates).

### AS-047 — Medium by effect, very narrow window: an object that takes the name of a link's copy is published as the moved link, and the original link is trashed (fable-review's AC9)

**Severity reason:** the user's link goes to the Trash and something else stands at the destination under its name; recoverable, nothing overwritten. It needs another program to replace the copy inside the engine's hidden folder between two system calls. Links only.

**Status:** VERIFIED FIXED at fa75120 (Fable, 2026-11-28 15:07). **Where:** a link was copied and compared by path, and its copy then identified by name. **Fix:** the copy is opened itself (O_SYMLINK), must be a link with the original's text, and its identity is taken from that descriptor.

**Test:** `MoverAuthorityTests.anObjectThatTookTheNameOfALinksCopyIsNeverPublishedOrTrashed`, through the seam `UserFiles.betweenLinkCopyAndIdentity`, two kinds: a regular file, and a link with another text. **On committed fa75120: both PASS**: refused with "The copy of the link is not the link that was copied, so it was left alone", the other object unchanged, nothing at the destination, the original link in place and the same item. **Control** (scratch copy with the old identity by name put back): both FAIL: the move reports done, the other object has the destination name and the original link is gone from its place.

### AS-045 — Low: after a stop in the middle of a copy, an unfinished copy found at the destination name is recorded as "Copied and verified" and the step as done (fable-review's R1)

**Severity reason:** the engine changes nothing wrongly: the original stays in place and is not trashed. What is wrong is the record: it says a partial copy is verified and the move done, and a user who trusts that sentence may remove the original. It needs someone to move the engine's unfinished file out of its hidden folder to the exact destination name between the stop and the next launch.

**Status:** VERIFIED FIXED at fa75120 (Fable, 2026-11-28 15:07). The journal has a `copy_verified` mark written only after the compare. The test passes without its wrapper: the step is needsRecovery and says "the copy at … was never checked, so undo leaves it alone"; the original and the 9-byte file both stay. The other side holds too: `aCopyTheJournalMarksVerifiedIsStillAdoptedAfterAStop` (mark set, whole copy at the destination) is recorded done, "Copied and verified". **Was:** OPEN, reproduced by Fable 2026-11-28 14:42 in a scratch copy of the committed tree (engine 66266e2). **Owner:** opus (chief 14:40: fixed in his next small commit). **Where (fable-review):** `onCopyTarget` and `onCopied` write the same two journal columns (`PlanApplier.swift:144-145`), the first before any byte is copied; recovery calls that identity found at the destination copied and verified (`Recovery.swift:54-56`, `:60-64`).

**Failing test:** `RefusalHonestyTests.anUnfinishedCopyFoundAtTheDestinationNameIsNotCalledVerified` (known issue): the journal, seeded with the engine's own calls, holds the copy folder and the file made for the copy and nothing after; that file holds the first 9 of 36 bytes and sits at the destination name. After the next launch the step is `done` with the message "Copied and verified; the original is still at …". The original is untouched and the unfinished file is left as it was.

**Fix:** a separate mark written only after verification (by `onCopied`); recovery says copied and verified, and records done, only with that mark. Without it the step stays unproven and says what was found where.

### AS-044 — High by effect, very narrow window: a file that takes the name of the engine's new copy file is overwritten, given the destination name, and the original is trashed (Astra's AC7)

**Severity reason:** the other file's own bytes are overwritten with the moved file's; that is not recoverable from the Trash. It needs another program to put a file at the engine's hidden copy-folder name between two system calls of the engine (create, then look up by name), so it is very unlikely by accident.

**Status:** VERIFIED FIXED at 66266e2 (Fable, 2026-11-28 14:39). **Found by:** Astra, source read of bc8fc33, 14:12; pre-existing. **Where:** `UserFiles.makeFile` created the copy's file with O_EXCL, closed it, and returned the identity found by name. **Fix (opus):** the identity is read with `fstat` from the still-open descriptor of the file it created.

**Test:** `MoverAuthorityTests.aFileThatTookTheNameOfTheNewCopyFileIsNeverWrittenPublishedOrTrashed`, through the seam `UserFiles.betweenFileCreateAndIdentity`: the engine's new empty file is parked and a same-size file with other bytes is put at its name. **On committed 66266e2: PASS.** The other file is byte-identical, nothing has the destination name, the original is in place, the journaled target is the engine's own file, and the move is refused: "The original or the file for its copy changed before the copy; nothing was copied. The folder for the copy was left at … (… holds something this step did not put there, so it was left where it is.)".

**Control, so the guard is known to fail on the fault:** the same test in a scratch copy of the committed tree with the old lookup by name put back in `makeFile` (three lines, scratch only, removed afterwards): FAILS with 5 issues. The move reports done, the other file's bytes are replaced by the original's and it gets the destination name, the original is gone from its place, and the journaled target is not the engine's file. That is Astra's AC7 as described. It is a patched copy, not a commit; bc8fc33 itself has no seam to drive.

### AS-043 — Low, OBSERVATION for a decision: a move to another volume journaled before schema 4 can no longer be undone, and the message gives the wrong reason

**Severity reason:** nothing is moved, trashed or lost: undo leaves both files alone. The cost is a change the app can no longer take back, and a sentence that is not true for this case. Only journals written before bc8fc33 are affected, and the project has never left this machine.

**Status:** VERIFIED FIXED at fa75120 as decided (the rule stays, the sentence is now true; Fable, 2026-11-28 15:07). Undo now says "This step was recorded by an older version, which did not write down which disk its copy is on, so it cannot be proven and was left alone." and the test pins the words "older version". What stays true for a user: such a move cannot be undone by the app. **Was:** OPEN, observation (Fable, 2026-11-28 14:14, on committed bc8fc33). **Owner:** chief to decide, then opus. **What a test shows:** `RecoveryReliabilityTests.aCopyRecordedWithoutItsVolumeIsLeftAloneByUndo`: a finished move to another volume whose journal row has the copy's inode but no volume (what schema 3 and older wrote). Undo restores 0, skips the step and says "The record of where this item went does not match the item it was, so it was left alone." The copy and the original are untouched. The record does not disagree with anything here: it lacks a volume number. Opus's 14:09 line says the message for such a record names an older record or a disk mounted again; that is not what undo printed.

**Why it came up:** two older tests of mine (`copyCleanupRetryAfterUnlockFinishesWithoutRepeatingRestore` and the one above it) and one preview test forged a copy with no volume and failed on bc8fc33. I gave their fixtures the volume, as the engine itself now journals it, and kept the old shape as the test named above.

**For the decision:** (a) accept, and make the message say what is true (the record is from an older version and cannot be proven); or (b) for a row with no `copy_device`, accept the copy when the recorded result's own volume and inode match the file found, which is what schema 3 relied on. (b) reopens part of AS-040 for old rows; I lean to (a).

### AS-042 — Medium: undo acts on whatever the recorded result points to, without comparing it with the item journaled before the step (fable-review's S3)

**Severity reason:** undo moves a file, or takes a tag off a file, that the run never touched. Nothing is destroyed. It needs a result record that does not match the item journaled before the step: left by the short windows S1 and S2 below, or written into the journal by someone who can edit the app's support folder (the forged-journal side is Mythos's lane).

**Status:** VERIFIED FIXED at bc8fc33 (Fable, 14:14). Both tests pass without their wrappers: the preview blocks the step, undo restores 0 and says "The record of where this item went does not match the item it was, so it was left alone."; the other file is still at the destination with nothing at the original place (move), and the tag is still on the file (tag). **Was:** OPEN, reproduced by Fable 2026-11-28 14:08 in a scratch copy of the committed tree (engine 0d432c9). **Owner:** opus. **Where (fable-review):** `OperationUndoer.swift:292-293` `located()` prefers the recorded result and falls back to the journaled original only when there is none; the tag case uses the same lookup (`:145`).

**Failing tests** (`RefusalHonestyTests`, journal seeded with the engine's own calls so the stored form is the engine's): `undoDoesNotMoveAFileThatOnlyTheRecordedResultPointsTo`: the journaled original is parked elsewhere, another file sits at the destination, and the recorded result is that other file's snapshot: the preview blocks nothing, undo reports restored 1 and the other file is now at the original place. `undoDoesNotUntagAFileThatOnlyTheRecordedResultPointsTo`: the same for a tag step: undo reports restored 1 and the tag is gone from a file the run never tagged.

**Fix:** for a same-volume step and for a tag, the recorded result must be the same item as the original journaled before the step; otherwise the step is unproven and undo leaves it alone. That also stops AS-039 and S1/S2 at the last step for journals already written.

**S1 and S2 (fable-review), NO TEST:** a same-volume move or rename, and a tag, record "whatever is at the destination" after the change (`PlanApplier.swift:149`, `:175-176`). No journal write or grants read sits between the change and that record, so neither a scripted grants provider nor the existing seam can put another file there in between; I cannot reach the window from a test. By reading, the root is the same as AS-039.

### AS-038 — Low, OBSERVATION for a decision: a copy folder left after a refusal is never removed, even once the folder is added again

**Severity reason:** nothing is lost and nothing wrong is done; the engine is careful here by design. But a hidden folder (`.squaredaway-partial-…`) stays in the user's destination folder for good, and when the refusal comes after the copy was made (the folder removed from the app while the copy is being journaled) it holds a full hidden copy of the user's file. The step's message names it; nothing else ever will, and nothing cleans it.

**Status:** FIXED — 8017bf8 (chief chose option two), verified by Fable 2026-11-28 12:36: `aCopyFolderLeftAfterARefusalIsRemovedOnlyWhenTheProofsHold` PASS with its known-issue wrapper removed, safety suite 163 of 163 on the committed engine. With the destination added again and the folder untouched, the copy folder goes to the Trash, the step stays `failed`, and its message gains "Later, once it could be checked, the unfinished copy at … was moved to the Trash." With a stranger's file inside, or with the destination still not added, the folder stays and stays named. Not covered by a test of mine: a refusal that came after the copy was made (the folder then holds the engine's own verified copy). Found on 6b0791a. **Owner:** opus. **Where:** the step ends `failed`; recovery settles only steps that were pending or started (`OperationLog` recovery), and Check Again works on unproven steps only, so nothing looks at a failed step's journaled copy folder again.

**Test:** `RefusalHonestyTests.aCopyFolderTheEngineCouldNotRemoveIsNamedInTheRecord` (passes: it requires only that the record keeps naming the leftover): a cross-volume move whose destination is dropped once the copy folder exists; the step fails and names the folder; then the destination is added again, the history is read and Check Again is run: the copy folder is still there, the step is still `failed`.

**Options:** (1) leave it and say so in the user guide (the message already tells the user where it is); (2) let recovery also look at failed steps that journaled a copy folder and remove it under the same three proofs once the folder is added again. Same family as Mythos's SEC-054, on the refusal side.

### AS-036 — Low: the mover's cleanup sends its copy folder to the Trash with no fresh grant check (Astra's read of 38bda54)

**Status:** OPEN on 4af37b7. **Owner:** opus. **Test:** `theCopyFolderIsLeftAloneOnceItsFolderIsRemoved` (known issue): the destination folder is removed from the grants while the copy folder's creation is journaled; the move is refused, and the cleanup then trashes the copy folder there. Only the engine's own empty hidden folder is involved. **Fix:** the cleanup goes through the same re-check as the move (the choke point).

### AS-037 — Low: the cleanup proves the copy folder through the open handle and then acts on the remembered path (Astra's read of 38bda54)

**Status:** OPEN on 4af37b7. **Owner:** opus. **Test:** `aLookAlikeAtTheOldPathIsNotTrashedByTheCleanup` (known issue): the destination folder is moved aside during that journal write and another folder with the same hidden name is put at the old path with a file in it; the cleanup sends that look-alike to the Trash. It needs someone to recreate the engine's hidden name at the old path; recoverable. **Fix:** act through the handle that was proved, or prove the path again (the choke point).

### AS-035 — Low, SUSPECTED, not reproduced: undo removes a run's empty created folders with grants read before a journal read (R9)

**Status:** OPEN, by reading only. **Owner:** opus. **Where:** `Sources/SquaredAwayCore/OperationUndoer.swift:73` builds the gate from `await grantedRoots()`; `trashEmptyCreatedFolders` then awaits `log.createdFolders` (:284) and uses that gate for every folder (:288). Each folder is still identity-checked and must be empty. I have no test: there is no hook between the two awaits, and I will not claim a failure from timing. **Fix:** read the grants after the journal read, per folder.

### Review of opus 64e523c (SEC-051: lock and write-access checks in the shared undo check), 2026-11-28 08:20

Read for what undo and apply do to files. Apply is untouched: the new checks live in `Mover.preflight` and in the tag case of `OperationUndoer.reversal`, and `Mover.move` does not call them. Undo runs them before each step, so it can now refuse a step earlier, with a sentence instead of the system's error; it performs no new write and still acts only through `Mover.move`. Each new refusal I checked against what the system itself refuses: a locked or append-only item or folder, a folder without write access (on either side), a sticky folder where neither the item nor the folder is ours, a folder that changes parent without write access to itself, a copy to another volume without read access. I found none that refuses a step the system would have allowed. Safety suite on 64e523c: 131 of 131, including my Trash and second-volume preview tests (so a restore out of a disk image's Trash still works with the new check).

**Not established, routed to opus and sonnet:** the shipped app is sandboxed. The new check asks `faccessat(W_OK)` on the folder an item leaves, and for a Trash restore that folder is the Trash itself. In my tests the Trash is a disk image's, outside any sandbox. Whether the same question gets a yes for the real Trash inside the app sandbox, where the restore itself is allowed, no automated check shows: `scripts/sandbox-test.sh` undoes moves in the sandboxed app but trashes nothing, and the release smoke run never uses the Trash. If the answer there were no, undo of a "Move to Trash" step would be refused in the shipped app although it worked before. Suspected risk only; it needs one live undo of a trashed item in the sandboxed build.

### App model: read and found sound (2026-11-28)

`AppModel.swift`, `RuleDrafts.swift`, `SquaredAwayFilesApp.swift` and `AppInfo.swift` read in full. One request at a time with generation checks; stale previews cannot be applied; apply only from the visible preview; undo by the shown run's id; `shutdown()` waits for apply and undo before releasing folder access; `apply()` can only throw before any change, so the "failed" sheet never hides a partial run; release builds always use the live engine (the mock and `SQUAREDAWAY_SUPPORT_DIR` exist only under DEBUG).

### Suspected, routed to mythos (durability lane)

`PrivateFiles.writeAtomic`/`writeNew` (`RootAccess.swift:344-393`) use `fsync`, not `F_FULLFSYNC`, for bookmarks and rule sets. The rename is atomic (`atomicRuleSavesExposeOnlyWholeVersions` and `failedRuleReplacementPreservesLastCompleteSave` PASS), so no half-written rule set is ever visible to a reader. What survives power loss is **not established**: that needs a power-loss rig.

### New coverage

- `CrossVolumeSafetyTests` (both tests) now run on real sparse APFS disk images in the jail temp root (`SafetyDiskImage` in TestSupport). They had been skipped since they were written. Both PASS. The original's Trash step is asserted to land in the test image's `.Trashes`, never `~/.Trash`.
- `copyCleanupRetryAfterUnlockFinishesWithoutRepeatingRestore` PASS (AS-012 retry).
