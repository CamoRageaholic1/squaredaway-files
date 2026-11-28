# Changelog

## Unreleased

Not published. The scope of this release is milestones 1 to 3: a local file tree, rules, a preview before every change, apply, and undo.

Watch folders, a duplicate finder, and a disk usage view are not in this release.

### Added

- The user-facing name is SquaredAway Files. The app bundle is `SquaredAway Files.app`, the bundle identifier is `dev.camozeroday.squaredawayfiles`, and the support folder is `SquaredAway Files`. The Swift modules are `SquaredAwayCore` and `SquaredAwayFiles` (`eb01a07`). The built binaries are `.build/local/SquaredAwayFiles` and `.build/debug/SquaredAwayFiles`.
- Documentation for building, rules, privacy, permissions, keyboard shortcuts, and contributing.
- GitHub issue forms, a pull request safety checklist, and a security policy.

### Fixed

- SEC-049, Low. A preview that was never applied used to stay in memory with the full list of files, about 1.2 KB per file, until it was applied or until 4,096 newer previews replaced it. The registry now keeps a fingerprint of each issued item, not the items. Apply checks the plan it is handed against that record. Fingerprints older than 24 hours are dropped when the next preview is issued. Waiting fingerprints are capped at 400,000 (about 40 MB), and the newest preview is not dropped for that cap. Mythos retested this on `ebf62ef`: 24 abandoned previews of 2,000 files added 4.8 MB (203 KB each), down from 2.3 MB each. The security suite on that engine was 123 tests in 28 suites, all passing. This changelog did not repeat that run. This is not a published release.

### Changed

- The undo confirmation asks the engine what can be put back before it lists the run (`1755c2b`). The sheet opens on "Checking what can be put back…". When some changes are blocked it says "N of M changes can be put back; K cannot right now." The Undo button counts only the ones that are not blocked, and it stays off at zero. If the check fails, nothing is offered. AS-025 is open: a later step can be marked blocked and still be restored when an earlier step in the same undo makes it possible (`ec16d49`). The carry-forward for that is not committed. SEC-050's containment check is committed in `76c2a8d`: a recorded path is asked whether it sits inside the added folders before anything looks at that path, and a path outside them is skipped with "It is outside the folders you added." The same-answer test is still wrapped as a known issue, and no retest of `76c2a8d` is posted, so this changelog does not call SEC-050 verified. Sanitizers were clean on `bfe4f63` (131 tests, no reports) and have not been posted again on `76c2a8d`. The tag `release-gate-green-1` stays at `7c48584`. The third full check has not started. This changelog did not open the sheet or retest the check. This is not a published release.
- The first full local check, `scripts/check.sh`, passed on commit `7c48584` (tag `release-gate-green-1`): 21 of 21 checks, including core 118/118, safety 110/110, security 123/123, app-model probes 13/13, and a 100,000-file soak that planned and restored every file. Live heap after each cycle was 15.5, 24.6, and 33.8 MB. A later pinned soak on `19e9e17`, which drains the listing's autorelease pool, measured a flat live heap of 1.80, 1.76, and 1.77 MB. The peak footprint during a cycle did not drop (434, 434, and 497 MB). A confirming full check then passed all 21 checks (Fable, 07:02, started at `372c851`): core 118/118, safety 110/110, security 126/126, app-model probes 14/14. Its soak live heap was 1.76, 1.79, and 1.78 MB. Peak footprint during a cycle was 433, 400, and 390 MB, which that check does not judge. Four case-sensitive volume tests landed after this green and are not part of it. A later check that skipped the soak passed them (safety 114/114, Fable, 07:20, at `d8dfa3f`). That run ends blocked because the soak was skipped, so it is not another full green. This changelog did not repeat the run. The check's own last line says a pass is not permission to distribute. The owner has not signed off, and nobody has used the app on real folders. This checkout is still not a published release.
