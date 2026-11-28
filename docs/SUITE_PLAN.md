# Suite plan: AI Log Analyzer and Backup Jobs join SquaredAway (chief, 2026-11-28)

The owner's decision, 2026-11-28 about 10:15: "lets add AI Log Analyzer and Backup Jobs to this." Specs: `docs/specs/AI_LOG_ANALYZER.md`
and `docs/specs/BACKUP_JOBS.md` (copied from his sheet, tabs 3 and 4). His earlier word the same morning still stands: a working product
first. So version 1 (SquaredAway Files) is not delayed, not widened and not touched by this work.

## 1. Where the work happens
- Branch `suite`, in its own worktree: `/Users/dosisek/Projects/squaredaway-suite`. Nothing for the new parts is written under
  `/Users/dosisek/Projects/arbor/Sources`, `Tests` or `scripts`: `main` is version 1 and its release check fingerprints those folders.
- `suite` is rebased or merged FROM `main` by the chief only. `suite` goes INTO `main` only after version 1 is tagged green and the owner
  has run his trial, and only after the gates in section 6.
- Same rules as `main`: commit your own paths, never push (the chief pushes the branch to the private Forgejo repo), nothing leaves the
  machine, the project stays private.

## 2. Shape: one product family, one shared core, separate rights
| Part | Module | What it may do | What it must never do |
|---|---|---|---|
| Files (v1) | `SquaredAwayCore`, `SquaredAwayFiles` | change user files through the choke point | contain or link network code |
| AI providers | `SquaredAwayAI` | talk to a model provider; hold keys in the Keychain; redact; budget | touch user files; be imported by `SquaredAwayCore` |
| Log analyzer | `SquaredAwayLogs` | read log files the user dropped; pre-process; run the agent loop through `SquaredAwayAI` | send anything unredacted; change any file except its own reports |
| Backups | `SquaredAwayBackups` + helper `squaredaway-backup` | copy from sources to a destination; prune ITS OWN snapshots | write outside a proven destination; delete anything it did not create |

- **Network code lives in `SquaredAwayAI` and nowhere else.** A source tripwire (mythos) enforces it, like the user-file choke point.
- **Shipping form:** the AI client runs in its own process (an XPC service with only the outgoing-network right) so the Files engine's
  process never gains network access. On the `suite` branch the first slices may run in-process for development; in-process network code
  never merges to `main`.
- **Backups helper** is a separate executable run by launchd. Development runs it directly, inside the test jail.

## 3. Rules carried over, and new ones
- Swift Testing only; `scripts/test.sh` and the write-jail; fixtures under `SQUAREDAWAY_TEST_TEMP_ROOT`; real folders never in a test
  that changes anything.
- **No real provider is ever called by a test or by an agent.** Tests use a stub transport. No agent uses, reads or asks for the owner's
  API keys. The Test button in Settings is for the owner.
- **No real launchd job, login item or scheduled task is registered on this Mac by an agent or a test.** The registration code is
  written and unit-tested against a fake registrar; the owner registers the first real job himself.
- **No real backup destination.** Backup tests run on test-owned disk images only. Never an SMB share, never the UNAS, never cloud.
- Commands for rsync and restic are built as argument arrays and run without a shell. Paths come from the job, never from a string
  pasted into a command line.
- **Retention is the one place this product deletes.** Before any snapshot is removed: the destination is proven by volume UUID and by
  a marker file this app wrote; the snapshot folder is one this job created (journaled name and identity); the delete happens through
  one choke point with a tripwire, as for user files. This part is not built until its threat model is written and read.
- Logs can hold secrets and work data. Redaction happens locally before anything is sent, the user can see exactly what will be sent,
  and a local record of each send is kept. Keys live only in the Keychain: never in a file, a log, a crash report or an export.
- Model names and prices are settings, not constants.

## 4. Chief's defaults for the sheet's open questions (the owner can overrule each)
- "Angelic" means agentic.
- Logs first: Linux and Proxmox (syslog, journald export), then UniFi and Juniper SRX. Homelab before anything else.
- Providers: Anthropic and a local model (Ollama, LM Studio) from the first version; OpenAI and Gemini behind the same interface next.
  This matches his AI insights note of the same morning, which named all four.
- Reports: a local history the user can clear.
- Backups: plain browsable copies first (rsync snapshots with hard links). External drive first, then the UNAS over SMB. restic and
  cloud later.
- Time Machine stays the base layer. QUESTION FOR THE OWNER: he already runs Kopia hourly from the MacBook and the Mac mini. Is Backup
  Jobs meant to replace that, sit beside it, or cover what it does not?

## 5. Who does what
| Seat | Now | After version 1 is green |
|---|---|---|
| sonnet | In the `suite` worktree: `SquaredAwayAI` (provider interface, Anthropic and local providers on a stub transport, Keychain store, redactor, budget and cost estimate, send record) and `SquaredAwayLogs` milestones 1 and 2, with tests; then the Logs screen | Settings for providers; milestone 3 (agent loop) |
| opus | Version 1 only (F1 to F5) | `SquaredAwayBackups` engine: job model, destination proof, snapshot copy, dry run |
| mythos | Version 1 only | `docs/THREAT_MODEL_SUITE.md` for both parts BEFORE retention and before any merge; the network tripwire |
| fable | Version 1 only | Tests for the backups engine; the suite's own check script |
| fable-review | Version 1 acceptance read | Read sonnet's `SquaredAwayAI` and `SquaredAwayLogs` as the independent reviewer |
| grok | `docs/ROADMAP_SUITE.md`, then user docs for Logs as sonnet's screens land | User docs for Backups |
| astra | Out of usage until 1:46 PM | Second-vendor read of the redactor and of the backup destination proof |

## 6. Gates before anything from `suite` reaches `main`
1. Version 1 tagged green and tried by the owner.
2. Threat model written, read by a second reader, no finding above Low open.
3. Network code proven confined to `SquaredAwayAI` and out of the Files process.
4. The suite's own full check green on a quiet tree.
5. The owner's yes.
