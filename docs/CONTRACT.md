# Team contract

Chief of staff: Friday (the Claude Code session in terminal t16). Four builders plus a security reviewer, one pane each. Repo: `~/Projects/arbor`, branch `main`, local only.

## Who owns what (stay inside your paths)

| Pane | Agent | Owns | Never touches |
|---|---|---|---|
| `opus` | Opus (Anthropic) | `Sources/SquaredAwayCore/**` except `API.swift`, `Tests/SquaredAwayCoreTests/**`, `scripts/build.sh`, `scripts/test.sh`, `Package.swift` | `Sources/SquaredAwayFiles/**`, `Tests/SquaredAwayCoreSafetyTests/**` |
| `sonnet` | Sonnet (Anthropic) | `Sources/SquaredAwayFiles/**`, `scripts/bundle.sh`, `Resources/` | `Sources/SquaredAwayCore/**`, tests |
| `astra` | Astra (OpenAI) | `Tests/SquaredAwayCoreSafetyTests/**`, `docs/SAFETY_AUDIT.md` | all of `Sources/**` |
| `mythos` | Mythos (Anthropic) | `Tests/SquaredAwaySecurityTests/**`, `docs/SECURITY_REVIEW.md`, `docs/THREAT_MODEL.md` | all of `Sources/**`, other tests |
| `grok` | Grok (xAI) | `README.md`, `CONTRIBUTING.md`, `docs/*.md` except SPEC/CONTRACT/STATUS/CHANGES/SAFETY_AUDIT/SECURITY_REVIEW/THREAT_MODEL, `.github/**` | all code |
| chief | Friday | `Sources/SquaredAwayCore/API.swift`, `docs/SPEC.md`, `docs/CONTRACT.md`, `docs/CHANGES.md`, `ATTRIBUTION.md`, `LICENSE` | |

`Sources/SquaredAwayCore/API.swift` is the contract. Do not edit it. If you need a signature changed or added, append a request to `docs/CHANGES.md` (what, why, proposed signature) and keep working against the current one; the chief answers there.

## Status board
Each builder appends one line to `docs/STATUS.md` when a milestone-sized step lands: `YYYY-MM-DD HH:MM  <pane>  <what landed>  <what is next or blocked>`. Keep it short. The chief reads it.

## Build environment (read this, it is odd)
SwiftPM does NOT work on this Mac: the Command Line Tools `swift build` fails to link package manifests. There is no Xcode and no XCTest, only Swift Testing (`import Testing`, `@Test`, `#expect`). So:
- `scripts/build.sh` compiles SquaredAwayCore (as a module and static lib) and the Arbor executable with plain `swiftc` into `.build/local/`.
- Shell commands that call `swiftc` or `xcrun` must run outside any sandbox that blocks `xcrun`'s cache directory.
- `Package.swift` is kept for contributors who have Xcode. Keep it correct, never rely on it here.
- Opus owns making tests runnable locally (`scripts/test.sh`): compile SquaredAwayCore with `-enable-testing`, compile a test dir against the Testing framework in `/Library/Developer/CommandLineTools/Library/Developer/Frameworks`, run it. Astra and Opus both use that script.

## Safety invariants (the product's promise; tests exist for each)
1. Nothing changes on disk without a preview that the user applied. The planner never writes.
2. Never delete. The only removal is moving to the Trash (`FileManager.trashItem`).
3. Never overwrite. If the destination exists the item is blocked, not replaced.
4. Same-volume moves, and both steps of a case-only rename, use the kernel rename with atomic no-overwrite (`renamex_np` with `RENAME_EXCL`): same inode, tags and comments kept, no check-then-act window. Cross-volume is flagged and handled as copy, verify, then trash the source; never copy-then-delete.
5. Case-only renames go through a temporary name (two-step).
6. Packages are single items. Symlinks are never followed. iCloud placeholders are never read.
7. The intent is written to the operation log before the first change. Undo reverses in reverse order and never overwrites.
8. Protected paths (`/`, `/System`, `/Library`, `/Applications`, `/usr`, `/bin`, `/private`, the home folder itself, `~/Library`) can never be a source or destination.
9. Offline, no telemetry, no network code at all. The journal stores paths and the minimum identity, operation and recovery metadata, never the contents of user files.
10. No third-party dependencies.

## Git
Identity is already set in the repo (CamoZeroDay noreply). Commit only your own paths: `git add <your paths> && git commit -m "<pane>: <what>"`. If `.git/index.lock` exists, wait a few seconds and retry. Do not rebase, amend, force anything, add or change a remote, or push. A remote now exists: `origin` is a PRIVATE repo on the owner's home Forgejo server (local network only). Only the chief pushes to it. Nothing goes to GitHub, GitLab or any outside host until the owner says so; do not add mirrors, CI, or any integration that sends repo content elsewhere.

## Attribution
`ATTRIBUTION.md` and the About panel in the app carry the CamoZeroDay maker's mark. Sonnet builds the About panel. The asset is `Sources/SquaredAwayFiles/Resources/CamoZeroDay_Makers_Mark_Transparent.svg` (light artwork, transparent: it must sit on a dark surface). `assets/attribution/CamoZeroDay_Makers_Mark_Dark.png` is a pre-rendered 2240 x 1360 version on #151814 for tools that cannot draw SVG. Do not recolor or redraw the mark.

## Name: SquaredAway Files (owner's decision, 2026-11-28; replaces plain "SquaredAway")
The product is **SquaredAway Files**: two words, "SquaredAway" then "Files". The qualifier is there because an unrelated shipping app is called "Squared Away" (see `docs/research/NAME_CHECK.md`), so never shorten it to bare "SquaredAway" in anything a user sees.
- User-facing name everywhere: `SquaredAway Files`. App bundle: `SquaredAway Files.app`. Bundle identifier: `dev.camozeroday.squaredawayfiles`. Application Support folder: `SquaredAway Files`. Repo and package slug where spaces are not allowed: `squaredaway-files`.
- sonnet owns the app side (the `AppInfo` constant, bundle name and id, support folder, About panel, window titles, `bundle.sh` output, entitlements file name); grok owns the docs.
- Internal identifiers were renamed in one step on 2026-11-28 (commit after tag `pre-rename-2026-11-28`): modules `SquaredAwayCore` (engine) and `SquaredAwayFiles` (app), types `SquaredAwayEngine` and `SquaredAwayError`, folders `Sources/SquaredAway*` and `Tests/SquaredAway*`, environment names `SQUAREDAWAY_*`, markers `squaredaway:*`. Only this repo's local folder name (`~/Projects/arbor`) is unchanged, because the panes run in it. History files (`docs/STATUS.md`, `docs/CHANGES.md`, old briefs) keep the old names as written.
- Engine code must not hard-code the product name; it takes the support directory from the caller.

## Security review (added 2026-11-27)
Mythos (pane `mythos`) reviews security and durability and writes findings to `docs/SECURITY_REVIEW.md`. Mythos does not fix code. Opus fixes engine findings, Sonnet fixes app findings: when `docs/STATUS.md` names finding IDs for your pane, Critical and High come before new features. Say in `docs/STATUS.md` which commit fixed which ID so Mythos can retest. If you disagree with a finding, say why under it in `docs/CHANGES.md`; the chief decides.

## Release gate (owner's rule, 2026-11-27)
Nobody outside this team downloads Arbor until it is tried and true. Open source does not change that: an unproven file-moving tool with the owner's name on it is bad practice. So, until the owner personally signs off:
- The repo stays private. No GitHub, no public mirror, no public issue tracker.
- No release artifacts anywhere: no tagged release, no downloadable .app, .dmg or .zip, no Homebrew cask or tap, no package registry.
- Launch material in `docs/launch/` is draft only. Nothing is posted, announced or submitted.
- "Tried and true" means at least: every safety and security finding closed or accepted in writing by the owner, all three test suites green, and the owner has run it on his own real folders for a stretch and is satisfied. The owner decides when that bar is met, not the team.

## Ownership additions (2026-11-27)
- sonnet also owns `Sources/SquaredAwayCore/RootAccess.swift`, `Sources/SquaredAwayCore/RuleSetStore.swift` and their two test files in `Tests/SquaredAwayCoreTests/`. Opus reviews them.
- astra also owns `docs/SAFETY_COVERAGE.md` and `scripts/check.sh`.
- mythos also owns `docs/SECURITY_REQUIREMENTS.md`.
- grok also owns `docs/research/**`, `docs/launch/**`, `docs/examples/**`, `docs/USER_GUIDE.md`, `docs/FAQ.md`, `docs/TROUBLESHOOTING.md`, `docs/UX_COPY_REVIEW.md`.
- chief owns `docs/BACKLOG.md` and `Sources/SquaredAwayCore/APIShim.swift` (temporary).
- Work queue and the no-idle rule: `docs/BACKLOG.md`.

## Owner away (2026-11-28)
The owner has stepped away and left standing orders: every pane keeps working (`docs/BACKLOG.md`), and the chief answers permission prompts unless a command is hazardous to the computer. Do not stop to wait for a human. If Astra runs out of usage, a Fable pane (`fable`, brief `docs/briefs/fable-safety.md`) takes over Astra's paths and queue. The release gate is unchanged: nothing is published, pushed outside the home Forgejo, or made downloadable.
- 2026-11-28: Astra hit its usage limit. **fable** (pane `fable`, Anthropic) now owns `Tests/SquaredAwayCoreSafetyTests/**`, `docs/SAFETY_AUDIT.md`, `docs/SAFETY_COVERAGE.md` and `scripts/check.sh`, and commits its own work. Astra, if it returns, runs verification only and edits nothing.
