# UX copy review

For Sonnet. Read-only pass over `Sources/SquaredAwayFiles/**` on 2026-11-28. No Swift was edited for this note. The product name in anything a user sees is SquaredAway Files.

Each item is a string that is unclear, disagrees with another string, or names a failure without saying what to do next. A "suggest" line is a direction. It is not text the app already shows.

Strings the app displays from the engine are listed at the end. They live outside `Sources/SquaredAwayFiles`. Do not edit those files from this note.

## Fix these

1. The Edit menu says "Undo" and "Redo". Command-Z calls `undoCommand()` in `Sources/SquaredAwayFiles/SquaredAwayFilesApp.swift`, which reverses the newest organize run unless a text field is active. The toolbar button for that same run is "Undo Last Run". The result sheet says "Undo This Run…". "Redo" is text redo and never runs a preview again. Suggest: name the menu item the way the toolbar does, and do not pair it with a Redo that means something else. `docs/KEYBOARD.md` already says Command-Shift-Z does not re-apply a run.

2. Organize menu "Preview Rules" (`SquaredAwayFilesApp.swift`) and the toolbar "Preview" (`ContentView.swift`) call the same function. The toolbar help says "Dry run: show every change before anything moves." "Dry run" is the odd phrase. Suggest one verb, Preview, and help text in the same plain words as the sheet footer ("Nothing changes until you click Apply.").

3. The tree's context menu says "Quick Look" (`TreeView.swift`). The inspector button says "Show Preview" (`InspectorView.swift`). Space and Quick Look open the system panel. Show Preview renders inside the inspector. The button's help mentions Space. The menu item does not say it is the panel. Suggest keeping both actions and making the menu name say it opens the Quick Look panel.

4. Ellipsis is inconsistent. The menus and the empty state use "Add Folder…". The toolbar is "Add Folder". The menu is "Edit Rules…". The toolbar is "Edit Rules". Same actions (`ContentView.swift`, `SquaredAwayFilesApp.swift`). Suggest the ellipsis on the control that opens a panel or a sheet, in both places.

5. The tree column is "Modified" (`TreeView.swift`). The sort menu item is "Date Modified" (`TreeSort.label` in `TreeController.swift`). Suggest one of those labels in both places.

6. Settings says "Sort new windows by" (`SettingsView.swift`). `AppModel.init` reads `defaultSort` once, and nothing applies a later change to the open window. The app scene is a single window. The label describes a window the user does not get. Suggest either applying the choice to the open tree and renaming the label, or saying it takes effect the next time the app opens. The copy and the behavior need to match. This note does not pick which behavior.

7. The old Settings sentence "Every run can be undone from the operation log." is gone. Settings now says "The newest run can be undone, and a result sheet can undo the run it shows." (`SettingsView.swift`). Undo Last Run still looks through the 25 most recent runs for one that is not undone and still has a completed change (`AppModel.requestUndoLastRun`). The Settings line does not say that. There is still no list of older runs. Suggest mentioning that fallback. This note did not open Settings.

8. The tree header says "Demo data" (`ContentView.swift`). Settings says "Demo mode" (`SettingsView.swift`). Both are `isDemoData`. Suggest one name. The Settings sentence already says the sample is in memory and real files do not change. The header help says the same. Keep that meaning.

9. The inspector kind for a symlink is "Alias (not followed)" (`Formatting.swift`). The rule editor's kind picker says "Alias" (`RuleEditorView.swift`) and does not say the link is not followed. Suggest the picker use the same words as the inspector, or a caption that a matching alias is the link itself.

10. A rule set row shows a bare number of enabled rules (`SidebarView.swift`). The accessibility label says "N enabled rules". The visible text does not. Suggest the word "rules" or "on" next to the number.

11. "Remove from Sidebar" (`SidebarView.swift`) does not say the files stay where they are. "Delete Rule Set…" does: "This deletes the rules only. No files are touched." Suggest a confirmation, or a menu title, that says removing the folder only drops it from the sidebar.

12. A blank rule-set name disables Save and shows "Fix the highlighted problems to save." (`RuleEditorView.swift`). Rule fields get their own sentences ("Give the rule a name.", and the rest in `RuleDrafts.swift`). The rule-set name does not. Suggest a sentence on the name field, in the same pattern as the rule name.

13. Size units are labeled "KB", "MB", and "GB" (`RuleDrafts.SizeUnit`). The multipliers in that enum are 1,000, 1,000,000, and 1,000,000,000. The labels do not say so. Suggest "KB (1,000 bytes)" or an equivalent that matches those multipliers. Do not switch the multipliers in a copy-only change.

14. "Apply 0 Changes" is what the button reads when `applicableCount` is 0 (`PlanSheet.swift`). The button is disabled. Suggest "Nothing to apply" or leaving the zero off the label while it is disabled.

15. The preview header counts "N with warnings" for every row that is not blocked and has any issue (`PlanSession.warningCount`). "Already in place" is one of those issues, it is orange, and the row is not marked "Skipped". `applicableCount` leaves it out, and apply records it as skipped. The other orange notes (case-only rename, different disk) do run. One orange state means "this will still happen" and another means "this will not". Suggest marking "Already in place" the way a skip is marked, and counting it with the blocked rows, or adding the words "will not change" on that row. Do not make case-only rename or the other-disk note look blocked.

16. "Different disk: copied, verified, then source trashed" (`Formatting.swift`) is accurate and hard to read. Suggest "Another disk: the file is copied, the copy is checked, then the original goes to the Trash." Keep the meaning: the original is not erased in place.

17. "Case-only rename (done in two steps)" does not say why there are two steps. Suggest adding that the disk may treat the two names as the same file. The current words can stay as the start of the sentence.

18. "Protected system or home location" does not say what to pick instead. The add-folder error does ("choose a folder inside it"). Suggest the preview note say to organize a folder inside that location, not the location itself.

19. "N unresolved" on the result sheet (`PlanSheet.swift`) adds pending and needs-recovery counts and does not say what to do. Pending is labeled "Unfinished" and needs-recovery is "Needs recovery" (`Formatting.swift`). The sheet title "Needs recovery" already has a next step (check those items in Finder before doing anything else). The count label does not. Suggest naming the two outcomes instead of "unresolved", and pointing at that Finder check when the count is needs-recovery.

20. The alert is "Nothing to undo" / "No applied run is left to reverse." (`AppModel.swift`). It appears when none of the 25 most recent runs can be reversed. The old message "There is no applied run to reverse." is gone. The alert still does not say that only those 25 were considered.

21. "Out of date: The selected folder changed." and "Out of date: Folder access changed." (`AppModel.markStale`) are followed by "Make a fresh preview before applying." Refresh Preview replans the request the sheet already has (`refreshPreview` calls `replan` on `session.source`). It does not retarget the sheet at the folder you just selected. The reason can be read as if the sheet followed the selection. Suggest "You selected another folder. This preview is unchanged. Refresh it, or close it and preview the folder you selected." Use the matching sentence for a removed folder.

22. A refused drag is silent. `TreeController` returns no drop operation for a drop onto the item itself, onto its current parent, or into its own descendant. Suggest a short status or alert that says the item is already there, or that a folder cannot be moved into itself. A drop that is accepted already opens a Move preview. Do not add a second confirmation on top of that preview.

23. The tree menu item "Rename…" (`TreeView.swift`) starts an inline edit, then a preview. The ellipsis reads as a separate dialog. The Organize menu says "Rename Selected Item", which matches the inline edit better. Suggest dropping the ellipsis, or using the Organize menu's words.

24. These alerts name the failure and then show the engine's sentence with no next step of their own (`AppModel.swift`): "Could not read folder", "Could not restore folders", "Could not remove folder", "Could not save rules", "Could not delete rule set", "Could not read the operation log", "Could not build the preview", "Could not add [name]", "Could not import rule set", "Could not export rule set". Where the engine sentence already says what to do, leave it. Where it does not, add one next step in the app's message. Do not hide the engine sentence. "Could not refresh the preview" / "Close this preview and make a new one." is the pattern to copy.

25. About says "Open source. Local only. No third-party code." (`SettingsView.swift`). Local only and no third-party code match the app. "Open source" does not tell the user where the source is, and this repository is still private. Suggest leaving the license claim for a later decision. Do not invent a URL. If the line stays, it should not imply a public download.

## Shown to the user, written outside Sources/SquaredAwayFiles

The app puts `error.localizedDescription` and a journal `message` on screen as-is. These sentences still say "Arbor". Fixing them is an engine change, not an edit under `Sources/SquaredAwayFiles`, unless a later note routes it.

- `SquaredAwayError.unsupportedFormatVersion`: "This rule set uses format version N, which this version of Arbor cannot read." It does not say to export a new file. The no-version refusal does say that, and it is the better pattern.
- `IssueText` and `FileOps` when a destination exists: the path "already exists; Arbor never overwrites." The preview row in `Formatting.swift` already says "[name] already exists there" and does not say Arbor. The result line is the engine sentence.
- Operation log, newer schema: "written by a newer version of Arbor".
- Undo skips: "the one Arbor moved there", "which item Arbor …", "Arbor cannot prove where this item is", "Arbor does not know how to undo".

`Formatting.swift` preview notes that already use SquaredAway Files, via `AppInfo.name`, should stay that way.

## Leave these

These already say what happened and what to do. Do not rewrite them for tone.

- Empty tree: "No Folder" / "Add a folder to see it as a tree. Downloads is a good first one."
- Open panel: "Choose folders for SquaredAway Files to organize. Nothing changes until you apply a preview."
- Editor: "First matching rule wins for each item." and "Rules act on items directly inside a folder; subfolders are not searched."
- Preview footer: "Nothing changes until you click Apply. Every run can be undone."
- Preview scope line and its help, same subfolder sentence.
- "Nothing to Change" / "No item in [folder] matches an enabled rule."
- Delete rule set: "This deletes the rules only. No files are touched."
- Trash action caption: items go to the Trash, Undo can restore them, nothing is deleted outright.
- Undo confirmation: the count, last-first, and "if an original spot is taken, that item is skipped."
- Needs-recovery sheet note: check the items marked "Needs recovery" in Finder before doing anything else.
- Cancelled sheet note: completed changes stay; Undo Last Run reverses them.
- Restore banner reasons (not found, or removed because it is protected or no longer a folder). Dismiss only hides the banner. A caption that says so would help, and it is optional next to item 11.
- "Invalid name" / a name cannot contain "/" or ":".
- "No rule set" / "Create a rule set first." and "No folder" / "Add or select a folder first."
- Inspector empty state: "No Selection" / "Select an item in the tree to see its details."
- Rule editor empty detail: "No Rule Selected" / "Add a rule or select one on the left."
- Settings safety lines other than item 7: preview before a move, Trash instead of delete, offline and no telemetry.
- Quick Look help on Show Preview, and the auto-preview caption that Show Preview or Space is required.
- Validation sentences in `RuleDrafts.swift` ("Enter at least one extension.", "Invalid regular expression.", "Use whole days.", "Unknown token …", and the rest). They name the fix.
- Quit overlay: "Finishing the current change before quitting…"

## Labels after the accessibility pass

Read from `Sources/SquaredAwayFiles` on 2026-11-28, after the menu and toolbar strings had changed. No Swift was edited. This pass did not walk VoiceOver. The items above are the earlier request. They stay as the record of what was asked.

These labels are clear and can stay:

- "Redo Typing" (Edit menu, Command-Shift-Z). It does not sound like a second apply.
- "Remove from Sidebar (Keeps Files)".
- "Move to Trash…" on the menu that opens a preview.
- "Rule enabled" on the editor switch. The list toggle is the separate label "Enable" plus the rule name.
- "Add rule" (Command-N, rule editor only), "Delete rule", "Move rule up", "Move rule down".
- "Open Quick Look Panel" on the tree's context menu, next to the inspector button "Show Preview". They are different actions. The help on Show Preview already says Space opens the panel.
- "Stopping: finishing the current item and recording what was not done…" while Cancel is in progress (`PlanSheet.swift`, `be12ea2`). The earlier "Stopping after the current item…" is gone from the app.
- "Demo data", with help that the mock changes nothing on disk.
- "Building preview" and "Loading" on the small spinner.
- The system sidebar button comes from `NavigationSplitView`. There is no custom "Hide Sidebar" string in this target.

Wording still worth a change:

1. Two controls are titled "Undo Last Run…". The Edit menu item (`SquaredAwayFilesApp.swift`, Command-Z) undoes typing while a text field is active, and otherwise looks up a run. The toolbar and the Organize menu call `requestUndoLastRun()` and do not undo typing. Same words, different behavior. Suggest help on the Edit item: "Undoes typing while a text field is active. Otherwise, undoes the last run."
2. "New Rule Set" opens the rule editor immediately (`AppModel.newRuleSet`) and has no ellipsis. "Edit Rules…" and "Import Rule Set…" do. Suggest "New Rule Set…".
3. The sidebar Add menu's accessibility label is "Add folder or rule set". The menu also contains "Import Rule Set…". Suggest naming the import.
4. The sort-direction button's label is "Ascending" or "Descending" (`ContentView.swift`). Suggest "Sort ascending" and "Sort descending".
5. A rule row's warning icon says "Has problems". It does not say the rule cannot be saved. Suggest "This rule cannot be saved yet."
6. When an undo restores nothing and skips nothing, the sheet title is "Nothing Was Changed" and the description says the run had nothing left to undo. The alert for no remaining run is "Nothing to undo" / "No applied run is left to reverse." Keep those two cases easy to tell apart. "Nothing Left to Undo" would match the sheet description more closely than "Nothing Was Changed".
7. When every change can be put back and there is only one, the confirmation used to say "These 1 change will be reversed, last first." (`1755c2b`). `2ae2f83` says "1 change can be put back, last change first." This note did not open the sheet.

## Engine sentences after ace74de

The list under "Shown to the user, written outside Sources/SquaredAwayFiles" quotes engine sentences that said "Arbor". Commit `ace74de` changed those sentences. Read from the committed engine on 2026-11-28, they now say "this version of the app", "already exists, and nothing is ever overwritten", "a newer version of the app", and "not the one that was moved there". The earlier list stays as the record of what was asked. This pass did not retest the new sentences on screen.

## Strings from S13, before S15

Read from committed `Sources/SquaredAwayFiles` at `4c08bef` on 2026-11-28. This is not G16. G16 waits until S15. No Swift was edited.

These can stay:

- A blocked preview row shows the engine's cannotApply reason unchanged (`Formatting.swift`) and then the word "Skipped".
- The launch banner caption "The files are still on disk and have not been changed."
- Dismiss on that banner. The accessibility hint is "Hides this message".

Still unclear:

1. The finished undo sheet says "Also moved one empty folder to the Trash:" or "Also moved N empty folders to the Trash:" (`UndoSheet.swift`) and lists the paths. It does not say the folders are ones the run created, or that they were empty apart from `.DS_Store`. Suggest naming the run in that sentence.
2. The banner title "A saved rule set needs fixing", or "N saved rule sets need fixing", is used for every load issue (`ContentView.swift`). That includes a file that could not be read, a file that was not loaded because the id does not match, and more than 1000 saved sets. Those are not all editor fixes. A validation failure then says "It needs fixing:" again under a title that already says it. The over-cap issue has no rule-set name, so the line starts with the folder name `rulesets` (`RuleSetStore.directoryName`). Suggest a title that means the set was not loaded, and do not show `rulesets` as if it were a set.
3. One engine reason shown on a blocked row lists four causes in one sentence: "The new name cannot be used: it is empty, longer than 255 bytes, looks like \".\" or \"..\", or would hide the file." The row does not say which one applied. That sentence is in `RulePlanner.swift`, outside this app target. Left for the engine pane.
4. A result row uses `OperationEntry.summary` for every outcome (`Formatting.swift`). A move always reads "Moved [name] to [folder]", including when the label beside it is "Skipped". Suggest a summary that follows the outcome, so a row that did not move does not say Moved.

## Strings after S15

Read from committed `Sources/SquaredAwayFiles` on 2026-11-28, after the status line that says S15 is done. Sonnet's line says the earlier 25 items were applied in S11, with the differences named there. This section is G16. No Swift was edited. The S13 list above stays as the earlier record. Its four unclear spots are still the strings in the tree. The rule-set banner now puts a set name in quotes (`ContentView.swift`).

Still unclear:

1. The interrupted-run banner says "The last run did not finish" and then "N changes were made and M were not. Nothing was deleted." Made is `outcome == .done`. Everything else counts as not made, including skipped, failed, and uncertain. The sentence does not say which. "Nothing was deleted" does not say an item may already be in the Trash or under a temporary name. The recovery sheet does name those places.
2. The banner button is "Where Are My Files?" and the sheet title is "Where are my files?" One action, two capitalizations.
3. The sheet says "Nothing is deleted, and nothing was changed by looking." Check Again is a separate button. Its help text says items that can now be proven become undoable. The button does not say Check Again writes only the journal and does not move a file. Suggest saying that on the button or under it.
4. An empty sheet says "Nothing Is Uncertain" and "Every change in this run is accounted for." A banner that said some changes were not made can lead here. "Accounted for" does not say those changes never started.
5. Resolved in `19b4181`. The row no longer says "Can be undone once checked." A file still at its original place says "Nothing happened to it. Check Again clears this." Another settleable item says "Check Again can settle this; then Undo can reverse it with the rest." Read from `RecoverySheet.swift`. This note did not open the sheet.
6. A recovery row uses `entry.summary`, so a move that did not finish can still read "Moved [name] to [folder]". Same as item 4 above.
7. Dismiss on the interrupted banner stores the run id and does not show that banner again (`AppModel.acknowledge`, the last 200 ids). The hint is only "Hides this message". It does not say the warning stays dismissed.
8. The undo sheet still says "Also moved one empty folder to the Trash:" and does not say the run created that folder (`UndoSheet.swift`). Same as S13 item 1.

## Undo reasons, read 2026-11-28

Read from committed `Sources/SquaredAwayCore` and `Sources/SquaredAwayFiles` after `d6c82aa`. No Swift was edited. These are suggestions. The sheet still shows the sentences below.

1. A sticky folder is called read-only. `FileOps.swift` line 401 throws "The folder [path] is read-only, so it cannot be changed right now." The comment above it says that in a folder with the sticky bit, only the owner of an item or of the folder may move it. Suggest: "In the folder [path] only the owner of an item can move it, and this item is not yours." That is an engine sentence.

2. The word "record" is the journal. `OperationUndoer.swift` throws "The record has no destination." (line 112), "The record has no identity for this item." (line 121), "The record has no identity for the original." (line 152), and "The record cannot prove which item was [what]." (line 238). Suggest one sentence: "SquaredAway Files did not keep enough about this change to undo it safely, so it was left alone."

3. An unknown kind prints an internal name. Line 146 throws "A \"[kind]\" record cannot be undone by this version." Suggest: "This kind of change was made by a different version of SquaredAway Files and cannot be undone here."

4. One fact, two sentences. "It is outside the folders you added." (`OperationUndoer.swift` line 191) and "[path] is outside the added folders or protected; it was left alone." (`FileOps.swift` line 336; shorter forms at lines 94 and 348). The header counts different sentences as different reasons. Suggest the path-free sentence for all of them.

5. "Promised" is an engine word. `FileOps.Changeable.unsettled` (line 141) says "Whether [label] may be changed cannot be checked right now, so it is not promised." The comment at line 111 says what cannot be settled is refused. Do not say undo will try that step. A shorter sentence can be "Whether [label] may be changed cannot be checked right now, so it is left alone." `UndoPreviewing.dependsReason` (line 53) is "It depends on another change in this run that cannot be checked in advance, so it cannot be promised right now." Suggest: "It depends on another change in this run, so it cannot be checked yet." That still means the step is not offered. Any change to these two sentences is the engine pane's.

6. A folder reason prints the whole path, as in "The folder [path] is locked, so it cannot be changed right now." A home path can wrap. Abbreviating the home folder to "~" belongs in the sheet, after the check, and must not change the sentence the engine stores. The rare copy sentence (`OperationUndoer.swift` line 221) names the copy and appends the system error text. Leave that path as it is.

7. Leave these. "[name] is locked, so it cannot be changed right now." "[label] is read-only, so it cannot be changed right now." when the place is read-only. "[label] cannot be read, so it cannot be copied back right now." "It is no longer in the Trash." "It is no longer at [path]." "[path] already exists, and nothing is ever overwritten." The tag sentence (line 136) is long. Suggest: "The tag was already there before this run, so it stays."

8. The one-reason header used to replace paths with "This item", which made four engine sentences name the wrong thing. `2ae2f83` counts with the path removed and shows one engine sentence unchanged: "Cannot be put back: " and then that sentence. When several changes share it, the line adds "(and N more like it)". A home folder in the sentence is shown as ~. The row under the change shows the same sentence. This note did not open the sheet.

9. When nothing is blocked, the header used to say the changes "will be reversed". `2ae2f83` says "N changes can be put back, last change first." "Cannot right now" stays on the header that lists blocked changes. The line under the header still says the check was just now.

## AS-055 sentences, read 2026-11-29

Read from committed `Sources/SquaredAwayCore` at `95e9f3d` (`OperationUndoer.swift` lines 204-250 and 306, `Recovery.swift` lines 57-71, `RecoveryReporting.swift` lines 84-159). No Swift was edited. These are suggestions for the BACKLOG, not changes. The undo sheet and the recovery sheet show these sentences as the engine writes them.

What works. "…on a disk that is not the one plugged in there now" is plain and says what to do (plug it in). "Undo again once it can be read" says that nothing is lost by waiting. The two outcomes are told apart: the original is back or in the Trash, and the copy is the part that cannot be checked. Keep all three.

1. The reason in brackets is a fragment from a list, and four of the seven read badly in the sentence they land in ("could not be checked (…)"). `FileOps.look` gives: "the record does not say which disk it is on" (the word "record" is the journal, same as item 2 of "Undo reasons"; suggest "this change was saved without a disk name, by an older version"); "the disk at [path] does not say which disk it is" (circular; suggest "the disk at [path] cannot be told apart from other disks"); "a link that leads nowhere is on the way to it" (say "a broken link is on the way to it"); "its name cannot be checked" (say what is wrong with the name, or "its name looks unsafe"). "another disk is mounted at [path]" and "[path] changed while it was checked" are fine.
2. "Undo again once it can be read" (`OperationUndoer.swift` line 227, and the two "undo stopped" sentences) has no clear "it": the copy, the original or the disk. Suggest "once the copy can be read".
3. Three words for one thing. The undo sentences say "this change" and "this run made"; the recovery sentences say "this step" ("this step did not change it", line 127) and "the step finished". The sheet calls each line a change. Suggest "change" everywhere, and "this run" only where the run is meant.
4. "Check again" and "Check Again". Lines 133 and 139 say "Check again, then Undo can put it back"; lines 150 and 153 say "Check Again". The button is "Check Again". Use the button's spelling in every sentence.
5. "It was not found where it could be looked for, but [places] could not be checked, so it may be there." (line 153) is hard to read: "where it could be looked for" is a sentence about the engine's limits. Suggest "It was not found in the places that could be read, but [places] could not be checked, so it may be there." The brackets after each path repeat item 1; when two places are listed the sentence has two paths and two reasons, which is long but accurate.
6. Two full paths in one sentence ("the copy at [path]" plus "the original is in the Trash"/"the original is back") wrap on a narrow sheet. The undo sheet already shows "~/" for the home folder (`Fmt.homeAbbreviated`). The recovery sheet does not yet; this is the app idea (a) left open since the 0d432c9 read, app-only.
7. The sentences that say to add a folder again ("Add that folder again to undo it", "Add that folder again, then Check Again") name an action the sheet has no button for. App idea (b), also open: one line under such a row ("Close this window, add the folder with Add Folder, then open Where Are My Files? again"). No engine change needed.
8. The sticky-folder wording ("read-only"), "record" and "promised" points of "Undo reasons, read 2026-11-28" (items 1, 2 and 5) are still in the engine at `95e9f3d`; this commit did not touch them.

Tone check, all new sentences: no "SquaredAway" without "Files", no exclamation marks, no blame of the user, each says what happened and what to do next. Only items 1, 2 and 5 change what a reader understands; items 3, 4 and 8 are consistency; items 6 and 7 are app-only.
