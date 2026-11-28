# First trial

This plan is for a private trial on this Mac. It is not a release, and it is not for posting. The release gate in `docs/CONTRACT.md` is not met until you have run SquaredAway Files on your own folders and are satisfied, and until the open findings below are closed or accepted by you in writing. This note was written on 2026-11-28 from the user guide, the starter examples, `docs/SAFETY_AUDIT.md`, and `docs/SECURITY_REVIEW.md`. It did not run the trial.

Open the app you build from this repository. Do not use `ARBOR_MOCK=1`. If the tree says "Demo data", quit and open `.build/local/SquaredAway Files.app` from `./scripts/bundle.sh`. That bundle is signed ad hoc. It is not a Developer ID build.

## Known limits, before any folder

`docs/SECURITY_REVIEW.md` answers "Would I ship today? Not yet, and it is close." Its opening says one Medium is open (SEC-048) and that every other engine finding is fixed and retested. The "What stops me" paragraph still names SEC-047. The status table marks SEC-047 fixed by reading at `5cac8ca`. The last full run it records is engine `086c402`, 114 tests, no race reports. This plan did not repeat that run. What it still names:

- SEC-046, fixed at `711c28f`. A name that is not one component is refused at the rename call. Stop if any file leaves the folder you added.
- SEC-045, fixed at `9cb5950`. Finished runs older than 90 days are pruned beyond the newest 200. An unfinished run, or one that needs recovery, is kept. A pruned run can no longer be undone. The review records about 51 MB after four runs of 20,000 items, and 192 MB after three runs of 100,000. This plan did not measure either.
- SEC-041, fixed at `4eb7b42`. The regex budget uses thread CPU time. If Preview fails while the Mac is busy, wait and try once more before you treat it as a stop.
- SEC-048, Medium, open. Undo trusts the journal for where a file comes from. A journal another process of the same user rewrote can bring a file in from outside the folders you added. Nothing is overwritten or deleted. This plan did not retest it. Do not treat Undo as safe if something else can write the support folder.
- SEC-047, Low. Do not run `scripts/sandbox-test.sh` as part of this trial. The status table marks it fixed by reading at `5cac8ca`: the script builds "SquaredAway Files Sandbox Test.app" with bundle id `dev.camozeroday.squaredawayfiles.sandboxtest`. The "What stops me" paragraph still names it open. The cleanup check at `scripts/sandbox-test.sh:32` still compares the container path with the real bundle id, so the test container is not removed. This plan did not run it.
- SEC-042 and SEC-043 wait for your written acceptance. SEC-042: Trash is checked after the move, not by file id. After any Trash action, confirm the item in the Trash is the one you meant. SEC-043: a tag on a hard-linked file is also applied to that file's other names. Do not use a tag rule on a folder full of hard links until you have accepted that.

`docs/SAFETY_AUDIT.md`, header read on 2026-11-28, says AS-001 through AS-019 are fixed and independently verified. This plan did not repeat that check. The same header names four later findings. Fable's later status line marks AS-020 verified. This plan does not mark AS-021, AS-022, or AS-023 closed.

- AS-021, Medium. The audit header still says a cut-short run is never reported, and Fable has not verified the newer code. This plan did not retest it. The app code now asks before a quit during Apply ("A run is still in progress", Keep Running / Stop and Quit) and during Undo ("An undo is still in progress", Keep Running / Wait and Quit). After you confirm, the window shows "Finishing the current change before quitting…". The next launch shows "The last run did not finish" when a recent run did not complete, was not undone, and was not dismissed. Some files may have moved and others may not. The audit says a case-only rename caught in the middle can keep a hidden temporary name until the journal is read. The current engine calls that name `.squaredaway-case-` plus a short id (`086c402`). The audit text still says `.arbor-case-`. If the app stopped during Apply, read the banner, then undo or check Finder before the next stage.
- AS-020, Low. Fable's status line marks this verified fixed (`711c28f` and `d4203ca`: the grant read is the last wait, then the identity check, then the change). The audit header, read after that line, still names AS-020. This plan did not repeat the check. Stop if a file you did not mean to change has moved.
- AS-022, Low. The audit header still says opening a rule and saving it trims a condition. The editor code now keeps an unedited condition exactly, and trims only text you changed (`RuleDrafts.swift`). Fable has not verified that. This plan did not retest it. Read the preview after any save.
- AS-023, Low. The audit header still says a size or a day count far outside a normal range is accepted and that save can quit the app. The editor code now refuses a size above 1e15 ("That size is too large.") and a day count above 100,000 or not a whole number. Fable has not verified that. This plan did not run that save. Type ordinary numbers.

If a file you expected is missing from the preview, stop. Do not Apply. The audit marks the older case, a refused match left out of the preview, fixed. A blocked row shows the reason and then "Skipped".

Rules match only the direct children of the folder you added. They do not look inside subfolders, and they do not read file contents. Nothing is overwritten. The only removal is the Trash. The app's typed-rename check still looks for the `/` character. The security review has not verified that check. You do not need to type a new name for this plan.

## What to write down, every stage

Date, stage, the folder's name, the example file you imported, the three preview counts ("N will change", "N with warnings", "N blocked, will be skipped"), what you spot-checked, the result counts (done, skipped, failed), and whether undo put the checked items back. Do not copy file contents into the note. Do not post the note.

## How to report a problem

Stop at the first stop sign. Write the note above, plus what you expected and what you saw, and whether the file is at the destination, still in the folder, or in the Trash. Leave the operation log in place. Put the note where the chief can read it in this repository. If a file left the folder you added, say so in the first line and do not start another stage.

## Shared steps

1. Add only the folder for this stage. Add Folder… (Command-O). The panel says nothing changes until you apply a preview.
2. Import one example with Import Rule Set…. The files are in `docs/examples/`. Import gives the set and each rule a new id. The app's importer was not run for this note. A store-level import test on the status board passed all six. If import fails, stop. Do not hand-edit the JSON.
3. Select that folder and that rule set. Click Preview (Command-R). The sheet says rules act on items directly inside the folder. Read the three counts. Spot-check at least five rows, or every row if there are fewer than five. Cancel writes nothing.
4. Apply only if the preview matches what that example is supposed to do, and only if no stop sign is on the sheet. Afterward, check the same rows in Finder: the item, the destination, and any tag.
5. Undo Last Run. The app asks first and lists what it will restore. It looks through the 25 most recent runs for one that still has a completed change. Afterward, check the same rows again. "Everything Was Restored" is the result you want. A skip means that item was left as it is. Read the reason. If the run had created folders, and undo moved empty ones to the Trash, the same sheet says "Also moved one empty folder to the Trash:" or "Also moved N empty folders to the Trash:" and lists them. Check those paths in the Trash. They are not deleted.

Stop signs, any stage:

- A file is outside the folder you added.
- The preview lists a file the example should not match, or omits one it should match.
- Apply's done count is not the preview's "will change" count.
- A file is gone from the folder and is neither at the destination nor in the Trash.
- The sheet says "Needs recovery".
- Undo does not put the spot-checked items back, and the skip reason is not "already exists, and nothing is ever overwritten."

## Stage 1. A copy

Make a new folder. Copy into it a handful of files from a messy folder. Use copies. Do not add the original folder.

Import `docs/examples/downloads-by-type.json` if the copy contains pdf, image, video, or zip files sitting directly in that folder. The example moves those into `PDFs`, `Images`, `Video`, or `Archives` inside the same folder. Anything else stays. The first matching rule wins.

If the copy is only screenshots, import `screenshots-by-date.json` instead. It renames a direct child whose name starts with `Screen Shot` or `Screenshot`. It does not move the file. Two files from the same day should not both be offered the same name. One of them blocked as already existing is a stop only if you cannot see why.

Look in the preview for destinations inside the copy. A destination outside the copy is a stop. After apply, the new folders should be inside the copy, and the moved files should be inside them. Undo should put the files back in the copy. Folders the run created are moved to the Trash by that undo only when they are still the same folders and empty apart from `.DS_Store`. A folder that still holds something else is left in place. They are not deleted outright.

Do not go on until undo has put the spot-checked files back, or you have written down why it did not.

## Stage 2. A real low-stakes folder

Pick a real folder you can recreate, not Downloads, not your home folder, and not a folder of hard links. Add that folder.

Import `docs/examples/invoices-tagged.json` if some direct children have `invoice` or `receipt` in the name. It adds the Finder tag `Taxes`. It does not move or rename. Or import `large-old-files-flagged.json`. It adds the tag `Large` to a regular file of at least 100000000 bytes (100 MB in the rule editor, which uses multiples of 1,000) that was modified more than 365 days ago. A folder does not match that size rule.

In the preview, every row should be a tag, on a file directly in that folder. A move or a rename in this stage is a stop. After apply, check the tag in Finder on the spot-checked files, and check that those files did not move. If a file has another name through a hard link, look at that other name too. A new tag there is the SEC-043 case. Write it down. Undo should remove the tag this run added. A tag that was already there stays.

## Stage 3. Downloads

Do this only after stage 1 and stage 2 had no stop sign.

Add Downloads. macOS may ask permission to read it. Import `downloads-by-type.json` again if you want the same moves as stage 1. Import assigns new ids, so this is a second set.

Read the preview before Apply. If "N will change" is more than you are willing to spot-check, click Cancel and stop. Subfolders of Downloads are not searched. A file inside a subfolder that stays put is expected.

After apply, check `PDFs`, `Images`, `Video`, and `Archives` inside Downloads, and check that files which did not match are still where they were. Then undo, unless you intend to keep the new layout. If you keep it, write that down. Undo is still available afterward, from the 25 most recent runs, until that run is undone.

Do not empty the Trash as part of this plan. Do not remove the support folder.

## The operation log

The log is a folder named `Journal` inside:

`~/Library/Application Support/SquaredAway Files/`

The database is `operations.sqlite`. SQLite may also write `operations.sqlite-wal` and `operations.sqlite-shm` beside it. The log stores paths and the minimum identity, operation, and recovery metadata. It does not store file contents. Quit the app before you copy that folder for a report. Do not delete it to retry a run you still want undone.

A sandboxed bundle is not what `./scripts/bundle.sh` produces by default. Do not use `./scripts/bundle.sh --sandbox` for this trial, and do not run `scripts/sandbox-test.sh`. `scripts/bundle.sh` marks `--sandbox-debug` test-only. That flag now builds "SquaredAway Files Sandbox Test.app" with bundle id `dev.camozeroday.squaredawayfiles.sandboxtest`, a different container from this trial. The review table marks SEC-047 fixed by reading. The "What stops me" paragraph still names it. This plan did not run either build.
