# User guide

SquaredAway Files shows folders you choose as a tree. You write rules that move, rename, tag, or trash items. The app lists every change and does not write until you click Apply. You can undo that run. The only removal is the Trash.

This guide describes the app in this repository. It is not a published release, and it is not a download. Open the copy you build locally, as in [First run](#first-run).

A release build uses the on-disk engine. A debug build does the same unless `SQUAREDAWAY_MOCK=1`, which is an in-memory sample and does not change real folders. That switch is absent from a release build. When it is on, the tree header says "Demo data".

## First run

SquaredAway Files needs macOS 14 or later. The script in this repository compiles for Apple silicon (`arm64-apple-macosx14.0`).

From the repository:

```sh
./scripts/build.sh
./scripts/bundle.sh
open ".build/local/SquaredAway Files.app"
```

The bundle identifier is `dev.camozeroday.squaredawayfiles`. The script signs the app ad hoc, with the hardened runtime. That is not a Developer ID signature, and it is not notarization. macOS may refuse to open it. See [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

The window title is SquaredAway Files until you select a folder. Then the title is that folder's name. The window has three columns: folders and rule sets on the left, the tree in the middle, and an inspector on the right.

The first tree is empty. It says "No Folder" and "Add a folder to see it as a tree. Downloads is a good first one."

Settings (the standard Settings window) has two tabs, General and About. About shows the name, a version and build taken from the app bundle, and the line "A local-only file organizer built around a file tree." The `0.1.0` baked into `scripts/bundle.sh` is that script's default. It is not a published version.

General lists four statements: "Every change is shown in a preview before anything moves.", "Nothing is ever deleted. Removed items go to the Trash.", "The newest run can be undone, and a result sheet can undo the run it shows.", and "Fully offline. No network access, no telemetry." Those lines are in `SettingsView.swift`. Undo Last Run still looks through the 25 most recent runs, as [Undoing](#undoing) describes. This guide did not open Settings.

## Adding a folder

Click Add Folder, or choose Add Folder… (Command-O). The open panel says: "Choose folders for SquaredAway Files to organize. Nothing changes until you apply a preview." You can pick more than one folder. You cannot pick a file.

Each folder appears under Folders in the sidebar. Select one to load its tree. The tree loads one level at a time. Expand a folder to load the level inside it.

A package (an `.app`, a `.photoslibrary`, an `.xcodeproj`, and the same kind of bundle) is one row. The tree does not open it. A symlink is listed as "Alias (not followed)" and is not followed. An iCloud file that is not downloaded is marked. The inspector says "Not downloaded; never read by SquaredAway Files." SquaredAway Files does not read it, because reading it would start a download.

`.DS_Store`, files whose names start with `._`, and Time Machine backup folders are not shown and are not planned.

Your home folder itself cannot be added. Neither can `~/Library`, `/`, `/System`, `/Library`, `/Applications`, `/usr`, `/bin`, or `/private`. Pick a folder inside one of those, such as Downloads. The alert starts "Could not add" and then the folder name. Details are in [PERMISSIONS.md](PERMISSIONS.md).

Removing a folder uses the sidebar context menu, "Remove from Sidebar (Keeps Files)". On a folder the app cannot open, the button is "Remove from Sidebar". Either one drops SquaredAway Files's permit for the folder. It does not move or delete the folder. If one of the 25 most recent runs changed a file in that folder and that run is not already undone, the app asks first. The note says the files stay where they are, and that Undo cannot reverse that run unless the folder is added again. A folder no recent run has changed is removed at once. This guide read that from `AppModel.requestRemoveRoot` and did not click through it.

The next launch brings the same folders back from saved bookmarks. If one cannot be brought back, an orange banner lists it. Dismiss hides the banner. The two reasons the app shows are in [Warnings and banners](#warnings-and-banners).

## The tree

Each row can show a name, a size, an item count, and a modified date. A size that is not ready yet shows "--". A size of zero shows "0 bytes". Sort by Name, Size, or Date Modified, and flip the direction with the arrow button. Settings has "Sort new windows by" and "Compute folder sizes as folders appear" (on by default).

The inspector shows Kind, Size, Contains (folders only), Modified, Where, iCloud when the file is not downloaded, and Tags. With nothing selected it says "No Selection".

Quick Look: select an item and press Space, or click Quick Look in the inspector. Settings has "Show files with Quick Look in the inspector as I select them", off by default. Its caption says files are only rendered when you click Quick Look or press Space. An iCloud file that is not downloaded is not previewed, and neither is a symlink.

Shortcuts are in [KEYBOARD.md](KEYBOARD.md). Arrow keys move in the tree. Return renames in place. Command-Delete moves the selection to the Trash, after a preview. Type the start of a name to jump to that row. Double-click a folder to expand or collapse it. Double-click a file for Quick Look.

Drag stays inside this tree. Drop a row onto a folder to raise a move preview. A drop onto the item itself, onto its current parent, or into its own descendant is refused, and no preview appears.

## Writing a rule

A rule set is an ordered list of rules. The sidebar shows each set and how many of its rules are enabled. The check mark is the set the toolbar will preview. Choose a set in the Rule Set menu, or click the row.

Until there is a rule set, a bar above the tree says "No rule set yet. A rule set is a list of rules for tidying a folder. Make one to see what it would do to this folder." and offers New Rule Set…. After a save, that place says "Rules saved. Preview what they would do to this folder." with a Preview button.

New Rule Set opens the editor with the name "New Rule Set" and one rule named "New Rule": extension `pdf`, move to `Documents`. Nothing is stored until you click Save. Cancel discards the editor.

Edit Rules… (Command-Shift-E) opens the active set. The editor says "First matching rule wins for each item" and "Rules act on items directly inside a folder; subfolders are not searched." Saving a rule does not move any files. Fable marks AS-022 and AS-023 verified in the safety audit. The editor keeps an unedited "name contains", "name matches pattern", or "has tag" exactly, and trims only text you changed. It refuses a size above 1e15 and a day count above 100,000 or not a whole number. This guide did not retest that. Type ordinary numbers, and read the preview after any save.

Each rule has:

- A name. An empty name shows "Untitled" in the list and "Give the rule a name."
- An enable switch. A disabled rule is skipped.
- Match mode: "All conditions" (every condition must match) or "Any condition" (one is enough).
- One or more conditions. "Add at least one condition" if there are none.
- One action.

Conditions in the editor:

| Condition | What you enter |
|---|---|
| Extension is one of | Extensions separated by commas or spaces, such as `pdf, jpg, png`. A leading dot is dropped. The app stores them in lowercase. |
| Name contains | Text. Matching ignores case. |
| Name matches pattern | An fnmatch pattern. `*` is any run of characters, `?` is one character. Matching ignores case. The field's example is `Screenshot *`. |
| Name matches regex | A regular expression. An invalid pattern says "Invalid regular expression." The field's example is `^IMG_\d+`. |
| Size is at least, Size is at most | A number and a unit: bytes, KB, MB, or GB. Those units are 1, 1,000, 1,000,000, and 1,000,000,000 bytes. A negative size is refused. |
| Modified more than | Whole days. The label continues "days ago". |
| Modified within | Whole days. The label continues "days". |
| Has Finder tag | The tag name. |
| Kind is | File, Folder, Package, or Alias. |

Actions:

| Action | What you enter |
|---|---|
| Move to folder | A folder path. The caption says it is relative to the folder being organized, or an absolute path. `~` at the start is your home folder. |
| Rename | The whole new name. A slash is refused. |
| Add Finder tag | A tag name. Tags already on the item stay. |
| Move to Trash | No extra field. The editor says items go to the Trash and can be restored with Undo, and that nothing is deleted outright. |

Buttons under a move or rename insert tokens. Move offers `{year}`, `{month}`, `{day}`, `{ext}`, and `{parent}`. Rename offers those plus `{name}` and `{seq}`. An unknown token is refused.

The tokens expand like this. `{name}` is the name without its extension. `{ext}` is the extension in lowercase, so `Report.PDF` contributes `pdf`. `{year}`, `{month}`, and `{day}` come from the item's modification date, in the local calendar, as four digits, two digits, and two digits. If there is no modification date, the creation date is used, and if that is missing too, the current date. `{parent}` is the name of the folder the item is in now. `{seq}` starts at 1 and counts items that matched that rule, in the order the folder was read (name order). A rename of `{name}.{ext}` on a file with no extension does not leave a trailing dot.

A move path such as `Documents/PDFs` is inside the folder you are organizing, so a file in Downloads lands in `Downloads/Documents/PDFs/`. Use an absolute path when the destination is somewhere else. A move to another disk is warned about in the preview. See [Warnings and banners](#warnings-and-banners).

Save stays off while anything is invalid. The editor says "Fix the highlighted problems to save." A blank rule-set name also keeps Save off.

Delete Rule Set… asks you to confirm. The message is "This deletes the rules only. No files are touched."

Import Rule Set… reads a JSON file. Export… writes one and will not replace a file that is already there; the alert tells you to choose a new name. Import always stores a new copy. It does not replace a rule set you already have.

The file the app writes looks like `{"formatVersion": 1, "ruleSet": { ... }}`. A file with no format version is refused. The alert says to export it again from a current version of the app. [RULES.md](RULES.md) still describes an older file with no version field. Do not import that shape. This guide does not include starter files. Those are a later pass.

## Reading a preview

Preview (Command-R) runs the active rule set against the selected folder. With no rule set, the alert is "No rule set". If you have none yet, it says "Make a rule set first, or import one." If you have some and none is chosen, it says "Choose a rule set first." With no folder, it is "No folder" / "Add a folder first."

The sheet title is "Preview:" plus the rule set name, and "in" plus the folder name. Under that, a rule preview says: "Rules act on items directly inside [folder]. Subfolders are not searched." Expanding the tree does not change that. Rules do not look inside subfolders, and they do not read what is inside a file.

The header counts three things:

- "N will change" — items Apply will act on.
- "N with warnings" — items that are not blocked but carry an orange note. A case-only rename and a move to another disk are warnings. So is "Already in place".
- "N blocked, will be skipped" — red rows. Apply will not change them.

Rows are grouped by rule, in rule order. Each row names the action (Move, Rename, Tag "…", or Move to Trash), the item, and the destination when there is one. A blocked row is struck through and ends with "Skipped".

If no enabled rule matches, the sheet says "Nothing to Change". Under that, a rule preview says "No item directly inside [folder] matches an enabled rule. Rules look only at items directly inside [folder], not inside its subfolders. Change the rules, or add the subfolder itself with Add Folder." The buttons are Edit Rules… and Close. A preview of one item you asked for, a rename or a move, says "No item in [folder] would change." and the button is Close.

When the sheet has rows, the footer says "Nothing changes until you click Apply. Applying a preview is one run. Undo Last Run puts back what that run changed, and lists anything it cannot." Cancel closes the sheet and writes nothing. Apply N Changes is the count of items that will change. It does not include blocked rows or rows that are already in place. When that count is zero, the button reads "Nothing to Apply" and stays off.

While the sheet is open, the tree marks planned rows and blocked rows.

Rename (Return), Move to Trash… (Command-Delete), and a drag use the same sheet. Their titles are "Rename", "Move to Trash", and "Move". They do not show the subfolder sentence, because they are the one item you asked for, not a rule sweep. They still write nothing until Apply.

## Applying

Click Apply. The sheet says "Applying…" and shows how far the run has got. Cancel stops before the next item. While it waits, the sheet says "Stopping: finishing the current item and recording what was not done…". Items already changed stay changed. The unfinished tail is written in one journal transaction (`b216644`). Opus measured a 20,000-item move, cancelled after 5 steps: the run came back 0.14 seconds after Cancel, down from 4.77 seconds, with the same outcomes. The earlier 10.5 seconds for 50,000 items and 31.6 seconds for 100,000 were measured before that change. Sonnet measured a cancelled 50,000-item apply coming back in 392 milliseconds after it. This guide did not repeat either measurement. The sheet then says "Cancelled" and "The run stopped early. Completed changes stay in place; Undo Last Run reverses them."

When the run finishes normally, the title is "Applied". The counts are "done", "skipped", and "failed". A line can also say "unresolved" when an entry is unfinished or needs recovery.

Each line is one item: Done, Skipped, Failed, Undone, Unfinished, or Needs recovery, plus a short summary ("Moved …", "Renamed …", "Tagged …", "Moved … to the Trash"). A skipped or failed line can include a reason under the summary.

"Needs recovery" means SquaredAway Files could not prove the state of some items and stopped. The sheet tells you to check the items marked "Needs recovery" in Finder before doing anything else. The run stays in the log.

Undo This Run… on that sheet reverses the run the sheet is showing. Done closes the sheet.

Only one apply or undo runs at a time. If another is still going, the message is "Another apply or undo is still running. Wait for it to finish."

Quitting during Apply asks first: "A run is still in progress", with Keep Running and Stop and Quit. Quitting during Undo asks "An undo is still in progress", with Keep Running and Wait and Quit. After you confirm, the window shows "Finishing the current change before quitting…" while that work ends. The next launch shows "The last run did not finish" when a recent run did not complete, was not undone, and was not dismissed. Dismiss stores that run and does not show the banner again. Fable marks AS-021 verified at the model level. Fable did not verify the rendered banner or the quit alert in a live window. This guide did not repeat that check. Changes that finished stay. Undo Last Run can reverse them. The audit says a case-only rename caught in the middle can keep a hidden temporary name until that undo, or the next apply, reads the journal. The current engine calls that name `.squaredaway-case-` plus a short id (`086c402`). The audit text still says `.arbor-case-`.

A preview can be used once. Applying it again, or applying one that was edited, fails. The message says the preview cannot be applied and tells you to make a new one.

## Undoing

Undo Last Run (the toolbar, the Organize menu, or Command-Z when you are not typing in a text field) looks up the newest run that still has a completed change. If that run was already undone, it offers the next one it can still reverse, from the 25 most recent runs. If none of those can be reversed, the alert is "Nothing to undo" / "No applied run is left to reverse." Undo This Run… on a result sheet reverses that sheet's run. The journal keeps every run from the last 90 days and at least the newest 200 finished runs. A run that is unfinished, or that still needs recovery, is not removed. A run that has been removed is no longer undoable. This sentence is read from `OperationLog.swift`. This guide did not run a prune.

The confirmation opens on "Checking what can be put back…". Cancel closes it and changes nothing. The list is the engine's undo preview (`1755c2b`), last change first, not a copy the app kept. Undo Last Run, Undo This Run…, the recovery sheet, and the launch banner all open this sheet. The title is Undo and the rule set name. When every listed change can be put back, the note says "1 change can be put back, last change first." or "N changes can be put back, last change first." (`2ae2f83`). It also says "Nothing is overwritten: if an original spot is taken, that item is skipped." When some cannot, it says "N of M changes can be put back; K cannot right now." and the same overwrite sentence. Under that note the sheet says "Checked just now. Undo checks each one again as it goes." (`5f7efdf`). An unblocked row is a check at one moment, not a guarantee. One orange line says "Cannot be put back: [reason]", or "Cannot be put back, for N reasons. Each is shown under its change." A blocked row shows the engine's own sentence under it. When the orange line names one reason, the line shows the engine's sentence unchanged (`2ae2f83`). A home folder in that sentence is shown as ~. When several changes share it, the line adds "(and N more like it)". The row under the change shows the same sentence. The button says "Undo 1 change" or "Undo N changes" and counts only the changes that are not blocked. It stays off when that count is zero. If the check fails, the sheet says "SquaredAway Files could not check what can be put back ([reason]). Nothing was changed." If the check names another run, it says "The check answered for a different run. Nothing was changed." A cancelled run still says "This run was cancelled part way. Only the finished part is listed." A run that needs recovery says "This run needs recovery. Only changes SquaredAway Files can prove are listed; others are left alone."

The recovery sheet and the launch banner still look the run up among the 25 most recent before opening the sheet (`5dd7ec7`). The rows themselves come from the preview for that run's id. Fable marks AS-024 verified. AS-025 is verified fixed in `de02c94` (`667a163`). For a folder and a folder inside it, and for a two-step plan the app cannot build, the preview no longer marks the later step blocked. Fable's tests show no blocked row and undo restores both. This guide did not repeat that. A step the preview will not promise says "It depends on another change in this run that cannot be checked in advance, so it cannot be promised right now." SEC-050 is retested (`3dfe605`): a recorded path outside the added folders is skipped with "It is outside the folders you added." whether or not anything is there. Sonnet's 300-file check ran before that commit and showed 0 of 300 with Undo off after Remove from Sidebar. SEC-051 is marked fixed at `64e523c` and `d6c82aa` and retested (`fe033d5`). A locked item is skipped with "[name] is locked, so it cannot be changed right now." A folder that cannot be written is skipped with "The folder [path] is read-only, so it cannot be changed right now." What the check cannot settle says "Whether [name] may be changed cannot be checked right now, so it is not promised." The review marks that retest in `fe033d5`. For a restore out of the Trash, `d6c82aa` does not ask the Trash folder whether it may be changed. In the sandboxed build on `64e523c`, undo of one Move to Trash step put the file back (preview 1 of 1, `fa1762b`). Sonnet reran that check on `d6c82aa` (08:50): the same preview, 1 of 1, and undo brought the file back, with nothing left in the Trash. This guide did not run the script. Nothing is lost when undo skips. The contract says that a refusal the engine cannot see in advance (an access list, system protection, or a disk that goes away) is a limit of this check, not a new finding, as long as undo skips the step and says why (`d368cc6`). This guide did not retest that, and it did not open the sheet. AS-028, on the engine before `a07ce18`, sent the verified copy to the Trash from a folder that was no longer added (`ebd0950`, restored 1, skipped 0; the same when the original was already back, `f1f55ba`). Both tests used disk images. `a07ce18` blocks that whole step. The copy stays where the run put it. On the engine before `a07ce18`, a fresh preview could create a journal (AS-026), a locked copy could be counted and then skipped (AS-027), and a dangling link copied to another volume could be refused (AS-029). `a07ce18` blocks the locked copy, and a link copied back needs no read access. A preview on a fresh engine creates no journal. A preview of an existing journal can still change that journal's permissions and create a write-ahead file. That follow-up is open and Low. In `329cbd3` the leftover copy folder stayed, and a preview still upgraded a schema 1 journal. That run carried a quiet-tree caveat. Opus then committed `1850f30`, which opens an existing journal read-only. Fable reran the safety suite on a quiet tree at that commit (`76f229a`): 149 tests in 28 suites passed, with 1 known issue, and that run replaces the caveat. A preview leaves an existing journal's mode and files as they are, and a schema 1 journal stays schema 1. AS-036 and AS-037 were confirmed again. The one known issue in that suite is the remainder of AS-030, still Low. Fable's later safety suite on `6b0791a` passed with no known issue. Fable's Check Again guard passed on `1850f30` and has not been seen to fail. Fable calls it a guard, not a proof. On that run the acceptance read said the class was not closed. Five items were open then: a cross-volume copy could continue after the added folders change; cleanup could still remove a file someone else put in the copy folder, including after a successful publish and in recovery; an empty-folder check could be decided too early; a refused case-only rename could leave a file under a hidden temporary name, and in undo that name might not be journaled; a copy folder the engine could not remove might go unnamed. Ordinary rename, Move to Trash, and folder creation passed that read. Nothing in those five deletes a file. Fable-review later posted the class closed at `6b0791a`, with nothing open in that read. That read was of the source and ran nothing. Fable's safety suite on that commit was 159 tests in 29 suites, passing, with no known issue. Mythos's security suite on that commit was 144 tests in 31 suites, passing, with no known issue, and Mythos reports SEC-054 fixed and retested there: a killed folder copy no longer leaves a hidden copy folder. This note did not run them. The 09:55 audit header is behind that run. The third full check does not cover these cases, SEC-053, or AS-030. SEC-053 is verified fixed (`38bda54`, retested `cad27dd`). Astra read the choke point in `e90f3e5` and said the class was not closed. Fable-review later posted it closed at `6b0791a`. The undo fix is in `a07ce18`. Mythos verified the forged-journal side (SEC-052, `8c40a66`). Fable verified both paths of AS-028 in `a1c7801` on `a07ce18`: the preview blocks the step, undo skips it and names the copy, the copy stays in the removed folder, the original stays in the Trash or is already back, and the same undo finishes once that folder is added again. The audit header at 09:55 does not list AS-028 as open. A copy in a folder that is no longer added is blocked with "The copy this run made is at [copy], in a folder that is no longer added, so this change cannot be finished right now. The original is in the Trash." or "The original is back." Then: "Add that folder again to undo it." A locked copy is blocked with "The copy this run made cannot be moved to the Trash right now ([reason]), so this change cannot be finished." and the same sentence about where the original is. The orange line shows that sentence unchanged (`2ae2f83`). A preview on a fresh engine creates no journal. A preview of an existing journal can still change that journal's permissions and create a write-ahead file. That follow-up is open and Low. In `329cbd3` the leftover copy folder stayed, and a preview still upgraded a schema 1 journal. That run carried a quiet-tree caveat. Opus then committed `1850f30`, which opens an existing journal read-only. Fable reran the safety suite on a quiet tree at that commit (`76f229a`): 149 tests in 28 suites passed, with 1 known issue, and that run replaces the caveat. A preview leaves an existing journal's mode and files as they are, and a schema 1 journal stays schema 1. AS-036 and AS-037 were confirmed again. The one known issue in that suite is the remainder of AS-030, still Low. Fable's later safety suite on `6b0791a` passed with no known issue. Fable's Check Again guard passed on `1850f30` and has not been seen to fail. Fable calls it a guard, not a proof. On that run the acceptance read said the class was not closed. Five items were open then: a cross-volume copy could continue after the added folders change; cleanup could still remove a file someone else put in the copy folder, including after a successful publish and in recovery; an empty-folder check could be decided too early; a refused case-only rename could leave a file under a hidden temporary name, and in undo that name might not be journaled; a copy folder the engine could not remove might go unnamed. Ordinary rename, Move to Trash, and folder creation passed that read. Nothing in those five deletes a file. Fable-review later posted the class closed at `6b0791a`, with nothing open in that read. That read was of the source and ran nothing. Fable's safety suite on that commit was 159 tests in 29 suites, passing, with no known issue. Mythos's security suite on that commit was 144 tests in 31 suites, passing, with no known issue, and Mythos reports SEC-054 fixed and retested there: a killed folder copy no longer leaves a hidden copy folder. This note did not run them. The 09:55 audit header is behind that run. SEC-053 is verified fixed (`38bda54`, retested `cad27dd`).

When Undo cannot check the copy a move to another disk made, it does not finish that change. It names the copy. The sheet says the change cannot be undone right now, and to undo again once the copy can be read. It also says whether the original is already back or still in the Trash. If Undo has already brought the original back and then cannot check the copy, the copy stays where it is, the step names it, and Undo again finishes the step. Fable marks this verified fixed at `95e9f3d`. Once the copy can be read, that same undo finishes and the copy goes to the Trash. This guide did not run it. One live Undo, when another disk is mounted over the copy's folder, can still say to add that folder again even though the folder is added. Undo is still refused. That wording is later.

The Undo button starts the restore. The sheet then says "Restoring…". When it finishes, it counts how many were restored and how many could not be restored. If every listed change was restored, it says "Everything Was Restored". If the run had nothing left to undo, it says "Nothing Was Changed" and says the run may already have been undone. A skip includes the reason under that row. When that undo moved empty folders the run had created, the same sheet says "Also moved one empty folder to the Trash:" or "Also moved N empty folders to the Trash:" and lists each path. That line can sit above either of those titles.

Folders the run created are moved to the Trash afterward only if they are still the same folders and empty apart from `.DS_Store`. They are not deleted outright. A folder that still holds something else is left in place.

Command-Z while a text field is active is ordinary text undo. The Edit menu still titles that item "Undo Last Run…". Command-Shift-Z is the Edit menu item "Redo Typing". It does not run the organize action again.

## Warnings and banners

Red notes block the item. Apply skips it. Orange notes do not block it. The words below are the ones on the preview row. A blocked row can also show a reason from the engine and then the word "Skipped". A skipped result can add a second sentence from the engine.

| Preview row | Blocks | What it means |
|---|---|---|
| "[name]" already exists there | Yes | The destination is already taken. Nothing is overwritten. The result can say the path "already exists, and nothing is ever overwritten." |
| Would move a folder into itself | Yes | A folder cannot be moved into itself. |
| Outside the folders SquaredAway Files can access | Yes | The destination is not in a folder you added. |
| Protected system or home location | Yes | The path is one of the places listed under [Adding a folder](#adding-a-folder). |
| iCloud item not downloaded | Yes | The file is still in iCloud. Download it in Finder first if you want the rule to move it. |
| Item no longer exists | Yes | The item was gone when the plan was checked. |
| Item changed since the preview; run the preview again | Yes | The file at that path is not the one that was previewed. |
| This preview is no longer valid; run the preview again | Yes | The preview was not issued for this apply, was edited, was already used, or is too old. |
| Case-only rename (done in two steps) | No | Only the letter case changes. The rename goes through a temporary name, because the disk may treat the two names as the same file. |
| Different disk: copied, verified, then source trashed | No | On a disk formatted APFS or Mac OS Extended, the item is copied, the copy is checked, and then the original goes to the Trash. The original is not erased in place. A large copy can take a long time, and it can fail with the original still in place. A disk formatted exFAT or FAT32 is not this case. A network disk the app cannot check is not this case either. |
| Already in place | No | The action would not change the item. It is not counted on the Apply button. |

Two items that would land on the same path are a conflict. The earlier one in the plan keeps the destination. The later one is blocked. The preview does not overwrite.

Version 1 does not change files on a disk formatted exFAT or FAT32. Many USB sticks use those formats. A move onto the disk, a move off it, a rename, a move to the Trash, and a tag are refused. It says so before it does anything, and nothing is changed. A network disk the app cannot check is refused the same way. Disks formatted APFS or Mac OS Extended work. Support for exFAT and FAT32 is later.

### Out of date

An open preview can grow an orange banner: "Out of date: [reason] Make a fresh preview before applying." Apply is off until you click Refresh Preview. The reasons the app sets are:

- "The selected folder changed."
- "Folder access changed." (a folder was removed from the sidebar)
- "Files changed since this preview was made." (the app came back to the front and a new plan differed)
- "This preview could not be re-checked."

If Refresh Preview cannot rebuild it, the alert is "Could not refresh the preview" / "Close this preview and make a new one."

### Saved folders

At launch, a banner says "A saved folder could not be restored" or "N saved folders could not be restored", then one line per folder:

- "It could not be found. Its disk may be disconnected, or the folder was moved or deleted." The folder stays in the saved list so a disconnected disk can come back. A bookmark that cannot be resolved uses this same sentence.
- "It is now a protected place or no longer a folder, so it was removed from your folders."

Dismiss hides the banner. It does not fix the folder. Add the folder again if you still want it.

### Saved rule sets

At launch, a banner says "A saved rule set needs fixing" or "N saved rule sets need fixing." Each line is the rule set's name in quotes, or the file name when the issue has no name, then the reason. The caption says "The files are still on disk and have not been changed." Dismiss hides the banner. It does not repair the file. When the issue has no rule-set name, the line starts with the file name. The over-cap issue uses the folder name `rulesets` there. The reason on that line is "There are more than 1000 saved rule sets; the rest are not shown."

### Other alerts

| Title | When |
|---|---|
| Could not read folder | The tree could not list a folder. |
| Could not restore folders | The saved folder list could not be read at launch. |
| Could not add [name] | The folder was refused or the bookmark could not be saved. More than 256 folders is refused. |
| Could not remove folder | The sidebar entry could not be dropped. |
| Could not save rules | Save failed. The message says why. |
| Could not delete rule set | Delete failed. |
| Could not import rule set | The file was refused. See [TROUBLESHOOTING.md](TROUBLESHOOTING.md). |
| Could not export rule set | Export failed, including when the chosen name already exists. |
| Could not build the preview | Planning failed. The message names the rule when a rule itself is invalid. |
| Invalid name | A typed rename contains `/` or `:`. |
| Could not read the operation log | Undo could not read the log. |
| Apply failed | The apply sheet's title when the run throws. The note is the error text. |
| Undo failed | The undo sheet's title when undo throws. |

## What this build does not do

- It does not watch folders. Rules run when you click Preview, not when a file arrives.
- It does not search subfolders, and it does not match on the words inside a file, on OCR, or on EXIF.
- It has no duplicate finder and no disk-usage view.
- It will not permanently delete, and it will not replace a file that is already at the destination.
- It does not change files on a disk formatted exFAT or FAT32. Many USB sticks use those formats. A move onto the disk, a move off it, a rename, a move to the Trash, and a tag are refused. It says so before it does anything, and nothing is changed. A network disk the app cannot check is refused the same way. Disks formatted APFS or Mac OS Extended work. Support for those disks is later.
- If the app stops in the few milliseconds after it makes a copy folder and before it records that folder, the empty folder stays and the step names it. A stop after the empty copy file is made, before that file is recorded, leaves that one empty file in the folder too. Nothing is lost. The original stays where it was. You can remove the folder by hand.
- It does not list older runs. Undo Last Run looks through the 25 most recent and does not offer a run past those.
- The local bundle is ad hoc. It is not notarized. See [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

Privacy, including the support folder, is in [PRIVACY.md](PRIVACY.md). The app keeps its own data under `~/Library/Application Support/SquaredAway Files/` (a sandboxed bundle uses the container path in that note). Inside it, `Journal/operations.sqlite` is the operation log, `roots.plist` is the saved folders, and `rulesets/` holds the rule sets. Those files are not your documents. The log stores paths plus identity and recovery metadata, not file contents. The fields are in [PRIVACY.md](PRIVACY.md).
