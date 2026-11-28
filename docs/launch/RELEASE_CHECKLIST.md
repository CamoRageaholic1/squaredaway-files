DRAFT, NOT FOR POSTING

This file is a draft in the repository. Do not post it, and do not carry out any step except as a private note. Creating a GitHub repository, a release, a cask, or an Apple Developer account is out of scope until step 0 is signed.

"Owner" means the person who can sign the release gate. That work cannot be delegated to this checklist.

## 0. Release gate

Owner: the product stays private until you sign off in writing.

`docs/CONTRACT.md` says nobody outside the team downloads the app until it is tried and true. Until that sign-off:

- The repo stays private. No GitHub, no public mirror, no public issue tracker.
- No release artifacts: no tag, no downloadable .app, .dmg, or .zip, no Homebrew cask or tap, no package registry.
- Nothing in `docs/launch/` is posted, announced, or submitted.

Tried and true, in that contract, means every safety and security finding is closed or accepted by you in writing, all three test suites are green, and you have run the app on your own real folders for a stretch and are satisfied. You decide when that bar is met.

Stop here. The steps below are the sequence after that sign-off. They are not permission to do them now.

As of 2026-11-28 the owner's gate is not met. The automated check was green at `7c48584`, and a confirming run was green again at 07:02 (started at `372c851`). What remains is written acceptance of SEC-042 and SEC-043, a run on the owner's own folders, and the Lows the safety audit header at 09:55 still lists: the remainder of AS-030, the AS-026 follow-up, AS-036, AS-037, and AS-035 (suspected only). No Medium or higher is open in that header. SEC-052 and SEC-053 are verified fixed (SEC-053 in `cad27dd`). The same class is not closed: one choke point for every action on a user file is ordered and not committed. A test that fails until the one file exists is in `7a57bc5`, carried as a known issue. `4af37b7` re-proves grants and the verified copy on the mover; it is not the choke point. The fourth check waits on that choke point and on Astra's read. The chief's estimate for the next full green is about 13:00. Fable's third full check is green (started 08:28 at `fe033d5`, finished 08:55, exit 0). It is the first full green that covers the undo preview: core 126 of 126, safety 132 of 132, security 134 of 134, app-model probes 16 of 16, and a soak judged live heap of 1828 / 1838 / 1850 KB. Peak footprint 425 / 462 / 297 MB is not what that check judges. The last line says this is not permission to distribute. The tag `release-gate-green-1` stays at `7c48584`. This checklist did not run the check. That run does not cover SEC-053, AS-030, or the later undo changes. Fable reproduced the four safety cases in `f1f55ba`. The safety suite is 138 tests, passing, with 13 known issues (`ebd0950`). The undo fix is in `a07ce18`. Mythos verified the forged-journal side (SEC-052, `8c40a66`). Fable verified both paths of AS-028 in `a1c7801` on `a07ce18`: the preview blocks the step, undo skips it and names the copy, the copy stays in the removed folder, the original stays in the Trash or is already back, and the same undo finishes once that folder is added again. The audit header at 09:55 does not list AS-028 as open. A copy in a folder that is no longer added blocks the whole step, and the sentence says whether the original is in the Trash or is already back. A preview of an existing journal can still change that journal's permissions and create a write-ahead file. That follow-up is open and Low. Fable's schema-1 journal test (`26dd0bf`) passed once on a tree that also had uncommitted choke-point work, and it has not been run on a committed engine. In that run a preview still upgraded the old journal. Recovery left the leftover copy folder, its file, and the original in place. SEC-053 is verified fixed (`38bda54`, retested `cad27dd`). AS-026 for a missing or damaged journal, AS-027, AS-028 on both paths, and AS-029 are verified fixed in `a1c7801` on `a07ce18`. The existing-journal follow-up stays open and Low. `docs/SECURITY_REVIEW.md` pass 2, rewritten against engine `dcc0962` and updated in `a0162fc`, answers "Would I ship today? Not yet." Its opening, as of 09:45, says nothing is open in that review, and the review says to read that as nothing found yet. SEC-053 (High) and SEC-052 (Medium) were both found after three full greens, and both are fixed and retested. SEC-053 is fixed in `38bda54` and retested in `cad27dd`: a forged interrupted entry trashes nothing, outside or inside the added folders. A leftover stays unless it is this app's own unfinished copy, and the step says so. Mythos reports the security suite at 137 tests in 31 suites, all passing, with no known issue, on the committed sources. This note did not run it. The safety audit header at 09:55 says no Medium or higher is open. What it still lists, all Low, is the remainder of AS-030, the AS-026 follow-up, AS-036, AS-037, and AS-035 (suspected only). The same class, acting on a path that was checked a moment earlier, is not closed. The chief ordered one choke point for every action on a user file. That change is not committed. A test that fails until the one file exists is in `7a57bc5`, carried as a known issue. `b00e67a` stops that test from counting a function declaration as a call. `4af37b7` re-proves grants and the verified copy on the mover; it is not the choke point. Mythos reports thread and address sanitizers on the engine as committed at `4af37b7` found no reports. This document did not run them. The chief's estimate for the next full green is about 13:00. The review marks SEC-050 fixed at `76c2a8d` and retested (`3dfe605`). SEC-051 is marked fixed at `64e523c` and `d6c82aa` and retested (`fe033d5`). On `de02c94` the suite was 133 tests in 31 suites with five known issues. A locked item is skipped with "[name] is locked, so it cannot be changed right now." A folder that cannot be written is skipped with "The folder [path] is read-only, so it cannot be changed right now." The review no longer marks SEC-051 open. The five lock and read-only cases are blocked in the preview, and undo skips the same steps. A fuzzer with locks and read-only folders, three seeds of 300 cases, had 0 over-promises. The security suite on `d6c82aa` was 134 tests in 31 suites, all passing, with no known issue. A file made read-only after a rename or a move, and a folder renamed in place and made read-only, are still promised and restored. For a restore out of the Trash, `d6c82aa` does not ask the Trash folder whether it may be changed. It still checks whether the item itself is locked. If the system then refuses the move out of the Trash, undo skips the item and says why. In the sandboxed build on `64e523c`, undo of one Move to Trash step put the file back: the preview said 1 of 1 could be put back, and undo brought `SquaredAwaySandboxTrashProbe-2026-11-28.txt` out of the Trash (`fa1762b`). Sonnet reran that script on `d6c82aa` (08:50): the same preview, 1 of 1, and undo brought the file back, with nothing left in the Trash. This pass did not run the script. The review records that Trash undo in `2368aa3`: the same result before and after `d6c82aa`, established by the app lead. Its Not-checked list still says cross-volume moves under the sandbox are untested. This pass did not edit the review. The undo preview is a check at one moment, not a guarantee (`d368cc6`). A refusal the engine cannot see in advance (an access list, system protection, or a disk that goes away) is a limit of the check, not a new finding, as long as undo skips the step and says why. This checklist records that retest from `fe033d5` and did not repeat it. Sanitizers on `d6c82aa` are recorded in `2368aa3`: ThreadSanitizer 134 tests, no reports, and AddressSanitizer 134 tests, no reports. This checklist did not repeat that run. SEC-048 is fixed at `99873c7` and retested on engine `694889c`: 116 tests in 25 suites. SEC-049, Low, is marked fixed at `ebf62ef` and retested. The review records 123 tests in 28 suites on that engine. SEC-044 and SEC-040 are marked fixed at `2377c23` and retested in that file. The same opening includes SEC-046, SEC-041, and SEC-045 (`711c28f`, `4eb7b42`, `9cb5950`). The same file now records a sanitizer rerun on engine `b216644`: ThreadSanitizer 126 tests, no race reports, and AddressSanitizer 126 tests, no reports (Mythos, 07:12). It still records the earlier run on `086c402`. This checklist did not repeat those runs. What that file still names as stopping a ship: SEC-042 and SEC-043 wait for written acceptance, the sandboxed build was launched once by a script the reviewer read and did not run, the app's own rename check still looks for a slash the old way, and nobody has used the app on real folders. The status table marks SEC-047 fixed at `5cac8ca` by reading. `docs/SAFETY_AUDIT.md`, header read the same day after Fable's verification, says, at 09:55 on engine `4af37b7`, that no Medium or higher is open. Verified fixed, with the known-issue wrapper removed: AS-026 for a missing or damaged journal, AS-027, AS-028 on both paths, and AS-029 in `a07ce18`; AS-031 in `38bda54`; AS-032, AS-033, AS-034, and the publishing part of AS-030 in `4af37b7` (`a1c7801`). Still open, all Low: the remainder of AS-030, the AS-026 follow-up, AS-036, AS-037, and AS-035 (suspected only, no test). Not yet tested on a committed engine, per that header: a recovery batch with a frozen grant, a copy identity without its volume, two first opens migrating at once, and Check Again. It does not say a High is open in the security review. The review marks SEC-053 fixed and retested (`cad27dd`). On the engine before `a07ce18`, AS-028 sent the verified copy to the Trash from a folder that was no longer added (`ebd0950`, restored 1, skipped 0; the same when the original was already back, `f1f55ba`). Both tests used disk images. `a07ce18` blocks that whole step. The copy stays where the run put it. Mythos verified the forged-journal side (SEC-052, `8c40a66`: the preview promised nothing, undo restored nothing, and the outside file stayed). Fable verified both paths of AS-028 in `a1c7801` on `a07ce18`: the preview blocks the step, undo skips it and names the copy, the copy stays in the removed folder, the original stays in the Trash or is already back, and the same undo finishes once that folder is added again. The audit header at 09:55 does not list AS-028 as open. The publishing part of AS-030 is verified fixed in `a1c7801` on `4af37b7`: a temporary copy replaced after it was checked is not published, the original stays in place, and the step says "The verified copy changed before it got its name." The remainder is still open and Low: after that refusal, cleanup can move the copy folder to the Trash together with a file someone else put in it. This note did not run it. AS-025 is verified fixed in `de02c94`. The third full check recorded above is the one that covers the undo preview. Before that feature the header said no finding was open. AS-001 through AS-023 are fixed and independently verified. Fable records a jailed safety suite of 110/110 and app-model probes 13/13 at engine `99873c7`. This checklist did not repeat that check. The audit header records two full greens, and it includes AS-024 as verified. The first, at `7c48584` (tag `release-gate-green-1`), passed all 21 checks. The confirming run (Fable, 07:02, started at `372c851`) passed all 21 again: core 118/118, safety 110/110, security 126/126, app-model probes 14/14, and a flat soak live heap of 1.76, 1.79, and 1.78 MB. Peak footprint during a cycle was 433, 400, and 390 MB, which that check does not judge. Four case-sensitive volume tests landed after this green and are not part of it. A later check that skipped the soak passed them (safety 114/114, Fable, 07:20, at `d8dfa3f`). That run ends blocked because the soak was skipped, so it is not another full green. Neither green is a clearance. The check says it is not permission to distribute. The owner's trial and sign-off remain. This checklist did not repeat that run.

## 1. Findings

Open High and Critical safety and security findings are zero, or you have accepted each remaining one in writing.

Owner: the written acceptance, if any finding stays open.

The three test suites (`Tests/SquaredAwayCoreTests`, `Tests/SquaredAwayCoreSafetyTests`, `Tests/SquaredAwaySecurityTests`) are green on the commit you are cutting. The safety audit's live run left two cross-volume tests skipped because no second disk was configured. A release cut needs that gap closed or called out in the notes.

## 2. Use on real folders

Owner: run the app yourself on folders you care about, for long enough that you are satisfied. A temporary-tree smoke test does not meet this step.

## 3. Version

Owner: pick the version number.

`scripts/bundle.sh` uses `SQUAREDAWAY_VERSION` and defaults it to `0.1.0`. That default is not a release. Set the version on purpose. Do not tag a commit just because the script contains `0.1.0`.

The bundle script rejects an `SQUAREDAWAY_VERSION` or `SQUAREDAWAY_BUILD` that is not a plain number of the `1.2.3` / `42` shape. The status board records that check. This checklist did not re-run it.

## 4. Build

On the signed-off commit:

```sh
./scripts/build.sh
./scripts/bundle.sh
```

`scripts/build.sh` targets `arm64-apple-macosx14.0`. The product is `.build/local/SquaredAway Files.app`. The executable inside the bundle is `SquaredAwayFiles`. Confirm the default bundle is the hardened runtime and is not sandboxed, unless you deliberately pass `--sandbox`.

This step produces a local app. It is not a release artifact and it is not uploaded.

## 5. Developer ID and notarization

Owner: a paid Apple Developer Program membership, a Developer ID Application certificate, and notarization. Nobody else enrolls the account or holds the certificate.

The current script signs ad hoc (`codesign --sign -`). That signature is not Developer ID and not notarization. Apple's page [Safely open apps on your Mac](https://support.apple.com/en-us/102445) describes the alerts an unsigned or non-notarized app gets: Apple cannot check it for malicious software, or the developer cannot be verified. Do not tell users to bypass that warning as a distribution method.

Notarization is a separate submission to Apple. It is not done by `scripts/bundle.sh`.

## 6. Checksum

After the Developer ID signed and notarized app exists, record a checksum of the exact file you will hand out. The checksum is of that signed file, not of an ad-hoc local build.

## 7. GitHub repository and release

Owner: create the public repository, if you still want one, and turn on private vulnerability reporting. The security contact in `.github/SECURITY.md` is CamoZeroDay, through GitHub private vulnerability reporting. There is no email address. Reporting cannot be switched on until the repository exists.

Do not create that repository as part of writing this draft. Origin today is a private Forgejo remote. Only the chief pushes, and only there.

A GitHub Release, if you choose to have one, attaches the signed, notarized file and the checksum, and uses `RELEASE_NOTES_0.1.0.md` only after you have edited it to the version you actually cut. Delete the "draft, not for posting" line at that point, not before.

## 8. Homebrew cask

Owner: a cask or tap is a public download. It waits until the signed file and the public repository exist. Do not add a cask formula in this repo now.

## 9. Say what is still true

Before anyone reads the notes, they still have to match the app: preview before every write, undo, Trash only, no telemetry, top-level rules only, no watch folder. If any of that changed, rewrite the notes first. Do not announce from this draft as it stands.
