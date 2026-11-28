# Waiting for the owner

Kept by the chief while the owner is away. Nothing here blocks the team; each item needs the owner's word before a release. Newest first.

## Where it stands (2026-11-28 06:10)
The local release gate (`scripts/check.sh`) passed all 21 checks for the first time at commit `7c48584`, tagged `release-gate-green-1`: core 118/118, data-integrity 110/110, security 123/123, app probes 13/13, and the 100,000-file soak. No Critical, High or Medium finding is open. The soak is judged on live memory after each cycle (changed from one resident-size sample taken mid-cycle; the 64 MB limit is unchanged). SEC-049 (Low: abandoned previews held in memory) was found and fixed tonight. The gate covers local verification only: the release gate also needs your sign-off and your trial on real folders (item 8).

## Open as of 2026-11-28 09:45 (supersedes the "Where it stands" paragraph until closed)
- **SEC-053 (High, open):** crash recovery, which runs when the app reads its journal at launch, sends whatever sits at the journal's recorded temporary path to the Trash with no check. A forged journal entry gets a never-added file or folder trashed. Needs someone who can already write the app's support folder. Found by the class sweep (mythos, and astra independently). The three green checks (04:38, 07:02, 08:55) all passed with this present: none is a clearance. Fix in progress.
- **AS-030 (Medium, open)** and AS-031 to AS-035 (Low): windows in a move between two disks where a folder removed mid-run, or a swapped temporary file, is still acted on. Reproduced by fable from astra's read. Fixes follow SEC-053.
- **Fixed and retested today:** SEC-052 / AS-028 (Medium), SEC-049, SEC-050, SEC-051, AS-024, AS-025, AS-027, AS-029.
- **A question for you (mythos, 09:31):** the list of added folders is a file in the same support folder as the journal. In the sandboxed build only this app can mint the bookmarks in it. In a build WITHOUT the sandbox, someone who can write that folder can also add a folder. Recommendation: ship only the sandboxed build. Your call.

## Suite (your decision, 2026-11-28): AI Log Analyzer and Backup Jobs join this product
Plan: `docs/SUITE_PLAN.md`. Work happens on branch `suite` in `/Users/dosisek/Projects/squaredaway-suite`; version 1 is untouched. Calls I made that you can overrule: logs first are Linux and Proxmox, then UniFi and SRX; providers are Anthropic and a local model first, OpenAI and Gemini next; plain browsable backups to an external drive first, then the UNAS; the AI client runs in its own process so the file engine never gets network access. **One question for you:** you already run Kopia hourly from both Macs. Is Backup Jobs meant to replace it, sit beside it, or cover what it does not?

## Needs your written answer (the security review cannot close these without it)
1. **SEC-042 (Low, residual).** Move to Trash checks the item, then trashes it. If another program swaps the parent folder in the last few microseconds, the wrong item could go to the Trash. It is detected afterwards and it is recoverable (Trash, never delete), but it cannot be fully prevented with the macOS Trash API. Accept this residual risk, yes or no? Details: `docs/SECURITY_REVIEW.md`.
2. **SEC-043 (Info, residual).** Adding a Finder tag to a file that has hard links also tags its other names, which may sit outside the chosen folder. That is how macOS tags work (the tag is on the file, not the name). Accept, or should tagging skip hard-linked files?

## Decisions the chief made that you can overrule
3. **Rules act on the top level of a chosen folder only**, never inside subfolders, in this release. Safer default; recursion would be a later opt-in feature.
4. **License: MIT.** Chosen at the start, never confirmed by you.
5. **Bare rule-set JSON without a version envelope is refused** on import.
6. **Name: "SquaredAway Files".** No exact-name hit on GitHub, Homebrew or the App Store. An unrelated app "Squared Away - Inventory Magic" exists. No trademark search has been run on any name.
7. **No GitLab push mirror** for this repo (your Forgejo repos normally have one), so Checkmk's "Forgejo push mirrors" check will warn about it.

8a. **Undo history is kept for 90 days and at least the newest 200 runs**, then pruned (SEC-045: the journal otherwise grows forever). A run that is unfinished or needs recovery is never pruned. Older runs can no longer be undone.

## Things only you can do
8. **Run it on your own folders.** The release gate needs this, and the security review says the same.
9. **Empty or restore from your Trash:** two test files are in your real Trash from early test runs, `large.bin` (256 MB) and an 11-byte `ArborSafety-trash-*` file. Harmless. Left alone because the Trash is yours.
10. **Full Disk Access (optional):** without it the app cannot list `~/.Trash`, so crash recovery of an interrupted Trash step falls back to "needs recovery" instead of finding the item by itself. Normal undo works without it.
11. **Signing and notarization** need a paid Apple Developer account. The sandboxed build exists but has never been launched and exercised by a person.
12. **Usage resets:** you have 2 Codex and 1 Claude reset. Astra ran out at about 00:50 and resets at 5:21 AM; a Fable pane took its seat as you ordered.

## Housekeeping the chief will do when every pane is quiet
13. The one-step internal rename: DONE for identifiers, modules and folders (`eb01a07`). Still to do once every pane has closed: the local folder `~/Projects/arbor`.
14. Purge the pre-rewrite history still sitting in the local reflog.
