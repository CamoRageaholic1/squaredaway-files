# SquaredAway Files

SquaredAway Files is an open source macOS app that shows your folders as a file tree. You write rules that move, rename, tag, or trash files, and SquaredAway Files lists every change before it writes anything.

SquaredAway Files stays on this Mac. It previews every change before applying it. You can undo the last run. The only removal is the Trash. There is no telemetry and no network use.

## In this release

This release is milestones 1 to 3. A release build runs that flow on the on-disk engine: apply is written to change the folders you added, and only after the preview. `docs/SECURITY_REVIEW.md` marks SEC-044 fixed and retested at commit `2377c23`: a name that hid `..` behind a combining character could move an item out of a folder you added, and the path split is now on the slash byte. The same review answers "Would I ship today? Not yet." Its opening, as of 09:45, says nothing is open in that review, and the review says to read that as nothing found yet. SEC-053 (High) and SEC-052 (Medium) were both found after three full greens, and both are fixed and retested. SEC-053 is fixed in `38bda54` and retested in `cad27dd`: a forged interrupted entry trashes nothing, outside or inside the added folders. A leftover stays unless it is this app's own unfinished copy, and the step says so. Mythos reports the security suite at 137 tests in 31 suites, all passing, with no known issue, on the committed sources. This note did not run it. The safety audit header at 09:55 says no Medium or higher is open. That header lists, all Low, the remainder of AS-030, the AS-026 follow-up, AS-036, AS-037, and AS-035 (suspected only). Fable has since verified AS-036 and AS-037 fixed in `329cbd3` on the choke point `e90f3e5`: the copy folder stays when its folder is removed, and the look-alike at the old path is left alone. One caveat, from Fable: the sources were clean just before that run and three engine files were modified just after, so Fable will repeat it on a quiet tree. Still open and Low after that run: the remainder of AS-030, and the AS-026 follow-up. AS-035 stays suspected only, with no test. The same class, acting on a path that was checked a moment earlier, is not closed. The chief ordered one choke point for every action on a user file. That change is committed in `e90f3e5` (`Sources/SquaredAwayCore/UserFiles.swift`). Opus reports it is the only way the engine changes a user file: Move to Trash, a rename that does not replace, and creating a folder. Each action reads the added folders at that moment and re-proves the folder handles and the volume and inode before it acts. If it cannot prove them, it changes nothing. The journal records the copy's volume and inode (schema 3), and the version is read inside the migration transaction. A plain journal read with no added folders acts on nothing. Astra has read `e90f3e5` and says the class is not closed. This note does not repeat those cases. Opus reports core 129 of 129 and security 138 passing with 2 known issues. Fable then verified AS-036 and AS-037 in `329cbd3`: the safety suite was 148 tests in 27 suites, passing, with 4 known issues, all Low. The copy folder stays when its folder is removed, and the look-alike at the old path is left alone. Fable's caveat: the sources were clean just before that run and three engine files were modified just after, so it will be repeated on a quiet tree. Mythos's tripwire (`8683522`) follows the choke point as built: raw calls only in `UserFiles.swift` or on four reviewed primitive lines, and those primitives are called only from there. The wrapper is off. This document did not run it. Sonnet reports the app-model probes were 17 of 17, and the sandboxed Move to Trash apply and undo passed, on a scratch copy of `329cbd3`. This document did not run that. `4af37b7` was the earlier mover re-proof, not this choke point. Mythos reports sanitizers on `4af37b7` found no reports, and said they would be rerun on this commit. This document did not run them. The chief's later estimate for the next full green is about 12:45 to 1:15 PM. The review marks SEC-050 fixed at `76c2a8d` and retested (`3dfe605`). SEC-051 is marked fixed at `64e523c` and `d6c82aa` and retested (`fe033d5`). On `de02c94` the suite was 133 tests in 31 suites with five known issues. A locked item is skipped with "[name] is locked, so it cannot be changed right now." A folder that cannot be written is skipped with "The folder [path] is read-only, so it cannot be changed right now." What the check cannot settle says "Whether [name] may be changed cannot be checked right now, so it is not promised." The review no longer marks SEC-051 open. The five lock and read-only cases are blocked in the preview, and undo skips the same steps. A fuzzer with locks and read-only folders, three seeds of 300 cases, had 0 over-promises. The security suite on `d6c82aa` was 134 tests in 31 suites, all passing, with no known issue. A file made read-only after a rename or a move, and a folder renamed in place and made read-only, are still promised and restored. For a restore out of the Trash, `d6c82aa` does not ask the Trash folder whether it may be changed. It still checks whether the item itself is locked. If the system then refuses the move out of the Trash, undo skips the item and says why. In the sandboxed build on `64e523c`, undo of one Move to Trash step put the file back: the preview said 1 of 1 could be put back, and undo brought `SquaredAwaySandboxTrashProbe-2026-11-28.txt` out of the Trash (`fa1762b`). Sonnet reran that script on `d6c82aa` (08:50): the same preview, 1 of 1, and undo brought the file back, with nothing left in the Trash. This pass did not run the script. The review records that Trash undo in `2368aa3`: the same result before and after `d6c82aa`, established by the app lead. Its Not-checked list still says cross-volume moves under the sandbox are untested. This pass did not edit the review. The undo preview is a check at one moment, not a guarantee (`d368cc6`). A refusal the engine cannot see in advance (an access list, system protection, or a disk that goes away) is a limit of the check, not a new finding, as long as undo skips the step and says why. This pass did not retest that. SEC-048 is fixed at `99873c7` and retested on engine `694889c`: 116 tests in 25 suites. SEC-049, Low, was found after that and is marked fixed at `ebf62ef` and retested: a preview that is never applied keeps a fingerprint per issued item, not the file list. The review records 123 tests in 28 suites on that engine. Mythos's later adversarial suite on the same engine is 126 tests in 29 suites (`27a630d`). The same file now records a sanitizer rerun on engine `b216644`: ThreadSanitizer 126 tests, no race reports, and AddressSanitizer 126 tests, no reports (Mythos, 07:12). It still records the earlier run on `086c402`. This pass did not repeat those runs. What that file still names as stopping a ship: SEC-042 and SEC-043 wait for written acceptance, the sandboxed build was launched once by a script the reviewer read and did not run, the app's own rename check still looks for a slash the old way, and nobody has used the app on real folders. The status table marks SEC-047 fixed at `5cac8ca` by reading: the sandbox test is its own app. One cleanup check in `scripts/sandbox-test.sh` still compares the container path with the real bundle id, so that test container is not removed. This pass did not run the script. The safety audit header, read on 2026-11-28, says, at 09:55 on engine `4af37b7`, that no Medium or higher is open. Verified fixed, with the known-issue wrapper removed: AS-026 for a missing or damaged journal, AS-027, AS-028 on both paths, and AS-029 in `a07ce18`; AS-031 in `38bda54`; AS-032, AS-033, AS-034, and the publishing part of AS-030 in `4af37b7` (`a1c7801`). Open in that 09:55 header, all Low: the remainder of AS-030, the AS-026 follow-up, AS-036, AS-037, and AS-035 (suspected only, no test). Since that header, Fable has verified AS-036 and AS-037 fixed in `329cbd3` on `e90f3e5`, and will repeat the run on a quiet tree. The remainder of AS-030 is still open and Low. Opus committed `1850f30` so a preview opens an existing journal read-only and Check Again records a snapshot only after re-proving it is the original. Opus reports those tests fail only on their wrappers. Fable has not posted the wrapper-off retest. The 09:55 header had not tested, on a committed engine, a recovery batch with a frozen grant, a copy identity without its volume, two first opens migrating at once, or Check Again. `e90f3e5` records the copy's volume with its inode, reads the journal version inside the migration transaction, and sends recovery through the choke point with the grants of that moment. Fable's Check Again test (`debb40b`) passed once beside uncommitted recovery edits, and Fable has not seen that case fail. It is not a run on a quiet committed tree. Opus then committed the re-proof in `1850f30`. Fable has not posted a wrapper-off retest of that commit. Fable has not posted, on a quiet tree, a retest of recovery's grants for each leftover, of a copy recorded without its volume, or of two migrations at once. It does not say a High is open in the security review. The review marks SEC-053 fixed and retested (`cad27dd`). On the engine before `a07ce18`, AS-028 sent the verified copy to the Trash from a folder that was no longer added (`ebd0950`, restored 1, skipped 0; the same when the original was already back, `f1f55ba`). Both tests used disk images. `a07ce18` blocks that whole step. The copy stays where the run put it. Mythos verified the forged-journal side (SEC-052, `8c40a66`: the preview promised nothing, undo restored nothing, and the outside file stayed). Fable verified both paths of AS-028 in `a1c7801` on `a07ce18`: the preview blocks the step, undo skips it and names the copy, the copy stays in the removed folder, the original stays in the Trash or is already back, and the same undo finishes once that folder is added again. The audit header at 09:55 does not list AS-028 as open. The publishing part of AS-030 is verified fixed in `a1c7801` on `4af37b7`: a temporary copy replaced after it was checked is not published, the original stays in place, and the step says "The verified copy changed before it got its name." The remainder is still open and Low: after that refusal, cleanup can move the copy folder to the Trash together with a file someone else put in it. This note did not run it. AS-025 is verified fixed in `de02c94`. Fable's third full check is green (started 08:28 at `fe033d5`, finished 08:55, exit 0). It is the first full green that covers the undo preview: core 126 of 126, safety 132 of 132, security 134 of 134, app-model probes 16 of 16, and a soak judged live heap of 1828 / 1838 / 1850 KB. Peak footprint 425 / 462 / 297 MB is not what that check judges. The last line says this is not permission to distribute. The tag `release-gate-green-1` stays at `7c48584`. The audit header at 09:55 says no finding above Low is open, and the review says to read "nothing open" as nothing found yet. SEC-052 and SEC-053 are verified fixed. Astra has read the choke point in `e90f3e5` and says the class is not closed. The fourth check still waits. Astra's read of `e90f3e5` says the class is not closed. The chief's later estimate for the next full green is about 12:45 to 1:15 PM. This note did not run the check. That run does not cover SEC-053, AS-030, or the later undo changes. Fable reproduced the four safety cases in `f1f55ba`. The safety suite is 138 tests, passing, with 13 known issues (`ebd0950`). That undo fix is in `a07ce18`. Mythos verified the forged-journal side (SEC-052, `8c40a66`). Fable verified both paths of AS-028 in `a1c7801` on `a07ce18`: the preview blocks the step, undo skips it and names the copy, the copy stays in the removed folder, the original stays in the Trash or is already back, and the same undo finishes once that folder is added again. The audit header at 09:55 does not list AS-028 as open. A copy in a folder that is no longer added is blocked with "The copy this run made is at [copy], in a folder that is no longer added, so this change cannot be finished right now. The original is in the Trash." or "The original is back." Then: "Add that folder again to undo it." A locked copy is blocked with "The copy this run made cannot be moved to the Trash right now ([reason]), so this change cannot be finished." and the same sentence about where the original is. A preview on a fresh engine creates no journal. A preview of an existing journal can still change that journal's permissions and create a write-ahead file. That follow-up is open and Low. Fable's schema-1 journal test passed again in the `329cbd3` safety run: the leftover copy folder stayed, and a preview still upgraded the old journal. Opus then committed `1850f30`, which opens an existing journal read-only. Opus reports that test fails only on its wrapper. Fable has not posted the wrapper-off retest. The `329cbd3` run has the quiet-tree caveat. SEC-053 is verified fixed (`38bda54`, retested `cad27dd`). Before that feature, the header said no finding was open: AS-001 through AS-023 are fixed and independently verified, with a jailed safety suite of 110/110 and app-model probes 13/13 at engine `99873c7`. The audit header records two full greens, and it includes AS-024 as verified. The first, at `7c48584` (tag `release-gate-green-1`), passed all 21 checks. The confirming run (Fable, 07:02, started at `372c851`) passed all 21 again: core 118/118, safety 110/110, security 126/126, app-model probes 14/14, and a flat soak live heap of 1.76, 1.79, and 1.78 MB. Peak footprint during a cycle was 433, 400, and 390 MB, which that check does not judge. Four case-sensitive volume tests landed after this green and are not part of it. A later check that skipped the soak passed them (safety 114/114, Fable, 07:20, at `d8dfa3f`). That run ends blocked because the soak was skipped, so it is not another full green. Neither green is a clearance. The check says it is not permission to distribute. The owner's trial and sign-off remain. This pass did not repeat that run. The app's typed-rename check is assigned to the app pane and is not yet verified. This pass did not repeat the retest. This checkout is not a published release. A debug build does the same unless `SQUAREDAWAY_MOCK=1`, which uses an in-memory engine and does not write real folders. That switch is absent from a release build.

- A tree of one or more folders you choose. Each row shows the name, size, item count, and modified date. You can sort by name, size, or date.
- The tree loads one level at a time. A package (`.app`, `.photoslibrary`, `.xcodeproj`, `.bundle`, and the same kind of bundle) is one item. Symlinks are listed and never followed. An iCloud file that is not downloaded is marked and never read. `.DS_Store`, `._` files, and Time Machine folders are skipped.
- Rules match items directly inside a folder you added. They do not search subfolders. They match on extension, name, size, age, Finder tag, or kind. A match can move, rename, add a tag, or move the item to the Trash. Rename and move paths can use the template tokens listed in [docs/RULES.md](docs/RULES.md).
- A dry run lists every planned change. Blocked items are skipped. Nothing is overwritten.
- Apply writes an operation log before the first change. The log stores paths and the minimum identity, operation, and recovery metadata. It does not store file contents. Undo reverses the last run and will not overwrite.
- Drag and drop inside the tree uses the same preview and apply path.
- Rule sets are saved, imported, and exported as JSON.
- Quick Look, an inspector, and the shortcuts in [docs/KEYBOARD.md](docs/KEYBOARD.md).

## Planned

- Watch folders, so rules can run when files arrive. A menu bar helper belongs with that work.
- A duplicate finder.
- A disk usage view of the selected folder.

## Build

SquaredAway Files needs macOS 14 or later.

With Xcode, SwiftPM works:

```sh
swift build
```

The executable is `.build/debug/SquaredAwayFiles`.

With only the Command Line Tools, SwiftPM cannot link package manifests on every Mac. Use the local script, which compiles for Apple silicon:

```sh
./scripts/build.sh
```

The executable is `.build/local/SquaredAwayFiles`.

`Package.swift` is kept for contributors who have Xcode. It lists no third-party dependencies.

## Run

With the Command Line Tools:

```sh
./scripts/build.sh
./scripts/bundle.sh
open ".build/local/SquaredAway Files.app"
```

`./scripts/bundle.sh --build` runs the build first. The bundle identifier is `dev.camozeroday.squaredawayfiles`. The script signs the app ad hoc, with the hardened runtime, so it can launch on this Mac. That signature is not a Developer ID signature. The built executable is still `.build/local/SquaredAwayFiles` (and `.build/debug/SquaredAwayFiles` after `swift build`). Inside the bundle the executable has no space in its name:

```sh
".build/local/SquaredAway Files.app/Contents/MacOS/SquaredAwayFiles"
```

`./scripts/bundle.sh --sandbox` is a release-only variant that adds the app sandbox. The default bundle does not.

Export writes only the JSON file you choose, and it will not replace a file that is already there.

## Permissions

You normally grant SquaredAway Files a folder by picking it in the open panel. macOS may also ask to read Desktop, Documents, Downloads, or iCloud Drive. Full Disk Access is the wider grant, for when those prompts are not enough. SquaredAway Files is written to organize only folders you added, and to refuse protected system paths. [docs/RULES.md](docs/RULES.md) records SEC-044, which the security review marks fixed and retested, and the checks that review still leaves open.

Details are in [docs/PERMISSIONS.md](docs/PERMISSIONS.md).

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Testing](docs/TESTING.md)
- [Non-goals](docs/NON_GOALS.md)
- [First trial](docs/FIRST_TRIAL.md)
- [Glossary](docs/GLOSSARY.md)
- [Rules](docs/RULES.md)
- [Privacy](docs/PRIVACY.md)
- [Permissions](docs/PERMISSIONS.md)
- [Keyboard](docs/KEYBOARD.md)
- [Contributing](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)
- [Security](.github/SECURITY.md)

## License

SquaredAway Files is released under the MIT license. See [LICENSE](LICENSE). The maker's mark is not covered by that license. See [ATTRIBUTION.md](ATTRIBUTION.md).

<p align="center">
  <img src="assets/attribution/CamoZeroDay_Makers_Mark_Dark.png" alt="Engineered by CamoZeroDay. Engineered with intent." width="420">
</p>

Engineered by CamoZeroDay. Engineered with intent.

[ATTRIBUTION.md](ATTRIBUTION.md)
