DRAFT. NOT IN VERSION 1. NOT FOR POSTING. NO CODE.

This note follows `docs/SUITE_PLAN.md` (chief, 2026-11-28). Where they differ, the plan wins. Version 1 is unchanged. The insights design stays in `docs/V2_AI_INSIGHTS.md` and is not rewritten here. Nothing in this file is a reason to change the version 1 engine, the app, or the tests.

## What was decided

On 2026-11-28 the owner decided that AI Log Analyzer and Backup Jobs join this product. His earlier word the same morning still stands: a working product first. Version 1 (SquaredAway Files) is not delayed, not widened, and not touched by the new parts.

The new parts are written on branch `suite`, in the worktree `/Users/dosisek/Projects/squaredaway-suite`. Nothing for them is written under this checkout's `Sources`, `Tests`, or `scripts`. `main` is version 1. `suite` is rebased or merged from `main` by the chief only, and it reaches `main` only after the gates in the plan, section 6.

The same morning the sheet "macOS Project Specs" was read as five projects that might share a product. Four could live here later: File Organizer (this product, version 1), Backup Jobs, System Monitor, and AI Log Analyzer. The USB Security Key tab is hardware and stays a separate project. The owner has decided two of the four join. System Monitor is not decided, and no spec for it was copied into this repo.

Copied specs: `docs/specs/AI_LOG_ANALYZER.md` and `docs/specs/BACKUP_JOBS.md`. The sheet stays the source of those tabs. If a spec and the sheet differ, the sheet wins.

## Shape

One product family, one shared core, separate rights. Each part is its own target and its own process, with only the rights it needs.

| Part | Module | What it may do | What it must never do |
|---|---|---|---|
| Files (version 1) | `SquaredAwayCore`, `SquaredAwayFiles` | Change user files through the choke point | Contain or link network code |
| AI providers | `SquaredAwayAI` | Talk to a model provider, hold keys in the Keychain, redact, and keep a budget | Touch user files, or be imported by `SquaredAwayCore` |
| Log analyzer | `SquaredAwayLogs` | Read log files the user dropped, pre-process them, and run the agent loop through `SquaredAwayAI` | Send anything unredacted, or change any file except its own reports |
| Backups | `SquaredAwayBackups` and the helper `squaredaway-backup` | Copy from sources to a destination, and prune snapshots that job created | Write outside a proven destination, or delete anything it did not create |

Network code lives in `SquaredAwayAI` and nowhere else. The AI client runs in its own process, an XPC service with only the outgoing-network right, so the Files process never gains network access. On the `suite` branch the first slices may run in-process for development. In-process network code never merges to `main`.

The backups helper is a separate executable, run by launchd. It needs Full Disk Access to read protected folders, and it holds SMB or cloud credentials in the Keychain. Development runs it directly, inside the test jail. No agent and no test registers a real launchd job, login item, or scheduled task on this Mac. The owner registers the first real job.

A single window for the whole family is not decided. The plan ships separate targets.

System Monitor, if the owner adds it later, cannot be sandboxed. It reads other processes and private power and thermal sources. It would be its own target and its own process. It is not in the suite plan.

Files stays sandboxed, with no network code. That is what the security review of version 1 rests on.

## What each part can reuse

Files already has the preview, the apply, the undo, and the journal. Removal there is Move to Trash. Packages are not descended into.

Backups can reuse the journal, the dry run (a preview of what would be copied), and the verified-copy pattern: a snapshot's name and identity are recorded, and a later prune refuses a folder this job did not create. The destination is proven by volume UUID and by a marker file this app wrote. Backups do not call the Files choke point to delete the user's files. Retention is the one place this product deletes, and it deletes only a snapshot that job created, through its own choke point. That part is not built until `docs/THREAT_MODEL_SUITE.md` is written and read.

The log analyzer and the insights note share `SquaredAwayAI`: redaction before anything is sent, the key in the Keychain, a cost cap and a cost estimate, a local-model path (Ollama and LM Studio), and a local record of each send. Model names and prices are settings, not constants.

Insights stay suggest-only. A suggestion the user keeps becomes an ordinary Files plan, through the same preview, apply, and undo. What that feature may send is still the list in `docs/V2_AI_INSIGHTS.md`: names, sizes, dates, and kinds from folders the user has already added. File contents stay out unless the owner later adds a separate choice. This note does not widen that list. The log analyzer is a different surface: the user drops a log, sees the redacted text, and gets a report. It does not move the user's other files.

## What they must not share

Privileges stay with the part that needs them.

- Files has no network code, and `SquaredAwayCore` does not import `SquaredAwayAI`.
- The log analyzer and insights need outgoing network and an API key. Those rights stay in the AI process.
- Backups need a launchd helper, Full Disk Access, and SMB or cloud credentials. Those rights stay in the helper.
- The monitor, undecided, would need rights neither Files nor the helper should hold.

Tests never call a real model provider, never read or ask for an API key, and never use a real backup destination. Backup tests run on test-owned disk images only. Commands for rsync and restic are argument arrays, run without a shell. Paths come from the job.

## Effort on the sheet

These figures are the sheet's, for one person. They are not a schedule for version 1.

- Backup Jobs: 20 to 35 hours for an rsync first version. Another 15 to 25 hours for restic and restores. `docs/specs/BACKUP_JOBS.md`.
- AI Log Analyzer: 25 to 40 hours to a useful agent version. Parsers and polish are open-ended. `docs/specs/AI_LOG_ANALYZER.md`.
- System Monitor, not decided: 35 to 60 hours, the sheet's summary row, as the chief stated on the 10:20 status line. No spec for it is in this repo.
- File Organizer, milestones 1 to 3: 30 to 50 hours on the sheet. That work is version 1 and is already underway. This note does not re-estimate it.

## Order

The plan's order:

1. Version 1 Files, on `main`, until it is tagged green and the owner has tried it on his own folders.
2. On `suite`, now, without touching version 1: `SquaredAwayAI` and `SquaredAwayLogs` milestones 1 and 2, with tests, then the Logs screen. No real provider is called.
3. After version 1 is green: the backups engine (job model, destination proof, snapshot copy, dry run), the suite threat model for both parts before retention and before any merge, then the backups tests. User docs for Logs as the screens land. User docs for Backups after that.
4. System Monitor stays out until the owner decides.
5. The USB Security Key stays a separate project.

Before anything from `suite` reaches `main`, the plan's section 6 requires all of these: version 1 tagged green and tried by the owner; the threat model written and read by a second reader, with nothing above Low open; network code proven confined to `SquaredAwayAI` and out of the Files process; the suite's own full check green on a quiet tree; the owner's yes.

## Defaults for the sheet's questions

The chief set these. The owner can overrule each. They are recorded in the plan, section 4, and in `docs/OWNER_DECISIONS.md`.

- "Angelic" means agentic.
- Logs first: Linux and Proxmox (syslog and a journald export), then UniFi and Juniper SRX. Homelab before anything else.
- Providers for this part: Anthropic and a local model (Ollama, LM Studio) from the first version. OpenAI and Gemini use the same interface next. The insights note the same morning named all four.
- Reports: a local history the user can clear.
- Backups: plain browsable copies first (rsync snapshots with hard links). An external drive first, then the UNAS over SMB. restic and cloud later.
- Time Machine stays the base layer.

Still open, and only the owner can answer it: Backup Jobs and the hourly Kopia runs on the MacBook and the Mac mini. The question, as the plan asks it, is whether Backup Jobs replaces that, sits beside it, or covers what it does not.

The insights note still has its own open question: what "workload and logs" means for suggesting which files can be removed, and which logs those would be. The log analyzer does not answer that. It reads a log the user drops.

File Organizer's sheet questions (a menu-bar helper, which folders on day one, rules that run with no preview) are version 1 questions. Version 1 requires a preview, and it does not run rules by itself. This note does not reopen them.

## What this note does not do

No code. No change to version 1. No edit to `docs/V2_AI_INSIGHTS.md` or `docs/SPEC.md`. Nothing here is posted.
