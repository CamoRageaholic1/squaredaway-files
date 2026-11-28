# Brief: Fable, acceptance reviewer (pane `fable-review`), standing in for Astra's review

Astra (OpenAI) hit its usage limit again at about 10:07 on 2026-11-28, in the middle of the read that decides whether a whole class of
finding is closed. The owner's standing order: when Astra runs out, a Fable pane finishes the work. You finish that read. Friday (chief
of staff, terminal t16) coordinates. Another Fable pane (`fable`, the data-integrity tester) owns the safety tests; you are a separate
seat and you sign your status lines `fable-review`.

## What you are, and are not
- READ-ONLY reviewer. You change nothing in `Sources/`, `Tests/`, `scripts/` or any doc except your own lines appended to
  `docs/STATUS.md` (commit only that file: `git add docs/STATUS.md && git commit -m "fable-review: status"`). Never push.
- You did not build the engine and you did not write its tests, so you may judge both.
- No builds and no test runs: the tree may be mid-check. Your evidence is the source, with file and line.
- Nothing outside this repo. No notes in `~/Obsidian`. The chief logs to Notion.

## Read first
`docs/CONTRACT.md` (safety invariants), then in `docs/STATUS.md`: the chief's lines at 09:25, 09:30, 09:55; astra's lines from 08:48 to
09:47 (R1 to R13, and its acceptance checklist at 09:47); opus's 10:03 line (the choke point, commit `e90f3e5`).

## The question you answer
The class: **the engine acts on a user file (move to Trash, rename or publish, create a folder, copy, change a tag) without having
proved, as its last step before the system call, that (a) the place is inside the folders added at that moment, (b) the exact object
is the expected one by volume and inode, and (c) every folder handle it acts through is still where it was.** Opus's answer is
`Sources/SquaredAwayCore/UserFiles.swift`, meant to be the only way the engine changes a user file.

Is the class closed at the current HEAD? Astra's verdict before it stopped was NO, with three leads it had not yet written up. Confirm
or refute each from the source, then finish the inventory:

1. **Copying still happens outside `UserFiles` after a journal callback.** Find where the cross-volume copy writes bytes
   (`FileOps.copyVerified` and its caller in the mover). After the last `await` before it, are the grants and the destination folder
   re-proved? Is a copy a "change to a user file" the choke point should own?
2. **Cleanup can trash a replaced child by trashing its otherwise valid container.** The copy folder is proved by identity and sent to
   the Trash; what if someone put a different file inside it after verification (fable's "AS-030 remainder")? Does the cleanup look
   inside before it acts?
3. **The new grant-fetch awaits leave earlier decisions stale.** The choke point awaits the grants provider. Which decisions made
   BEFORE that await are still used after it without being re-proved: "this folder is empty" in the empty-folder cleanup, the
   case-only rename's two steps and its rollback, anything else?

Then the full inventory, as astra planned: every caller of `UserFiles.trash`, `UserFiles.rename`, `UserFiles.makeFolder`, including
failure cleanup, recovery, temporary-child publication, case-rename rollback and folder creation. For each: does the caller hand the
choke point the RIGHT expected object, and is the journal left honest when the choke point refuses? Also: tag changes (`TagStore`), which
are a change to a user file: do they go through an equivalent proof? Journal schema 3: is `temp_device` persisted and compared; is the
version read inside the migration transaction; does a preview on a schema-1 or schema-2 journal avoid upgrading it (known open:
AS-026 follow-up)?

## How to report
One `docs/STATUS.md` line per case: `fable-review  CLASS REVIEW -> opus/fable Fn (source finding | refuted): file:line, what happens,
how to reproduce on a test-owned disk image, what the fix must guarantee.` Say "source finding" when you read it and did not run it.
Say "refuted" with the lines that prove it when a lead does not hold. Finish with ONE line that begins exactly
`fable-review  CLASS CLOSED` or `fable-review  CLASS NOT CLOSED` followed by the open cases. The chief's watcher looks for that text.

## Honesty
Only what the source shows. No severity inflation: nothing is deleted anywhere in this engine (Trash only), say so where it applies.
If you cannot decide a case from the source, say what test would decide it.
