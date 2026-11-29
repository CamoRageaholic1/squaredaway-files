# Troubleshooting

These are the messages the app shows, and what to do next. The steps match the code and the notes in [USER_GUIDE.md](USER_GUIDE.md) and [PERMISSIONS.md](PERMISSIONS.md). This is not a published release. Do not look for a download.

## macOS will not open the app

The bundle from `scripts/bundle.sh` is signed ad hoc (`codesign --sign -`) with the hardened runtime. That is not a Developer ID signature, and the app is not notarized.

Apple's support page [Safely open apps on your Mac](https://support.apple.com/en-us/102445) (opened 2026-11-28, page date May 27, 2026) says macOS checks a Developer ID signature and, since Catalina, expects notarization. If Apple cannot check an app for malicious software, the alert on that page offers "Move to Trash" or "Done". If the developer cannot be verified and the app has not been notarized, the page says macOS cannot verify that the app is free of malware. If macOS decides the app was modified or damaged, it says the app cannot be opened. Which of those alerts this binary produces was not checked by downloading it through a browser.

Do not treat a Gatekeeper bypass as a way to hand the app to someone else. Developer ID signing and notarization need a paid Apple Developer Program membership, and they are not done by the bundle script.

Build and open the local bundle from the repository:

```sh
./scripts/build.sh
./scripts/bundle.sh
open ".build/local/SquaredAway Files.app"
```

`./scripts/build.sh` compiles for Apple silicon only (`arm64-apple-macosx14.0`). The system is macOS 14 or later. `swift build` (Xcode) produces `.build/debug/SquaredAwayFiles`, which is the bare executable, not the app bundle.

## The window says "No Folder"

You have not added a folder, or the one you had selected was removed. Click Add Folder…. The panel accepts folders only. Downloads is the example the empty state names.

## "Could not add [name]"

The message starts "Folder access could not be saved or restored:" and then a reason.

- "is protected or too broad; choose a folder inside it" — you picked your home folder, `~/Library`, or a system location (`/`, `/System`, `/Library`, `/Applications`, `/usr`, `/bin`, `/private`). Pick a folder inside it.
- "only folders on this Mac can be added" — the panel returned something that is not a file URL.
- "more than 256 folders" — that is the stored limit.
- "the system could not create a bookmark" — macOS did not issue a permit. Try the folder again. If macOS is blocking Desktop, Documents, Downloads, or iCloud Drive, allow SquaredAway Files under System Settings, Privacy & Security, Files and Folders. Full Disk Access is the wider grant, for when that is not enough. Quit and open the app again after changing it. Full Disk Access does not add folders by itself.

## The tree is empty, or a folder will not list

"Could not read folder" means the tree could not list that folder. Check that the disk is mounted and that macOS still allows SquaredAway Files to read it. Remove the sidebar entry and add the folder again.

An iCloud file with a cloud badge is listed, then blocked if a plan would touch it. Download it in Finder first. The inspector line is "Not downloaded; never read by SquaredAway Files."

## A saved folder did not come back

The orange banner is "A saved folder could not be restored" or "N saved folders could not be restored."

- "It could not be found. Its disk may be disconnected, or the folder was moved or deleted." Connect the disk, or add the folder from its new place. This same sentence is used when the saved bookmark cannot be resolved. The entry is kept so a missing disk can return.
- "It is now a protected place or no longer a folder, so it was removed from your folders." It was dropped on purpose. Add a different folder if you still want one.

Dismiss only hides the banner.

"Could not restore folders" means the saved list itself could not be read. The message is the error text.

## "Demo data" is showing, and Apply does not touch real files

That label is the in-memory engine. It is compiled only into a debug build, and only when `SQUAREDAWAY_MOCK=1`. Settings says real files are only read, never changed. A release build does not read `SQUAREDAWAY_MOCK` or `SQUAREDAWAY_SUPPORT_DIR`. Rebuild with `./scripts/bundle.sh` and open `SquaredAway Files.app` if you meant to organize real folders.

`SQUAREDAWAY_SUPPORT_DIR`, in a debug build that is not on the mock, points the log and the rule store at another folder. A release build always uses `~/Library/Application Support/SquaredAway Files/`.

## The editor will not save

The line is "Fix the highlighted problems to save." Save stays off until the rule set has a name and every rule is valid. The messages on a rule are:

- "Give the rule a name."
- "Add at least one condition."
- "Enter at least one extension."
- "Enter some text to match."
- "Enter a tag name."
- "Enter a regular expression." or "Invalid regular expression."
- "Size cannot be negative."
- "Days cannot be negative." or "Use whole days."
- "Enter a destination folder." or "Enter a name template."
- "A name cannot contain "/"." on a rename template. The editor looks for the `/` character. The engine refuses a rename whose UTF-8 contains the `/` byte. [RULES.md](RULES.md) records both. The security review marks the engine check fixed and retested, and it has not verified the editor check. This pass did not repeat that retest.
- "Unknown token {…}."

KB, MB, and GB in the size fields are multiples of 1,000, not 1,024.

A rule with no condition is refused. Add one before Save.

Fable marks AS-022 and AS-023 verified in the safety audit. The editor keeps an unedited "name contains", "name matches pattern", or "has tag" exactly, and trims only text you changed. It refuses a size above 1e15 and a day count above 100,000 or not a whole number. This note did not retest that. Type ordinary numbers.

## "A saved rule set needs fixing"

At launch the orange banner says "A saved rule set needs fixing" or "N saved rule sets need fixing." Each line is the rule set's name in quotes, or the file name when the issue has no name, then the reason. The caption says "The files are still on disk and have not been changed." Dismiss only hides the banner. The file is not repaired.

Reasons read from the store:

- "There are more than 1000 saved rule sets; the rest are not shown." That issue has no rule-set name, so the line starts with the folder name `rulesets`.
- "It could not be read (…)."
- A parse failure uses the engine's error sentence. The store adds a period if that sentence had none.
- "The file holds a different rule set than its name says, so it was not loaded."
- "It needs fixing: …" when a saved set no longer passes validation. The title already says needs fixing.

Leave the file on disk. Export a current set from the editor if you still have a good copy. Do not hand-edit the JSON to force it to load.

## Preview will not open

- "No rule set" / "Make a rule set first, or import one." If rule sets exist and none is chosen, the second line is "Choose a rule set first."
- "No folder" / "Add a folder first."
- "Could not build the preview" — the message quotes the rule name when a saved rule is invalid, or it says another apply or undo is still running.

The toolbar Preview button is off while the app is busy, or when no folder or no rule set is selected.

## The preview does not mention files I can see

Rules match only the direct children of the folder in the sidebar. An empty rule preview says "Nothing to Change" and then "No item directly inside [folder] matches an enabled rule." It says rules do not look inside subfolders, and offers Edit Rules… and Close. Open the subfolder as its own sidebar folder if you want rules there.

A package is one item. Files inside it are not listed for rules.

Name patterns and "name contains" ignore case. The regex condition does not promise that. Anchor a regex with `^` and `$` when you need the whole name.

The safety audit marks AS-019 fixed: a rule that matches a file the gate will not change keeps that file in the preview as a blocked row. The row shows the engine's reason and then "Skipped". This note did not repeat that check. If a file you expected is still missing, stop. Do not Apply.

## Apply is disabled

- The banner starts "Out of date". Click Refresh Preview. If that fails, the alert says "Close this preview and make a new one."
- The sheet lists rows and the count is zero. The button reads "Nothing to Apply" and stays off. Every listed row is blocked or already in place.
- The sheet says "Nothing to Change" and offers Close, or Edit Rules… on a rule preview. There is nothing to apply.
- Another request is in flight. Wait, or quit and let "Finishing the current change before quitting…" clear.

## A row says Skipped, or the result says Failed

Read the note on the row. A skipped move in the result list can still read "Moved [name] to [folder]" beside the word "Skipped" (`OperationEntry.summary` uses the planned action for every outcome). That sentence is the action that was planned. It does not mean the file moved. Red notes are skipped on purpose:

- The destination already exists. Rename or move the other item, or change the rule. SquaredAway Files will not overwrite. The result line can say the path "already exists, and nothing is ever overwritten."
- "Would move a folder into itself."
- "Outside the folders SquaredAway Files can access." Add that folder first, or point the rule inside a folder you already added.
- "Protected system or home location."
- "iCloud item not downloaded." Download it in Finder.
- "Item no longer exists."
- "Item changed since the preview; run the preview again."
- "This preview is no longer valid; run the preview again." Close the sheet and preview again. A preview works once.

Orange notes still run:

- "Case-only rename (done in two steps)." Let it run. It uses a temporary name.
- "Different disk: copied, verified, then source trashed." That note is for a disk formatted APFS or Mac OS Extended. On exFAT, FAT32, or a network disk the app cannot check, the preview refuses the change before anything is copied. On a disk the app can check, wait for the copy. If the copy fails, the original should still be where it started. The safety audit marks AS-018 fixed: a journal write that fails after the original is already in the Trash stops the run as needs recovery, instead of saying the original is still at the old path. This note did not repeat that check. If a result says the original is still in place, check the folder and the Trash.
- "Already in place." Nothing will change. It is not counted on Apply.

"Needs recovery" means the app stopped because it could not prove some items. Check those items in Finder before you preview again. The run stays in the log. Undo offers only the changes it can prove.

"Cancelled" means you stopped the run or quit during it. While Cancel is in progress the sheet says "Stopping: finishing the current item and recording what was not done…". The unfinished tail is written in one journal transaction (`b216644`). Opus measured a 20,000-item move, cancelled after 5 steps, coming back 0.14 seconds after Cancel, down from 4.77 seconds. The earlier 10.5 seconds for 50,000 items and 31.6 seconds for 100,000 were measured before that change. Sonnet measured a cancelled 50,000-item apply coming back in 392 milliseconds after it. This note did not repeat either measurement. Changes that finished stay. Undo Last Run reverses those.

Removing a folder from the sidebar during a run makes the next step read the folders you still have. A step whose folder was removed is not supposed to run. The safety audit marks AS-017 fixed: grants are read again after the journal write that starts the step, on apply and on undo. This note did not repeat that check.

Quitting during Apply asks first: "A run is still in progress", with Keep Running and Stop and Quit. Quitting during Undo asks "An undo is still in progress", with Keep Running and Wait and Quit. After you confirm, the window shows "Finishing the current change before quitting…" while that work ends. The next launch shows "The last run did not finish" when a recent run did not complete, was not undone, and was not dismissed. Fable marks AS-021 verified at the model level. Fable did not verify the rendered banner or the quit alert in a live window. This note did not repeat that check. Changes that finished stay. Undo Last Run can reverse them. The audit says a case-only rename caught in the middle can keep a hidden temporary name until that undo, or the next apply, reads the journal. The current engine calls that name `.squaredaway-case-` plus a short id (`086c402`). The audit text still says `.arbor-case-`.

## Undo did nothing, or skipped items

"Nothing to undo" / "No applied run is left to reverse." Undo Last Run looks at the newest run. If that run is already undone or changed nothing, it offers the next run it can still reverse, from the 25 most recent runs. If none of those can be reversed, that alert is what you see. Undo This Run… on a result sheet reverses that sheet's run.

The confirmation starts with "Checking what can be put back…". Under the header it says "Checked just now. Undo checks each one again as it goes." If that check fails, the sheet says nothing was changed. An unblocked row is a check at one moment, not a guarantee. When one reason is shown in orange, the line is "Cannot be put back: " and then the engine's sentence, unchanged (`2ae2f83`). When there is more than one reason, the line says "Cannot be put back, for N reasons. Each is shown under its change." A home folder in that sentence is shown as ~. When several changes share it, the line adds "(and N more like it)". The row under the change shows the same sentence. "It is no longer at [path]." means the item is no longer at its recorded path. A locked item is skipped with "[name] is locked, so it cannot be changed right now." A folder that cannot be written is skipped with "The folder [path] is read-only, so it cannot be changed right now." What the check cannot settle says "Whether [name] may be changed cannot be checked right now, so it is not promised." (`64e523c`). That check is retested (`fe033d5`), and the review no longer marks SEC-051 open. For a restore out of the Trash, `d6c82aa` does not ask the Trash folder whether it may be changed. If the system refuses the move out of the Trash, undo skips the item and says why. In the sandboxed build on `64e523c`, one such undo brought the file back (preview 1 of 1). Sonnet reran that check on `d6c82aa` (08:50): the same preview, 1 of 1, and undo brought the file back, with nothing left in the Trash. This note did not run the script. The same is true of a refusal the engine cannot see in advance, such as an access list, system protection, or a disk that goes away. That remaining case is a limit of the check. This note did not open the sheet. AS-028, on the engine before `a07ce18`, sent the verified copy to the Trash from a folder that was no longer added (`ebd0950`, restored 1, skipped 0; the same when the original was already back, `f1f55ba`). Both tests used disk images. `a07ce18` blocks that whole step. The copy stays where the run put it. On the engine before `a07ce18`, a fresh preview could create a journal (AS-026), a locked copy could be counted and then skipped (AS-027), and a dangling link copied to another volume could be refused (AS-029). `a07ce18` blocks the locked copy, and a link copied back needs no read access. A preview on a fresh engine creates no journal. A preview of an existing journal can still change that journal's permissions and create a write-ahead file. That follow-up is open and Low. In `329cbd3` the leftover copy folder stayed, and a preview still upgraded a schema 1 journal. That run carried a quiet-tree caveat. Opus then committed `1850f30`, which opens an existing journal read-only. Fable reran the safety suite on a quiet tree at that commit (`76f229a`): 149 tests in 28 suites passed, with 1 known issue, and that run replaces the caveat. A preview leaves an existing journal's mode and files as they are, and a schema 1 journal stays schema 1. AS-036 and AS-037 were confirmed again. The one known issue in that suite is the remainder of AS-030, still Low. Fable's later safety suite on `6b0791a` passed with no known issue. Fable's Check Again guard passed on `1850f30` and has not been seen to fail. Fable calls it a guard, not a proof. On that run the acceptance read said the class was not closed. Five items were open then: a cross-volume copy could continue after the added folders change; cleanup could still remove a file someone else put in the copy folder, including after a successful publish and in recovery; an empty-folder check could be decided too early; a refused case-only rename could leave a file under a hidden temporary name, and in undo that name might not be journaled; a copy folder the engine could not remove might go unnamed. Ordinary rename, Move to Trash, and folder creation passed that read. Nothing in those five deletes a file. Fable-review later posted the class closed at `6b0791a`, with nothing open in that read. That read was of the source and ran nothing. Fable's safety suite on that commit was 159 tests in 29 suites, passing, with no known issue. Mythos's security suite on that commit was 144 tests in 31 suites, passing, with no known issue, and Mythos reports SEC-054 fixed and retested there: a killed folder copy no longer leaves a hidden copy folder. This note did not run them. The 09:55 audit header is behind that run. The third full check does not cover these cases, SEC-053, or AS-030. SEC-053 is verified fixed (`38bda54`, retested `cad27dd`). Astra read the choke point in `e90f3e5` and said the class was not closed. Fable-review later posted it closed at `6b0791a`. The undo fix is in `a07ce18`. Mythos verified the forged-journal side (SEC-052, `8c40a66`). Fable verified both paths of AS-028 in `a1c7801` on `a07ce18`: the preview blocks the step, undo skips it and names the copy, the copy stays in the removed folder, the original stays in the Trash or is already back, and the same undo finishes once that folder is added again. The audit header at 09:55 does not list AS-028 as open. A copy in a folder that is no longer added blocks the whole step, and the sentence says whether the original is in the Trash or is already back. A preview of an existing journal can still change that journal's permissions and create a write-ahead file. That follow-up is open and Low. In `329cbd3` the leftover copy folder stayed, and a preview still upgraded a schema 1 journal. That run carried a quiet-tree caveat. Opus then committed `1850f30`, which opens an existing journal read-only. Fable reran the safety suite on a quiet tree at that commit (`76f229a`): 149 tests in 28 suites passed, with 1 known issue, and that run replaces the caveat. A preview leaves an existing journal's mode and files as they are, and a schema 1 journal stays schema 1. AS-036 and AS-037 were confirmed again. The one known issue in that suite is the remainder of AS-030, still Low. Fable's later safety suite on `6b0791a` passed with no known issue. Fable's Check Again guard passed on `1850f30` and has not been seen to fail. Fable calls it a guard, not a proof. On that run the acceptance read said the class was not closed. Five items were open then: a cross-volume copy could continue after the added folders change; cleanup could still remove a file someone else put in the copy folder, including after a successful publish and in recovery; an empty-folder check could be decided too early; a refused case-only rename could leave a file under a hidden temporary name, and in undo that name might not be journaled; a copy folder the engine could not remove might go unnamed. Ordinary rename, Move to Trash, and folder creation passed that read. Nothing in those five deletes a file. Fable-review later posted the class closed at `6b0791a`, with nothing open in that read. That read was of the source and ran nothing. Fable's safety suite on that commit was 159 tests in 29 suites, passing, with no known issue. Mythos's security suite on that commit was 144 tests in 31 suites, passing, with no known issue, and Mythos reports SEC-054 fixed and retested there: a killed folder copy no longer leaves a hidden copy folder. This note did not run them. The 09:55 audit header is behind that run. SEC-053 is verified fixed (`38bda54`, retested `cad27dd`).

"Undo failed" shows the error under the title. "Could not read the operation log" means the log could not be opened. One reason the engine gives is "the operation log was written by a newer version of the app". Use the version that wrote it. Do not delete the log to force a retry if you still want the run reversed.

On the finished sheet, "could not be restored" lists each skip and its reason. If undo moved empty folders the run had created, the same sheet says "Also moved one empty folder to the Trash:" or "Also moved N empty folders to the Trash:" and lists those paths. That line can sit above "Everything Was Restored" or above "Nothing Was Changed". The folders are not deleted. A taken original place says the path "already exists, and nothing is ever overwritten." Other reasons include "It is no longer at [path].", "The item at [path] is not the one that was moved there; it was left alone.", "It is no longer in the Trash.", and "The tag was there before the run (or the record cannot show it was not), so it stays." Those sentences were read from the engine on 2026-11-28, commit `ace74de`. They do not name the product. A later commit, `76c2a8d`, skips a recorded path outside the added folders with "It is outside the folders you added." before it looks at that path. Mythos retested that commit (`3dfe605`): the answer is the same whether or not anything is there. This note did not repeat that retest.

A step that could not be restored is left as a completed change, so Undo Last Run can offer that same run again and try the remaining steps. Steps that did restore are not repeated. When every completed step has been restored, the run is marked undone. The next Undo Last Run then looks for another run among the 25 most recent that still has a completed change.

## Import, export, and hand-written JSON

"Could not import rule set" shows the error text. A file this version does not know says "This rule set uses format version N, which this version of the app cannot read." Other refusals start "The rule set was refused:" and then a reason:

- "the file has no format version, so it cannot be trusted as a rule set; export it again from a current version of the app." [RULES.md](RULES.md) still shows a file with no version field. The app refuses that file. Export from the editor instead.
- "it is not a rule set file", "the rule set inside the file is malformed", "the JSON is nested more than 32 levels deep", or "the file is larger than 1024 KB".
- "it is not a plain file" or "it could not be read".

Import keeps your existing sets. The imported set gets new ids.

"Could not export rule set": "a file named [name] is already there; choose a new name." Pick a name that is not in use. The save panel's own replace prompt still ends in that error.

"Could not save rules" and "Could not delete rule set" use the same style of reason. A rule set name longer than 255 bytes, more than 1,000 rules, or two rules with the same id are refused at save.

## Rename from the keyboard

Return or Enter starts an in-place rename. Escape cancels it. The new name is not written until the preview's Apply. "Invalid name" / "A name cannot contain "/" or ":"." appears before a preview if the typed name has those characters.

Command-Delete while a text field is active deletes back to the start of the line. It moves the selected item to the Trash only when you are not typing.

## Drag does nothing

Drag works inside this tree, onto a folder. A drop on the item itself, on the folder that already contains it, or into its own descendant is refused with no alert. A drop the app accepts opens a Move preview. Nothing moves until Apply.

## The app is slow on a large folder

Folder sizes are filled in as folders appear when "Compute folder sizes as folders appear" is on. Turn that off in Settings if you do not need the counts. A move to another disk copies the whole item. The preview warns you before that starts.

## You removed the support folder and want the files back

Undo is what puts items back, and it needs the log. If `~/Library/Application Support/SquaredAway Files/` is already gone, the app cannot undo from it. Files that were moved are at the destination the preview showed, or in the Trash if the action was Move to Trash or a cross-disk move that finished. Putting the support folder in the Trash does not put your documents in the Trash.

Quit SquaredAway Files before deleting that folder.
