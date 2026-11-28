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

As of 2026-11-28 the gate is not met. `docs/SECURITY_REVIEW.md` pass 2, rewritten against engine `dcc0962` and updated in `a0162fc`, answers "Would I ship today? Not yet, and it is close." Its opening says no Critical or High finding is open, and one Medium is open: SEC-048. SEC-044 and SEC-040 are marked fixed at `2377c23` and retested in that file. Every other engine finding in that opening is fixed and retested, including SEC-046, SEC-041, and SEC-045 (`711c28f`, `4eb7b42`, `9cb5950`). Its last full run is engine `086c402`, 114 tests, no race reports. This checklist did not repeat that run. The "What stops me" paragraph still names SEC-047. The status table marks SEC-047 fixed at `5cac8ca` by reading. `docs/SAFETY_AUDIT.md`, header read the same day, says AS-001 through AS-019 are fixed and independently verified, including AS-017, AS-018, and AS-019. This checklist did not repeat that check. The same header is not a clearance. It lists AS-021 Medium open, plus AS-020, AS-022, and AS-023, all Low. The app code now asks before quitting during Apply and shows a banner when a recent run did not finish. The editor code keeps an unedited condition and refuses an out-of-range size or day count. Fable has not verified those. This checklist did not repeat them. Fable's later status line marks AS-020 verified fixed. The header, read after that line, still names AS-020. This checklist did not repeat that check. The header still names AS-022 and AS-023. No open High or Critical is listed in that file. The full release check has not been seen green there.

## 1. Findings

Open High and Critical safety and security findings are zero, or you have accepted each remaining one in writing.

Owner: the written acceptance, if any finding stays open.

The three test suites (`Tests/ArborCoreTests`, `Tests/ArborCoreSafetyTests`, `Tests/ArborSecurityTests`) are green on the commit you are cutting. The safety audit's live run left two cross-volume tests skipped because no second disk was configured. A release cut needs that gap closed or called out in the notes.

## 2. Use on real folders

Owner: run the app yourself on folders you care about, for long enough that you are satisfied. A temporary-tree smoke test does not meet this step.

## 3. Version

Owner: pick the version number.

`scripts/bundle.sh` uses `ARBOR_VERSION` and defaults it to `0.1.0`. That default is not a release. Set the version on purpose. Do not tag a commit just because the script contains `0.1.0`.

The bundle script rejects an `ARBOR_VERSION` or `ARBOR_BUILD` that is not a plain number of the `1.2.3` / `42` shape. The status board records that check. This checklist did not re-run it.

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
