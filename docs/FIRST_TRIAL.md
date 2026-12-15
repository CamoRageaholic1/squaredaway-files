# First trial

This plan is for your own private trial of SquaredAway Files on this Mac. It is not a release and not for posting. The release gate in `docs/CONTRACT.md` is met only after you have run the app on your own folders, are satisfied, and give your sign-off.

**Version to try:** the tag `release-gate-green-7`, on commit `91dcb6c` (engine `52dc132` with the wording commit `ae60574`; the app code is `6c47b22`). The twelfth full check passed on it on 2026-11-29 at 13:25: core 157 tests, safety 194, security 162 and app 30, all passing with no known issue, and the 100,000-file soak passed (three cycles, each undo restored 100,000). That check is local verification only. It is not permission to distribute.

Updated 2026-12-15. Both builds are planned for release. The sandboxed build still needs its first human trial.

## Before you start

1. **Back up first.** Make sure a backup that includes the folders you will use finished after you set them up: a Time Machine backup, or your usual Kopia snapshot. Write down its time. The app never deletes: anything it removes goes to the Trash, and undo puts things back. The backup covers what neither of those can, such as a fault nobody has found yet.
2. **Use the internal disk.** Every stage below runs on folders on the Mac's own disk (APFS). Do not use an external disk for this trial. Version 1 refuses every change on a disk formatted exFAT or FAT and on a network disk. The preview says why, and nothing on that disk changes. The sentence starts "This disk is formatted as exFAT, which SquaredAway Files cannot check safely yet, so nothing was changed on it." (FAT and network disks have their own versions of that sentence.)
3. **Arrange a free machine slot with the chief before building or launching either variant.** Build the tagged version in a folder of its own:

   ```
   mkdir -p ~/SquaredAwayTrial
   git -C ~/Projects/arbor archive release-gate-green-7 | tar -x -C ~/SquaredAwayTrial
   cd ~/SquaredAwayTrial && ./scripts/bundle.sh --build
   open ".build/local/SquaredAway Files.app"
   ```

   This opens the non-sandboxed build, signed ad hoc for this Mac. Use this build for stage 1.
4. **Make sure it is the real engine.** Do not set `SQUAREDAWAY_MOCK`. If Settings shows "Demo data: running on in-memory sample data", quit: that is a test build.
5. **Full Disk Access is not needed.** Settings explains that it helps in one place only: after an interrupted run, the report can look inside the Trash. Without it, the report says it could not look.

## How every stage goes

1. **Add only this stage's folder:** Add Folder… (Command-O). Nothing changes until you apply a preview.
2. **Import one starter rule set** with Import Rule Set…, from `docs/examples/` in the trial folder. Each import gets new ids. If an import fails, stop and do not hand-edit the JSON.
3. **Select the folder and the rule set, then Preview Rules (Command-R).** Read the three counts: "N will change", "N with warnings", and "N blocked, will be skipped". Spot-check at least five rows, or every row if there are fewer than five. Cancel writes nothing.
4. **Apply** only if the preview does what that rule set says and no stop sign below applies. Then check the same rows in Finder: the item, where it went, any tag.
5. **Undo Last Run (Command-Z).** It asks first and lists what it will restore. Then check the same rows again. "Everything Was Restored" is the result you want. A skipped row was left as it is; read its reason. If the run made folders and they are empty again, undo moves them to the Trash and lists them. They are not deleted.

Rules act only on items directly inside the folder you added, never inside subfolders, and never read file contents. Nothing is ever overwritten. The only removal is the Trash.

## What to try

### Stage 1: a copy of a messy folder

Make a new folder and copy a handful of files into it from a messy folder. Use copies, and do not add the original folder.

- If the copy holds pdf, image, video or zip files, import `downloads-by-type.json`. It moves them into `PDFs`, `Images`, `Video` or `Archives` inside the same folder; anything else stays, and the first matching rule wins.
- If it holds only screenshots, import `screenshots-by-date.json`. It renames names that start with `Screen Shot` or `Screenshot` and does not move them. If two of them would get the same name, one is blocked as already existing; that is a stop only if you cannot see why.

Every destination must be inside the copy. After undo, the files must be back in the copy. Do not go on until undo has put the spot-checked files back, or you have written down why it did not.

### Stage 1b — first human run of the sandboxed build

After stage 1’s undo, quit the app. In Terminal, prepare the sandboxed build from the same tag in a **new, empty folder**. The tagged script gives both bundles the same name. Keeping them in separate folders lets you reopen the right one.

```sh
set -o pipefail
sandbox_trial=$(mktemp -d "$HOME/SquaredAwayTrial-Sandbox.XXXXXX") &&
  git -C ~/Projects/arbor archive release-gate-green-7 | tar -x -C "$sandbox_trial" &&
  (cd "$sandbox_trial" && ./scripts/bundle.sh --build --sandbox && open ".build/local/SquaredAway Files.app")
```

Use Add Folder to choose the restored stage 1 copy. Import the same starter rule into this build. Preview, apply and undo here. Compare the counts and the files in Finder with stage 1 and record any folder-access prompt or refusal. Each build keeps its own folder list, rules and undo history. If either build shows a folder you didn’t add, stop before applying anything in it.

Once Finder shows the checked files are back, quit the sandboxed app. Reopen the non-sandboxed app for stages 2 and 3 with `open "$HOME/SquaredAwayTrial/.build/local/SquaredAway Files.app"`.

### Stage 2: a real, low-stakes folder

Pick a real folder you could recreate: not Downloads, not your home folder, not a folder of hard links. Import `invoices-tagged.json` (adds the Finder tag `Taxes` to names containing `invoice` or `receipt`), or `large-old-files-flagged.json` (adds `Large` to a regular file of at least 100 MB that was last modified more than 365 days ago).

Every row must be a tag on a file directly in that folder; a move or a rename here is a stop. After apply, check the tags in Finder, and check that nothing moved. Undo removes only the tags this run added. A tag that was already there stays.

### Stage 3: Downloads

Only after stages 1, 1b and 2 had no stop sign. Add Downloads; macOS may ask permission, so allow it and write down that it asked. Import `downloads-by-type.json` again (it becomes a second set). If "N will change" is more than you are willing to spot-check, Cancel and stop. After apply, check `PDFs`, `Images`, `Video` and `Archives` inside Downloads, and that files that did not match stayed put. Then undo, unless you mean to keep the new layout; if you keep it, write that down.

### Not in this trial: moves between two disks

None of the starter rule sets moves files to another disk: their destinations are folders inside the folder you preview. A move between disks (copy, check the copy, then put the original in the Trash) is covered by the team's tests on disk images, not by this trial. If you want to try one, ask the chief for a rule set made for it, and use only an external disk formatted APFS or Mac OS Extended with nothing on it you need.

## Sentences you may see, and what they mean

- **"[name] is locked, so it cannot be changed right now."** and **"The folder [path] is read-only, so it cannot be changed right now."** That item is skipped. Nothing else is affected.
- **"iCloud item not downloaded"** on a preview row: an iCloud file that is only a placeholder. Real placeholders have not been tested. Write down how the row was shown and what happened at Apply.
- **The quit prompts.** Quitting during Apply asks "A run is still in progress"; quitting during Undo asks "An undo is still in progress". If a run was cut short, the next launch says "The last run did not finish". Read it, then undo or check in Finder before you go on.
- **"Needs recovery"** on a step: the app could not prove where an item is, so undo leaves it alone. The recovery sheet says where it looked and offers Check Again when that can help.
- **"The copy this run made at [path] could not be checked ([reason]) …"** Undo found a copy it made but could not read it, for example because the folder's permissions changed. It changes nothing and leaves the step to be undone. Fix the access, then undo again.
- **"… on a disk that is not the one plugged in there now …"** The copy is on a disk that is not attached, or another disk is at that place. Plug that disk in, then undo again.
- **An undo refusal whose reason looks wrong**, for example "It is no longer at [path]" or "The item at [path] is not the one that was moved there; it was left alone" about a file you can see right there. A refused undo changes nothing, so the file has not moved: it is still where the run put it. Version 1 can give these reasons when it cannot read the folder the file is in, and the wording is a known later fix (AS-056). Report the sentence, with the private part of the path replaced by a placeholder.
- **A hidden folder named `.squaredaway-partial-…`** in a destination folder, named in a step's message. This can happen only if the app was stopped (a crash or a force quit) in the moment it was starting a copy to another disk. It holds nothing of yours, the original was not moved, and you may move that folder to the Trash yourself. You accepted this limit for version 1 on 2026-12-15.

Two other limits you accepted for version 1 matter during the trial.

- **SEC-042:** after any Move to Trash, check that the item in the Trash is the one you meant.
- **SEC-043:** a tag on a hard-linked file also appears on that file's other names. Do not run a tag rule on a folder of hard links during this trial.

## Stop signs, at any stage

- A file ends up outside the folder you added.
- The preview lists a file the rule set should not match, or misses one it should.
- Apply's done count is not the preview's "will change" count.
- A file is gone from the folder and is neither at its destination nor in the Trash.
- A step says "Needs recovery" and you cannot see why.
- Undo does not put a spot-checked item back, and its reason is not one you accept.
- macOS shows a privacy prompt for a folder you did not add, or a firewall prompt at all. The app opens only folders you choose and makes no network connection, so either would be news.

At the first stop sign, stop. Do not start another stage, and leave the operation log as it is.

## What to report back

For each stage, write down:

- the date, stage, build (sandboxed or non-sandboxed), and rule set you imported;
- the three preview counts;
- what you spot-checked and what you found;
- the result counts (done, skipped, failed);
- whether undo put the checked items back.

Also report:

- the time of the backup you made first;
- every sentence from the app that surprised you, copied exactly, except that the private part of any path in it is replaced with a placeholder such as `[my folder]/[file]` (the wording around the path is what matters);
- any macOS permission prompt, and what you answered;
- roughly how many items each preview and apply covered, and how long each took;
- anything in the windows that was unclear (a screenshot helps, with no private names visible);
- at a stop sign: what you expected, what you saw, and where the file is now (destination, still in the folder, or the Trash). If a file left the folder you added, say so in the first line.

Describe files by type and count, not by name, and never paste file contents. The note goes into this repository, which is pushed to the private Forgejo. Give the note to the chief, with your sign-off, yes or no.

## The operation log

For the non-sandboxed build, the log is in `~/Library/Application Support/SquaredAway Files/Journal/`. For stage 1b, use `~/Library/Containers/dev.camozeroday.squaredawayfiles/Data/Library/Application Support/SquaredAway Files/Journal/`. Its database is `operations.sqlite`, and SQLite may keep `operations.sqlite-wal` and `operations.sqlite-shm` beside it. It stores the identities, steps and recovery details of each run, never file contents, but it does hold the full path, and so the name, of every item a run touched, plus the rule set names and the Trash paths. So a copy of it never goes into this repository. Copy it only if a stop sign needs it. Quit the app first, and hand the copy to the chief on this Mac only. Do not delete the log to retry a run you still want to undo, and do not empty the Trash during the trial.
