DRAFT, NOT FOR POSTING

This file is a draft in the repository. Do not post it, attach it to a tag, or publish a download. There is no release. The `0.1.0` in the file name is the default of `SQUAREDAWAY_VERSION` in `scripts/bundle.sh`. It is not a git tag and not a published version.

Read on 2026-11-28: `docs/STATUS.md`, `docs/SAFETY_AUDIT.md`, `docs/SECURITY_REVIEW.md`, `docs/SECURITY_REQUIREMENTS.md`, `README.md`, and `scripts/bundle.sh`. These notes describe only what those sources support. This draft did not rebuild the app and did not repeat the smoke test.

## What works

A release build runs on the on-disk engine. `SQUAREDAWAY_MOCK=1` exists only in a debug build.

In this checkout the app can:

- Show one or more folders you choose, as a tree, one level at a time. A package is one item. Symlinks are listed and not followed. An iCloud file that is not downloaded is marked and not read.
- Match rules on extension, name, size, age, Finder tag, or kind. A match can move, rename, add a tag, or move the item to the Trash.
- List every planned change before it writes. Blocked items are skipped. A destination that already exists is not overwritten.
- Apply after that preview, write an operation log that does not store file contents, and undo the last run without overwriting.
- Save, import, and export rule sets as JSON. Export does not replace a file that is already there.
- Drag and drop inside the tree through the same preview. Quick Look and an inspector are in the app.

The status board records a smoke test on a temporary tree and a disposable support folder: preview, apply, and undo. That test was not repeated for this draft. It was not run on a real home folder.

The local build script, `scripts/build.sh`, compiles for `arm64-apple-macosx14.0`. The app bundle is `.build/local/SquaredAway Files.app`. The executable inside it is `SquaredAwayFiles`. The binaries `scripts/build.sh` and `swift build` produce are still `.build/local/SquaredAwayFiles` and `.build/debug/SquaredAwayFiles`.

`scripts/bundle.sh` signs that bundle ad hoc, with the hardened runtime (`codesign --sign -`). That is not a Developer ID signature and it is not notarization. `./scripts/bundle.sh --sandbox` is a separate release-only build that adds the app sandbox. The default bundle is not sandboxed.

## Known limitations

- The build is not signed with a Developer ID and it is not notarized. Apple's support page [Safely open apps on your Mac](https://support.apple.com/en-us/102445) (opened 2026-11-28, page date May 27, 2026) says macOS checks a Developer ID signature and, since Catalina, expects notarization. If Apple cannot check an app for malicious software, the alert on that page offers "Move to Trash" or "Done". If the developer cannot be verified and the app has not been notarized, the page says macOS cannot verify that the app is free of malware. If macOS decides the app was modified or damaged, it says the app cannot be opened. This draft did not download a built app through a browser, so it does not choose which of those alerts this binary produces. An ad-hoc signature is not a distribution signature.
- Developer ID signing and notarization need a paid Apple Developer account, and the owner has to do that enrollment. It has not been done.
- AS-008 is marked FIXED in `docs/SAFETY_AUDIT.md` (commit f7f9571). The status board records an independent retest. This draft did not repeat it. The audit header, read on 2026-11-28 after Fable's verification, says no finding in that file is open. AS-001 through AS-023 are fixed and independently verified, including AS-017 (`dcc0962` on apply, `074881d` on undo), AS-018 (`dcc0962`), AS-019 (`32de317`), AS-020 (`711c28f` and `d4203ca`), AS-021 (`5cac8ca`), AS-022, and AS-023. Fable records a jailed safety suite of 110/110 and app-model probes 13/13 at engine `99873c7`. Fable did not verify the rendered AS-021 banner or the quit alert in a live window. This draft did not repeat those runs. The audit header records two full greens, and it includes AS-024 as verified. The first, at `7c48584` (tag `release-gate-green-1`), passed all 21 checks. The confirming run (Fable, 07:02, started at `372c851`) passed all 21 again: core 118/118, safety 110/110, security 126/126, app-model probes 14/14, and a flat soak live heap of 1.76, 1.79, and 1.78 MB. Peak footprint during a cycle was 433, 400, and 390 MB, which that check does not judge. Four case-sensitive volume tests landed after this green and are not part of it. Neither green is a clearance. The check says it is not permission to distribute. The owner's trial and sign-off remain. This draft did not repeat that run.
- `docs/SECURITY_REVIEW.md` is pass 2, rewritten against engine `dcc0962` and updated in `a0162fc`. Its answer is "Would I ship today? Not yet, and it is close." Its opening says no Critical, High, or Medium finding is open, and every engine finding is fixed and retested. SEC-048 is fixed at `99873c7` and retested on engine `694889c`: 116 tests in 25 suites. SEC-049, Low, was found after that and is marked fixed at `ebf62ef` and retested. The review records 123 tests in 28 suites on that engine. SEC-044 and SEC-040 are marked fixed at `2377c23` and retested in that file. SEC-001 and SEC-008 are marked fixed there too. The same opening includes SEC-046 (`711c28f`), SEC-041 (`4eb7b42`), and SEC-045 (`9cb5950`: 90 days and at least the newest 200 finished runs, never an unfinished or needs-recovery run). It still records an earlier ThreadSanitizer run on engine `086c402`, 114 tests, no race reports. This draft did not repeat those runs. The status table marks SEC-047 fixed at `5cac8ca` by reading. SEC-042 and SEC-043 wait for the owner's written acceptance. The app's own rename check still looks for a slash. The review says that check is harmless now and is not yet verified. The safety audit lists no open finding.
- That review says a debug sandboxed build was launched once, by `scripts/sandbox-test.sh`, which the reviewer read and did not run. `scripts/bundle.sh` marks `--sandbox-debug` test-only. That flag now builds a separate app, "SquaredAway Files Sandbox Test.app", bundle id `dev.camozeroday.squaredawayfiles.sandboxtest`. The review table marks SEC-047 fixed by reading. A cleanup check in the script still compares the container path with the real bundle id. This draft did not run the script. The release `--sandbox` binary was only built and signed. This draft did not run either build. Nobody has used the app on real folders. The same review records an earlier ThreadSanitizer rerun on engine `dcc0962` with no race reports, and the full run named in the previous bullet. It also records a 20,000-file soak that passed, and a 100,000-file soak, three cycles, that restored every file. The journal was 192 MB after those three runs. This draft did not repeat those runs. An earlier safety run skipped two cross-volume tests because no second disk was configured. Later status lines say some cross-volume tests run on a test-owned disk image. This draft did not repeat those either.
- Rules plan only the direct children of a root. The status board records that as intended for this release.
- Watch folders, a duplicate finder, and a disk usage view are not in this release.
- Rules do not read the contents of a file. They do not do OCR or EXIF.
- The operation log stores paths and the minimum identity, operation, and recovery metadata. It does not store file contents. See `docs/PRIVACY.md`. A sandboxed build keeps its support folder in the container for `dev.camozeroday.squaredawayfiles`. The default bundle is not sandboxed, and its support folder is `~/Library/Application Support/SquaredAway Files/`.
- macOS 14 or later. The scripted build is Apple silicon only.

## Not a release

Do not tag this, upload a zip, or write a Homebrew cask from this draft. The checklist in `RELEASE_CHECKLIST.md` starts with the release gate. Until the owner signs off, these notes stay in the repo.
