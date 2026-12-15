# Waiting for the owner

Kept by the chief while the owner is away. Nothing here blocks the team; each item needs the owner's word before a release. Newest first.

## Owner answers (2026-12-15, given to the chief in session)
1. **SEC-042:** accepted as a residual risk for v1.
2. **SEC-043:** accepted. Tagging a hard-linked file stays as macOS does it.
3. **Leftover copy folder:** accepted for v1. The post-v1 fix stays in `docs/BACKLOG.md`.
4. **Soak speed:** accepted for v1. P3 stays after the trial.
5. **Builds:** ship BOTH the sandboxed and the non-sandboxed build (this overrules the sandbox-only recommendation). The non-sandboxed build's weakness (anyone who can write the support folder can add a folder to the list) goes into Known limitations in the release notes and into `docs/SECURITY_REVIEW.md`. Chief's note: both builds now ship, so the first trial should exercise both; the sandboxed build has never been launched by a person.
6. **Backup Jobs:** a SEPARATE application, not part of SquaredAway Files. It will replace the owner's Kopia once it is proven. It moves to its own private Forgejo repo under CamoZeroDay with its history carried over (the chief confirms with the owner before creating the repo or pushing). Working name "Backup Jobs" (grok checks names later). The AI Log Analyzer stays in the SquaredAway suite.
7. to 12. **The chief's calls** (top-level rules only, MIT, versionless rule-set JSON refused, the name, no GitLab mirror, 90 days / 200 runs undo history): confirmed as they stand.
- **Team:** the owner restarted the full team on 2026-12-15 (seven seats). grok was retired the same day (its subscription ran out); an OpenAI Codex seat replaced it.
- **Backup Jobs repo (2026-12-15, after the split plan was read by mythos, fable-review and openai and the Backups gate was green):** YES to a private repo `CamoZeroDay/backup-jobs` on the home Forgejo, pushed only after every check in `docs/BACKUP_JOBS_SPLIT.md` passes. Name `backup-jobs` for now; the product rename stays one step before the first real run.
- **Still only the owner's:** the first trial on his own folders, the Developer ID Application certificate and the notarytool login, and sign-off.

## Where it stands (2026-11-28, 23:55 local)
The local release gate (`scripts/check.sh`) passed all 21 checks on the eighth full check, run on `d530e45` (sources identical to `85fd7ee`): core 148, safety 190, security 161, app 17, and the 100,000-file soak flat. The tag `release-gate-green-3` is local on `d530e45`. On your word, the chief pushed `main` `8717371` and tags 1 to 3 to the private Forgejo at 23:50. The engine stays frozen at `85fd7ee` for Astra's read and your trial.

The 09:45 list below is closed: SEC-053 was fixed and retested (`38bda54`). The security table (`docs/SECURITY_REVIEW.md`) lists two open items, both waiting for your written acceptance: SEC-042 and SEC-043. The gate is local verification only. It is not permission to distribute; your sign-off is still required.

## Needs your written answer
1. **SEC-042 (Low, residual).** Move to Trash checks the item, then trashes it. If another program swaps the parent folder in the last few microseconds, the wrong item could go to the Trash. It is detected afterwards and it is recoverable (Trash, never delete), but it cannot be fully prevented with the macOS Trash API. Accept this residual risk, yes or no? Details: `docs/SECURITY_REVIEW.md`.
2. **SEC-043 (Info, residual).** Adding a Finder tag to a file that has hard links also tags its other names, which may sit outside the chosen folder. That is how macOS tags work (the tag is on the file, not the name). Accept, or should tagging skip hard-linked files?
3. **A leftover copy folder (Low, a known limit; the chief's call (b) for version 1).** If the app is stopped in the few milliseconds after it creates a copy folder and before it records that folder's identity, the empty folder stays, and the step's message names it. A stop after the empty copy file is made, before that file's identity is recorded, leaves that one empty file in the folder too. Nothing is lost, the original stays where it was, and you can remove the folder by hand. Accept this limit for version 1, yes or no? The engine's post-v1 plan is in `docs/BACKLOG.md`.
4. **Soak speed (Low, measured).** The 100,000-file soak is about 12% slower than the earlier run (1877 s against 1672 s; the first cycle's apply is 51% slower). Memory is flat after each cycle, so there is no leak. Accept this for version 1, or hold for the speed fix first (`docs/BACKLOG.md`)?
5. **Sandboxed build only?** (mythos, 09:31.) The list of added folders sits in the support folder beside the journal. In the sandboxed build only this app can write its bookmarks there. In a build without the sandbox, anyone who can write that folder can add one. Recommendation: ship only the sandboxed build. No answer is on the board yet.
6. **Backup Jobs and Kopia** (suite, below). Does Backup Jobs replace your hourly Kopia, sit beside it, or cover what it does not?

## Waiting for the chief, not for you
- **Network disks.** Version 1 refuses SMB shares and other network disks the same way it refuses exFAT and FAT, because SMB shares on this Mac fail the same capability test. `docs/FAQ.md` names only exFAT and FAT32. No chief answer is on the board yet.
- **Astra's read of `85fd7ee`.** Not posted on the board since before 23:00. She was due back at 23:55.
- **The file-kill test.** Mythos aligns it to the folder test, as routed at 23:50. He then runs the security suite after Fable's MACHINE FREE line.

## Suite (your decision, 2026-11-28): AI Log Analyzer and Backup Jobs join this product
Plan: `docs/SUITE_PLAN.md`. Work happens on branch `suite` in `/Users/dosisek/Projects/squaredaway-suite`; version 1 is untouched. Calls I made that you can overrule: logs first are Linux and Proxmox, then UniFi and SRX; providers are Anthropic and a local model first, OpenAI and Gemini next; plain browsable backups to an external drive first, then the UNAS; the AI client runs in its own process so the file engine never gets network access. Question 6 above is the open one.

## Decisions the chief made that you can overrule
7. **Rules act on the top level of a chosen folder only**, never inside subfolders, in this release. Safer default; recursion would be a later opt-in feature.
8. **License: MIT.** Chosen at the start, never confirmed by you.
9. **Bare rule-set JSON without a version envelope is refused** on import.
10. **Name: "SquaredAway Files".** No exact-name hit on GitHub, Homebrew or the App Store. An unrelated app "Squared Away - Inventory Magic" exists. No trademark search has been run on any name.
11. **No GitLab push mirror** for this repo (your Forgejo repos normally have one), so Checkmk's "Forgejo push mirrors" check will warn about it.
12. **Undo history is kept for 90 days and at least the newest 200 runs**, then pruned (SEC-045: the journal otherwise grows forever). A run that is unfinished or needs recovery is never pruned. Older runs can no longer be undone.

## Things only you can do
- **Run it on your own folders.** The release gate needs this, and the security review says the same. `docs/FIRST_TRIAL.md` is the plan.
- **Empty or restore from your Trash.** Two test files from early runs are there: `large.bin` (256 MB) and an 11-byte `ArborSafety-trash-*` file. Harmless. Left alone because the Trash is yours.
- **Full Disk Access (optional).** Without it the app cannot list `~/.Trash`, so crash recovery of an interrupted Trash step falls back to "needs recovery" instead of finding the item by itself. Normal undo works without it.
- **Signing and notarization.** You have the paid Apple Developer account (you said so on 2026-11-29). This Mac has notarytool and stapler from the Command Line Tools, so no Xcode is needed. The Keychain holds only an "Apple Development" certificate. Shipping outside the App Store needs a **Developer ID Application** certificate (developer.apple.com, Certificates). Then store the notarization login in the Keychain yourself with `xcrun notarytool store-credentials`, so that secret never passes through an agent. The packaging script (BACKLOG P8) is written but not run until your sign-off. The sandboxed build exists but has never been launched and exercised by a person.
- **Sign-off.** Owner sign-off remains mandatory before any distribution, whatever the local gate says.

## Housekeeping the chief will do when every pane is quiet
- The one-step internal rename: DONE for identifiers, modules and folders (`eb01a07`). Still to do once every pane has closed: the local folder `~/Projects/arbor`.
- Purge the pre-rewrite history still sitting in the local reflog.
