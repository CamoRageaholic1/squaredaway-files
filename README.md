# SquaredAway Files

SquaredAway Files is an open source macOS app that shows your folders as a file tree. You write rules that move, rename, tag, or trash files, and SquaredAway Files lists every change before it writes anything.

SquaredAway Files stays on this Mac. It previews every change before applying it. You can undo the last run. The only removal is the Trash. There is no telemetry and no network use.

## In this release

This release is milestones 1 to 3. A release build runs that flow on the on-disk engine: apply is written to change the folders you added, and only after the preview. `docs/SECURITY_REVIEW.md` marks SEC-044 fixed and retested at commit `2377c23`: a name that hid `..` behind a combining character could move an item out of a folder you added, and the path split is now on the slash byte. The same review answers "Would I ship today? No." Its opening, as committed, names one open High as of 09:30 (SEC-053: recovery sends whatever the journal names as its temporary copy to the Trash, so a forged journal entry gets a never-added file or folder trashed at the next launch, with no click). The Medium found with it (SEC-052) is marked fixed since. The engine change is in `38bda54` and is not retested: a leftover is removed only when it is inside the folders added right now, it is this run's own temporary copy in the destination folder, and its identity was recorded before the copy. Otherwise it stays, and the step says "Something is left at [path]; it was not removed because it cannot be proven to be this app's own unfinished copy." A journal read with no grants touches no user file. The review file still names the High as open. The review marks SEC-050 fixed at `76c2a8d` and retested (`3dfe605`). SEC-051 is marked fixed at `64e523c` and `d6c82aa` and retested (`fe033d5`). On `de02c94` the suite was 133 tests in 31 suites with five known issues. A locked item is skipped with "[name] is locked, so it cannot be changed right now." A folder that cannot be written is skipped with "The folder [path] is read-only, so it cannot be changed right now." What the check cannot settle says "Whether [name] may be changed cannot be checked right now, so it is not promised." The review no longer marks SEC-051 open. The five lock and read-only cases are blocked in the preview, and undo skips the same steps. A fuzzer with locks and read-only folders, three seeds of 300 cases, had 0 over-promises. The security suite on `d6c82aa` was 134 tests in 31 suites, all passing, with no known issue. A file made read-only after a rename or a move, and a folder renamed in place and made read-only, are still promised and restored. For a restore out of the Trash, `d6c82aa` does not ask the Trash folder whether it may be changed. It still checks whether the item itself is locked. If the system then refuses the move out of the Trash, undo skips the item and says why. In the sandboxed build on `64e523c`, undo of one Move to Trash step put the file back: the preview said 1 of 1 could be put back, and undo brought `SquaredAwaySandboxTrashProbe-2026-11-28.txt` out of the Trash (`fa1762b`). Sonnet reran that script on `d6c82aa` (08:50): the same preview, 1 of 1, and undo brought the file back, with nothing left in the Trash. This pass did not run the script. The review records that Trash undo in `2368aa3`: the same result before and after `d6c82aa`, established by the app lead. Its Not-checked list still says cross-volume moves under the sandbox are untested. This pass did not edit the review. The undo preview is a check at one moment, not a guarantee (`d368cc6`). A refusal the engine cannot see in advance (an access list, system protection, or a disk that goes away) is a limit of the check, not a new finding, as long as undo skips the step and says why. This pass did not retest that. SEC-048 is fixed at `99873c7` and retested on engine `694889c`: 116 tests in 25 suites. SEC-049, Low, was found after that and is marked fixed at `ebf62ef` and retested: a preview that is never applied keeps a fingerprint per issued item, not the file list. The review records 123 tests in 28 suites on that engine. Mythos's later adversarial suite on the same engine is 126 tests in 29 suites (`27a630d`). The same file now records a sanitizer rerun on engine `b216644`: ThreadSanitizer 126 tests, no race reports, and AddressSanitizer 126 tests, no reports (Mythos, 07:12). It still records the earlier run on `086c402`. This pass did not repeat those runs. What that file still names as stopping a ship: SEC-042 and SEC-043 wait for written acceptance, the sandboxed build was launched once by a script the reviewer read and did not run, the app's own rename check still looks for a slash the old way, and nobody has used the app on real folders. The status table marks SEC-047 fixed at `5cac8ca` by reading: the sandbox test is its own app. One cleanup check in `scripts/sandbox-test.sh` still compares the container path with the real bundle id, so that test container is not removed. This pass did not run the script. The safety audit header, read on 2026-11-28, names ten open findings, none above Medium (Fable, 2026-11-28 09:35). Medium: AS-028 and AS-030. Low: AS-026, AS-027, AS-029, and AS-031 through AS-035 (AS-035 suspected only). Nothing is destroyed in any of them. The security review still names SEC-053 as an open High. On the engine before `a07ce18`, AS-028 sent the verified copy to the Trash from a folder that was no longer added (`ebd0950`, restored 1, skipped 0; the same when the original was already back, `f1f55ba`). Both tests used disk images. `a07ce18` blocks that whole step. The copy stays where the run put it. Mythos verified the forged-journal side (SEC-052, `8c40a66`: the preview promised nothing, undo restored nothing, and the outside file stayed). Fable has not posted the ordinary-path safety retest, and the audit still lists AS-028 as an open Medium. AS-030, reproduced in `73048af` before `38bda54`: a temporary copy replaced after it was checked is published, the original goes to the Trash, and the step is reported done. This note did not run that test. `38bda54` changes how that copy is published, and Fable has not retested AS-030 on it. AS-025 is verified fixed in `de02c94`. Fable's third full check is green (started 08:28 at `fe033d5`, finished 08:55, exit 0). It is the first full green that covers the undo preview: core 126 of 126, safety 132 of 132, security 134 of 134, app-model probes 16 of 16, and a soak judged live heap of 1828 / 1838 / 1850 KB. Peak footprint 425 / 462 / 297 MB is not what that check judges. The last line says this is not permission to distribute. The tag `release-gate-green-1` stays at `7c48584`. The chief will not move it, and will not start a fourth full check, while a finding above Low is open in either review file. Both class sweeps are posted complete (Astra's source-side sweep, and Mythos's journal-side sweep in `8c40a66`). Still above Low: the review still names SEC-053 as an open High (engine change `38bda54`, not retested), and the audit still lists AS-028 and AS-030 as open Mediums. SEC-052 is verified fixed. This note did not run the check. That run does not cover SEC-053, AS-030, or the later undo changes. Fable reproduced the four safety cases in `f1f55ba`. The safety suite is 138 tests, passing, with 13 known issues (`ebd0950`). That undo fix is in `a07ce18`. Mythos verified the forged-journal side (SEC-052, `8c40a66`). Fable has not posted the ordinary-path AS-028 retest, and the audit still lists AS-028 as an open Medium. A copy in a folder that is no longer added is blocked with "The copy this run made is at [copy], in a folder that is no longer added, so this change cannot be finished right now. The original is in the Trash." or "The original is back." Then: "Add that folder again to undo it." A locked copy is blocked with "The copy this run made cannot be moved to the Trash right now ([reason]), so this change cannot be finished." and the same sentence about where the original is. A preview on a fresh engine creates no journal. A preview of an existing journal can still change that journal's permissions. That follow-up is open. SEC-053's engine change is `38bda54`, and Mythos has not retested it. Before that feature, the header said no finding was open: AS-001 through AS-023 are fixed and independently verified, with a jailed safety suite of 110/110 and app-model probes 13/13 at engine `99873c7`. The audit header records two full greens, and it includes AS-024 as verified. The first, at `7c48584` (tag `release-gate-green-1`), passed all 21 checks. The confirming run (Fable, 07:02, started at `372c851`) passed all 21 again: core 118/118, safety 110/110, security 126/126, app-model probes 14/14, and a flat soak live heap of 1.76, 1.79, and 1.78 MB. Peak footprint during a cycle was 433, 400, and 390 MB, which that check does not judge. Four case-sensitive volume tests landed after this green and are not part of it. A later check that skipped the soak passed them (safety 114/114, Fable, 07:20, at `d8dfa3f`). That run ends blocked because the soak was skipped, so it is not another full green. Neither green is a clearance. The check says it is not permission to distribute. The owner's trial and sign-off remain. This pass did not repeat that run. The app's typed-rename check is assigned to the app pane and is not yet verified. This pass did not repeat the retest. This checkout is not a published release. A debug build does the same unless `SQUAREDAWAY_MOCK=1`, which uses an in-memory engine and does not write real folders. That switch is absent from a release build.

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
