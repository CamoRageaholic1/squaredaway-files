# FAQ

Answers match the app in this repository and the notes in [USER_GUIDE.md](USER_GUIDE.md), [RULES.md](RULES.md), [PRIVACY.md](PRIVACY.md), and [PERMISSIONS.md](PERMISSIONS.md). This is not a published release.

## Does it upload my files?

No. A release build does not use the network and does not send telemetry. Settings says "Fully offline. No network access, no telemetry."

## Does a preview change anything?

No. The preview sheet says "Nothing changes until you click Apply." Planning reads names, sizes, dates, tags, and item kinds. It does not write. Cancel closes the sheet.

## Will it delete a file?

The only removal is the Trash. There is no action that deletes outright. A move to another disk copies the item, checks the copy, and then moves the original to the Trash. Undo of a folder the run created moves that folder to the Trash only when it is still empty apart from `.DS_Store`.

## Does it watch a folder and tidy new files by itself?

No. Watch folders are not in this build. You click Preview, read the list, then Apply.

## Does it look inside subfolders?

The tree can expand a folder and show the next level. Rules do not. The preview says "Rules act on items directly inside [folder]. Subfolders are not searched." A package is one item. The files inside it are not matched.

## Does a rule read what is in the file?

No. Conditions are extension, name, size, age, Finder tag, and kind. Quick Look can render a file when you press Space or click Quick Look in the inspector. That is separate from rules, and it is off in the inspector until you ask.

## Which rule runs when several match?

The first enabled rule that matches. Later rules do not see that item. The editor says so. "All conditions" means every condition on that rule must match. "Any condition" means one is enough.

## Where does a relative destination go?

A path that does not start with `/` is inside the folder you are organizing. `Documents/PDFs` on a Downloads root is `Downloads/Documents/PDFs/`. Start with `/` for a fixed location. `~/` is your home folder.

## Why did `{ext}` change `PDF` to `pdf`?

`{ext}` is always lowercase. `Report.PDF` and `report.pdf` then share one folder instead of `PDF` and `pdf`, which are the same folder on a case-insensitive disk.

## Can I undo more than the last run?

Undo Last Run looks at the newest run. If that run is already undone, or it completed nothing, the app offers the next run it can still reverse, from the 25 most recent runs. If none of those can be reversed, the alert is "Nothing to undo" / "No applied run is left to reverse." There is no list of older runs. Undo This Run… on a result sheet reverses the run that sheet is showing. Settings says "The newest run can be undone, and a result sheet can undo the run it shows." Before the list, the sheet says "Checking what can be put back…". When some changes cannot be put back right now, it says how many can and how many cannot, and the Undo button counts only the ones that can. One reason on the orange line is the engine's sentence, unchanged (`2ae2f83`). When there is more than one reason, the line says "Cannot be put back, for N reasons. Each is shown under its change." A home folder in that sentence is shown as ~. When several changes share it, the line adds "(and N more like it)". The row under the change shows the same sentence. Under that note the sheet says "Checked just now. Undo checks each one again as it goes." An unblocked row is a check at one moment, not a guarantee. A locked item is skipped with "[name] is locked, so it cannot be changed right now." A folder that cannot be written is skipped with "The folder [path] is read-only, so it cannot be changed right now." (`64e523c`). That check is retested (`fe033d5`): the five lock and read-only cases are blocked in the preview, and the review no longer marks SEC-051 open. For a restore out of the Trash, `d6c82aa` does not ask the Trash folder whether it may be changed. It still checks whether the item itself is locked. If the system refuses, undo skips the item and says why. In the sandboxed build, undo of a Move to Trash step puts the item back. Sonnet checked that live on `64e523c`: the preview said 1 of 1 could be put back, and undo brought `SquaredAwaySandboxTrashProbe-2026-11-28.txt` out of the Trash. Sonnet reran that check on `d6c82aa` (08:50): the same preview, 1 of 1, and undo brought the file back, with nothing left in the Trash. This note did not run the script. A refusal the engine cannot see in advance is a limit of the check, as long as undo skips the step and says why. Read from `AppModel.requestUndoLastRun`, `SettingsView.swift`, and `UndoSheet.swift` (`1755c2b`). This note did not click through it. AS-028 (Medium, `ebd0950`): on the engine before `a07ce18`, after a cross-volume move, removing the destination folder and undoing brought the original back and also sent the verified copy to the Trash. Restored 1, skipped 0 (`ebd0950`; the same when the original was already back, `f1f55ba`). Both tests used disk images. `a07ce18` blocks that whole step. This note did not run that test. SEC-053 is verified fixed (`38bda54`, retested `cad27dd`): a forged entry trashes nothing, and a leftover stays unless it is this app's own unfinished copy. The undo fix is in `a07ce18`. Mythos verified the forged-journal side (SEC-052, `8c40a66`). Fable verified both paths of AS-028 in `a1c7801` on `a07ce18`: the preview blocks the step, undo skips it and names the copy, the copy stays in the removed folder, the original stays in the Trash or is already back, and the same undo finishes once that folder is added again. The audit header at 09:55 does not list AS-028 as open. The whole step is blocked. The copy stays where the run put it. The sentence says whether the original is in the Trash or is already back. A preview of an existing journal can still change that journal's permissions and create a write-ahead file. That follow-up is open and Low. In `329cbd3` the leftover copy folder stayed, and a preview still upgraded a schema 1 journal. That run carried a quiet-tree caveat. Opus then committed `1850f30`, which opens an existing journal read-only. Fable reran the safety suite on a quiet tree at that commit (`76f229a`): 149 tests in 28 suites passed, with 1 known issue, and that run replaces the caveat. A preview leaves an existing journal's mode and files as they are, and a schema 1 journal stays schema 1. AS-036 and AS-037 were confirmed again. The one known issue in that suite is the remainder of AS-030, still Low. Fable's later safety suite on `6b0791a` passed with no known issue. Fable's Check Again guard passed on `1850f30` and has not been seen to fail. Fable calls it a guard, not a proof. On that run the acceptance read said the class was not closed. Five items were open then: a cross-volume copy could continue after the added folders change; cleanup could still remove a file someone else put in the copy folder, including after a successful publish and in recovery; an empty-folder check could be decided too early; a refused case-only rename could leave a file under a hidden temporary name, and in undo that name might not be journaled; a copy folder the engine could not remove might go unnamed. Ordinary rename, Move to Trash, and folder creation passed that read. Nothing in those five deletes a file. Fable-review later posted the class closed at `6b0791a`, with nothing open in that read. That read was of the source and ran nothing. Fable's safety suite on that commit was 159 tests in 29 suites, passing, with no known issue. Mythos's security suite on that commit was 144 tests in 31 suites, passing, with no known issue, and Mythos reports SEC-054 fixed and retested there: a killed folder copy no longer leaves a hidden copy folder. This note did not run them. The 09:55 audit header is behind that run.

Undo skips an item whose original place is now taken. It does not overwrite. Command-Z in a text field is text undo, not this.

## What if Undo cannot check the copy?

A move to another disk copies the item, checks the copy, and then moves the original to the Trash. Undo brings the original back and moves the copy to the Trash. When that copy cannot be checked, Undo does not finish the change. It names the copy. Undo again once the copy can be read. The sheet says whether the original is already back or still in the Trash. If Undo has already brought the original back and then cannot check the copy, the copy stays where it is and a later undo finishes the step. Fable marks this verified fixed at `95e9f3d`. This note did not run an undo. One live Undo, when another disk is mounted over the copy's folder, can still say to add that folder again even though the folder is added. Undo is still refused. That wording is later.

## What can a stopped copy leave behind?

If the app stops in the few milliseconds after it makes a copy folder and before it records that folder, the empty folder stays and the step names it. A stop after the empty copy file is made, before that file is recorded, leaves that one empty file in the folder too. Nothing is lost. The original stays where it was. You can remove the folder by hand.

## What does the orange "Out of date" banner mean?

The open preview is no longer the one Apply will trust. Apply is disabled. Click Refresh Preview, read the new list, and apply that. Closing the sheet and clicking Preview again does the same job.

## Why did Apply do nothing, or stay disabled?

Apply stays off when every row is blocked or already in place, when the preview is out of date, or while another request is running. A blocked row is labeled "Skipped" and is not part of the "N will change" count. When rows are listed and none of them will change, the button reads "Nothing to Apply" and stays off. An empty match says "Nothing to Change". For a rule preview it also says that rules look only at items directly inside the folder, not inside its subfolders, and the buttons are Edit Rules… and Close.

## Why is a row red?

A red note means Apply will skip that item. The usual reasons are: the destination already exists, the move would put a folder inside itself, the path is outside a folder you added or is a protected location, the iCloud file is not downloaded, the item is gone, or the item changed after the preview. The full list is in [USER_GUIDE.md](USER_GUIDE.md). [RULES.md](RULES.md) records SEC-044, which the security review marks fixed and retested. This pass did not repeat that retest.

## What do the orange notes mean?

They do not skip the item. "Case-only rename (done in two steps)" is a rename that only changes letter case. "Different disk: copied, verified, then source trashed" is a move onto a disk formatted APFS or Mac OS Extended. "Already in place" means the action would not change the item, and it is left out of the Apply count. A change on a disk formatted exFAT or FAT32 is not an orange note. A move onto it, a move off it, a rename, a move to the Trash, and a tag are refused before anything is changed. A network disk the app cannot check is refused the same way.

## Can I use a USB stick?

Not when that stick is formatted exFAT or FAT32. Many USB sticks use those formats. Version 1 does not change files on them. A move onto the stick, a move off it, a rename, a move to the Trash, and a tag are refused. It says so before it does anything, and nothing is changed. A disk formatted APFS or Mac OS Extended works. A network disk the app cannot check is refused the same way. Support for exFAT and FAT32 is later.

## Can I add my home folder, or all of Documents from outside the app?

Add a folder in the open panel. The home folder itself, `~/Library`, and the system locations listed in [PERMISSIONS.md](PERMISSIONS.md) are refused. Desktop, Documents, Downloads, and iCloud Drive can also raise a macOS permission prompt. Full Disk Access is only for when that prompt is not enough. It does not let SquaredAway Files organize folders you did not add.

## Where does it keep rules and the log?

In `~/Library/Application Support/SquaredAway Files/` for the default bundle. `Journal/operations.sqlite` is the operation log, `roots.plist` is the saved folders, and `rulesets/` holds the rule sets. The log stores paths plus identity and recovery metadata, not the contents of your files. [PRIVACY.md](PRIVACY.md) lists the fields. A sandboxed bundle uses the container path in [PRIVACY.md](PRIVACY.md). The default `scripts/bundle.sh` bundle is not sandboxed.

Deleting that folder does not move your files back. Undo in the app first if you still want a run reversed, and quit the app before you remove the folder.

## Why did import fail?

Import a file the app exported. The file has a format version. A file with no format version is refused, and the alert tells you to export it again. A file this version does not know says "This rule set uses format version N, which this version of the app cannot read."

[RULES.md](RULES.md) still shows an older file with no version field. The importer does not accept that file. Export also refuses to replace a file that is already at the name you picked.

## What is the "Demo data" label?

It appears only in a debug build started with `SQUAREDAWAY_MOCK=1`. The tree is sample data in memory. Real folders are not changed. A release build has no such switch.

## Does a large folder use a lot of memory?

While a folder is being listed or planned, the app holds the names it just read. That memory is released when the app is idle between actions. A preview you close without applying no longer keeps the whole file list. The engine keeps a short fingerprint of what it issued, and drops fingerprints older than 24 hours. A 100,000-file soak planned and restored every file. After the listing change in `19e9e17`, Mythos's pinned soak measured a flat live heap: 1.80, 1.76, and 1.77 MB after the three cycles. The footprint while a cycle was running still peaked at 434, 434, and 497 MB. The earlier green check, before that change, measured 15.5, 24.6, and 33.8 MB and a peak around 381 to 455 MB. The confirming full check (Fable, 07:02) measured 1.76, 1.79, and 1.78 MB, with peaks of 433, 400, and 390 MB. The third full check (Fable, 08:55, started at `fe033d5`) measured 1828, 1838, and 1850 KB, with peaks of 425, 462, and 297 MB. That check judges the live heap, not the peaks. This note did not repeat those runs. A large folder can still make the Mac busy for a while.

## Is the app on the App Store, Homebrew, or a public site?

No. This repository is private. The copy you open is the one you built. `0.1.0` in the bundle script is a default version string, not a release. Developer ID signing and notarization have not been done.
