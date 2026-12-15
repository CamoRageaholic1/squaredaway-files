# Accessibility pass: VoiceOver labels per view, and the gaps

Status: DRAFT, read from the source on 2026-12-15 (BACKLOG S11 and POOL item; G12: grok reviews the wording). Written by sonnet from `Sources/SquaredAwayFiles/**` at `release-gate-green-7`. **Not checked with VoiceOver**: v1 is frozen and no app launch was made for this pass, so every line below is what the code asks for, not what was heard. Code changes wait for the chief's post-trial route.

How to read it: each view lists what VoiceOver should announce for each control or element, where that text comes from, and a mark.

- **OK**: labelled, and the label says what the control does.
- **GAP**: missing, misleading or incomplete. Each gap has an ID (A11Y-n), a weight (Medium or Low) and the smallest fix. The full list is at the end.
- **CHECK**: probably fine, but only a VoiceOver run can tell (system controls, AppKit cells).

Nothing in this pass is High: every action has a labelled path, and no state is shown by colour alone.

## 1. Main window (`Views/ContentView.swift`)

### Toolbar
| Element | VoiceOver hears | Source | Mark |
|---|---|---|---|
| Add Folder… | "Add Folder…, button" + help "Add a folder to organize" | `Label` title, `.help` | OK |
| Rule set menu | "Rule Set, <current set or 'No rule set loaded'>, menu button" | `.accessibilityLabel("Rule Set")`, `.accessibilityValue` | OK |
| Edit Rules… | "Edit Rules…, button" | `Label` title | OK |
| Preview | "Preview, button"; when dim, the reason ("Add a folder first", "Import or choose a rule set first") is only in the help text | `Label`, `.help(previewDisabledReason)` | GAP A11Y-1 |
| Undo Last Run… | "Undo Last Run…, button" + help | `Label`, `.help` | OK |

### Tree header (above the tree)
| Element | VoiceOver hears | Source | Mark |
|---|---|---|---|
| Folder icon | hidden | `.accessibilityHidden(true)` | OK |
| Folder path | "~/Downloads" (middle-truncated on screen; full text read) | `Text` | OK |
| Spinner | "Loading" or "Building preview" | `.accessibilityLabel` | OK |
| Demo data badge | "Demo data" (DEBUG builds only) | `Label` | OK |
| Sort picker | "Sort, <Name / Size / Date>, pop-up button" | `Picker("Sort")` | OK |
| Sort direction | "Ascending, button" or "Descending, button": the current state as the name, not what pressing it does | `.accessibilityLabel(sortAscending ? …)` | GAP A11Y-2 |

### Banners (shown above the tree)
| Banner | VoiceOver hears | Mark |
|---|---|---|
| Saved folder not restored | headline + each "path: reason"; "Dismiss, button, Hides this message" | OK, but GAP A11Y-3 (not announced when it appears) and A11Y-4 (three banners can each have a "Dismiss" with the same name) |
| Last run did not finish | headline + counts sentence; "Where Are My Files?", "Undo the Finished Part…", "Dismiss" | OK; A11Y-3, A11Y-4 |
| Saved rule set needs fixing | headline + each "name: reason" + "The files are still on disk…"; "Dismiss" | OK; A11Y-3, A11Y-4 |
| No rule set yet | sentence + "New Rule Set…, button" | OK |
| Rules saved | message + "Preview, button" + "Hide this message, button" (the X) | OK |

### Other states
| State | VoiceOver hears | Mark |
|---|---|---|
| First run | "Choose a folder to tidy", the two explanation lines, "Choose Folder…" (default button), "Start with Downloads…" (link, with help), the permission note | OK |
| Folder cannot be opened | "Can't open "<name>"", the reason, the raw message, then "Open Privacy Settings" (when it looks like permission), "Try Again", "Remove from Sidebar" | OK (system `ContentUnavailableView`, CHECK) |
| Empty folder | "This Folder Is Empty", "There is nothing here to organize yet." | OK |
| Quitting overlay | "Finishing the current change before quitting…" (one element) | OK; GAP A11Y-3 (not announced) |

## 2. Sidebar (`Views/SidebarView.swift`)
| Element | VoiceOver hears | Source | Mark |
|---|---|---|---|
| Section headers | "Folders", "Rule Sets" | `Section` | OK |
| Folder row | "Folder Downloads" (+ selected state from the list); full path only in help | `.accessibilityLabel("Folder \(name)")` | OK |
| Folder row menu | "Remove from Sidebar (Keeps Files)" via VO-Shift-M | `.contextMenu` | CHECK |
| Empty folders: Add Folder… | "Add Folder…, link" | `Button` `.link` | OK |
| Empty rule sets | the `Words.ruleSet` sentence + "New Rule Set…, link" | | OK |
| Rule set row | "Rule set Tidy Downloads, active". The rule count shown on screen ("3 rules on") and "Used by Preview" are dropped, because the label replaces the children | `.accessibilityLabel` | GAP A11Y-5 |
| Rule set row: double-click to edit | gesture only; the same action is in the row menu, the More menu, the toolbar and Organize > Edit Rules (⇧⌘E) | `TapGesture(count: 2)` | OK (alternatives exist) |
| Add (+) menu | "Add folder or rule set, menu button" | `.accessibilityLabel` | OK |
| More (…) menu | "More actions, menu button" + help | `.accessibilityLabel` | OK |
| Remove folder dialog | system dialog: title names the folder, message gives the run count | `confirmationDialog` | OK |
| Delete rule set dialog | system dialog: "Delete "<name>"?", "This deletes the rules only. No files are touched." | `confirmationDialog` | OK |

## 3. File tree (`Tree/TreeView.swift`, `Tree/TreeController.swift`, AppKit `NSOutlineView`)
| Element | VoiceOver hears | Source | Mark |
|---|---|---|---|
| The outline | "File tree, outline" + help "Arrow keys expand and collapse. Space opens Quick Look. Return renames. Command-Delete moves to the Trash after a preview." | `setAccessibilityLabel`, `setAccessibilityHelp` | OK |
| Column headers | "Name", "Size", "Items", "Modified"; the sortable ones say so | `NSTableColumn.title` | CHECK |
| Name cell | "<name>, <kind>[, <size>][, in iCloud, not downloaded][, planned: <verb, destination, issue> or blocked: <…>]" | `NameCellView.configure` | OK. Folders get no size or item count in this label (A11Y-6) |
| Disclosure triangle, expanded state | from `NSOutlineView` | AppKit | CHECK |
| iCloud badge | "iCloud, not downloaded" (image description); also inside the name label | `accessibilityDescription` | OK |
| Plan highlight icon | "Planned change" or "Blocked"; also inside the name label, and shown by icon as well as colour | `accessibilityDescription` | OK |
| Size cell | "1.2 MB", or "1.2 MB…" while a folder is still being counted, or "--" for an alias | `TextCellView.set` | GAP A11Y-7 ("--" is read as "dash dash"; the "…" that means "still counting" is not said) |
| Items cell | a number, "--" when not counted, empty for files | | GAP A11Y-7 |
| Modified cell | the formatted date | | OK |
| Inline rename (Return) | the cell's text field becomes editable; VoiceOver reads the name as an editable text field. Nothing says the new name only takes effect after a preview | `beginRename` | GAP A11Y-8 (Low) |
| Space with nothing to preview (alias, iCloud placeholder) | a system beep only, no spoken reason | `NSSound.beep()` | GAP A11Y-9 |
| Row menu | "Open Quick Look Panel", "Rename", "Show in Finder", "Move to Trash…" | `menuNeedsUpdate` | OK |
| Drag a row onto a folder (manual move) | mouse only; no menu command or key moves an item into another folder | drag and drop | GAP A11Y-10 |
| Expand animation | skipped when Reduce Motion is on | `accessibilityDisplayShouldReduceMotion` | OK |

## 4. Inspector (`Views/InspectorView.swift`)
| Element | VoiceOver hears | Source | Mark |
|---|---|---|---|
| Nothing selected | "No Selection", "Select an item in the tree to see its details." | `ContentUnavailableView` | OK |
| Icon (cannot preview) | "<Kind> icon" | `.accessibilityLabel` | OK |
| Quick Look button | "Show preview of <name>, button" + help | `.accessibilityLabel` | OK |
| Quick Look preview | "Preview of <name>"; the rendered content is whatever `QLPreviewView` exposes | `.accessibilityLabel` | CHECK |
| Item name | the name, selectable text | `Text` | OK |
| Planned change box | one element: "<verb> (<rule>)", destination, each issue | `.combine` | OK, but the issue's weight (blocking or warning) is said only by colour and symbol (A11Y-11) |
| Details grid (Kind, Size, Contains, Modified, Where, iCloud) | each label and each value is its own element: "Kind", then "PDF document", then "Size", … | `GridRow` | GAP A11Y-12 |
| Tags | "Tags: Work, Review" or "Tags", "No tags" | `.accessibilityLabel` | OK |

## 5. Preview and apply sheet (`Views/PlanSheet.swift`)
| Element | VoiceOver hears | Source | Mark |
|---|---|---|---|
| Title | "Preview: <title>" | `Text` | OK |
| Summary line | one element: "in <folder>, N will change, N already in place…, N with warnings, N blocked, will be skipped" | `.combine` | OK |
| Scope note | "Rules act on items directly inside <folder>. Subfolders are not searched." | `Text` | OK |
| Out of date row | "Out of date: <reason>", "Refresh Preview, button" | `.contain` | OK |
| Group header | "<rule name> (N)" | `Section` | OK |
| Plan row | one element: "<verb> <source> <destination> <each issue> [Skipped]". The arrow before the destination is hidden, so the row reads "Move a.pdf PDFs/a.pdf" with no "to"; the issue's weight is colour and symbol only | `.combine` | GAP A11Y-11, A11Y-13 |
| Nothing to change | "Nothing to Change" + the message; "Edit Rules…", "Close" | | OK |
| Footer | "Nothing changes until you click Apply. …"; "Cancel"; "Apply N Changes" (default) | | OK. When Apply is dim, no reason is given to VoiceOver (A11Y-1) |
| Applying | "Applying…"; progress "Applying changes, 12 of 40"; the current item; "Cancel"; "Stopping…" when cancelling | `.accessibilityLabel`, `.accessibilityValue` | OK, but the end of the run is not announced (A11Y-3) |
| Result | title ("Applied", "Cancelled", "Needs recovery", "Apply failed"); counts as one element; each entry "<outcome> <summary> <message>"; "Where Are My Files?", "Undo This Run…", "Done" | `.combine` | OK (outcome is a word, not only a colour) |

## 6. Undo sheet (`Views/UndoSheet.swift`)
| Element | VoiceOver hears | Mark |
|---|---|---|
| Checking | "Checking" (spinner), "Checking what can be put back…", "Cancel" | OK |
| Confirm title and text | "Undo "<set>"?", the counts sentence, the blocked reason, "Checked just now…", the cancelled or needs-recovery note | OK |
| Each entry | custom label: "<undo summary>" or "<undo summary>. Cannot be put back: <reason>" | OK (the best-labelled list in the app) |
| Buttons | "Cancel", "Undo N changes" (dim when nothing can be put back) | OK |
| Working | "Undoing" (spinner), "Restoring…" | OK; A11Y-3 |
| Finished | "Undo finished"; counts as one element; the empty-folders-to-Trash list as one element; each skipped entry; "Done" | OK |
| Failed | "Undo failed", the message, "Close" | OK |

## 7. Where are my files? (`Views/RecoverySheet.swift`)
| Element | VoiceOver hears | Mark |
|---|---|---|
| Header | "Where are my files?" + the sentence | OK |
| Loading | "Looking for your files" (spinner), "Looking…" | OK |
| Each item | one element: summary, explanation, each place ("Still where it was: …", "In the Trash: …", …), and the hint line when there is one | OK |
| Footer | "Check Again" (+ help), "Undo the Finished Part…" (+ help), "Done" | OK |

## 8. Rule editor (`Views/RuleEditorView.swift`)
| Element | VoiceOver hears | Source | Mark |
|---|---|---|---|
| Rule set name | "Rule set name, text field" | `.accessibilityLabel` | OK |
| Rule list row: on/off switch | "Enable <rule name>, checkbox". For a new rule with no name yet it says "Enable" with nothing after it, while the screen shows "Untitled" | `.accessibilityLabel("Enable \(rule.name)")` | GAP A11Y-14 |
| Rule list row: name and action | "<name or Untitled>", "<action>" | `Text` | OK |
| Rule list row: problem icon | "Has problems" | `.accessibilityLabel` | OK |
| + / − / up / down | "Add rule" (⌘N), "Delete rule", "Move rule up" (⌥⌘↑), "Move rule down" (⌥⌘↓) | `.accessibilityLabel` | OK |
| Rule name | "Name, text field" | `TextField("Name")` | OK |
| Enabled | "Rule enabled, checkbox" | `.accessibilityLabel` | OK |
| Match | "Match, All conditions / Any condition" (segmented) | `Picker("Match")` | CHECK |
| Condition type | "Condition type, <kind>, pop-up button" | `.accessibilityLabel` | OK |
| Condition value | the kind's name ("Name contains", …), "Size amount", "Size unit", "Number of days", "Kind" | `.accessibilityLabel` | OK. "days ago" / "days" after the number is a separate element (Low, part of A11Y-15) |
| Remove condition | "Remove condition, button": does not say which one | `.accessibilityLabel` | GAP A11Y-15 (Low) |
| Add Condition | "Add Condition, button" | `Label` | OK |
| Action | "Action, <kind>, pop-up button" | `Picker("Action")` | OK |
| Destination | "Destination folder, text field"; "Choose…" (+ help); then the "goes to" line | | OK |
| Template / Tag | "Name template, text field", "Tag, text field" | | OK |
| Token buttons | "Insert token {year}, button" + hint with the token's meaning | `.accessibilityLabel`, `.accessibilityHint` | OK |
| Validation messages | "<message>" with a warning symbol, placed under the field, but not tied to the field and not announced when it appears or changes | `ValidationText` | GAP A11Y-16 |
| Footer | "Fix the highlighted problems to save." ("highlighted" is visual only); "Cancel", "Save" (dim while invalid) | | GAP A11Y-17 (Low) |
| Discard dialog | system dialog: "Discard your changes to this rule set?", "Keep Editing", "Discard" | | OK |

## 9. Settings (`Views/SettingsView.swift`)
| Element | VoiceOver hears | Mark |
|---|---|---|
| Tabs | "General", "About" | OK |
| Sort the tree by | picker with its own text as label | OK |
| Folder sizes / Quick Look toggles | their own sentences as labels; the note under the second | OK |
| Folder access | the two sentences; "Files and Folders…", "Full Disk Access…" | OK |
| Safety | four labelled lines | OK |
| About | app name, "Version 0.1.0 (n)", tagline, "Local only. No third-party code."; "Attribution…, link, Shows the attribution text"; the maker's mark as one image with `AppInfo.makersMarkLabel` | OK |
| Attribution sheet | the text (selectable), "Done" | OK; the sheet is a fixed 460 × 300 (A11Y-18) |

## 10. Menus (`SquaredAwayFilesApp.swift`)
Every main action has a menu command, so it is reachable without the mouse and VoiceOver reads its title: Undo Last Run… (⌘Z), Redo Typing (⇧⌘Z), Add Folder… (⌘O), New Rule Set, Import Rule Set…, Organize > Preview Rules (⌘R), Edit Rules… (⇧⌘E), Rename Selected Item, Move to Trash… (⌘⌫), Undo Last Run…. The quit alerts ("Keep Running", "Stop and Quit", "Wait and Quit") are standard `NSAlert` buttons. OK.

Full keyboard path (S11), read from the code: add a folder (⌘O), choose a rule set (toolbar menu, or click in the sidebar), edit rules (⇧⌘E; every field and button above is a focusable control), preview (⌘R), apply (Return on the default button), undo (⌘Z, then Return). The one action with no keyboard path is moving an item by dragging it in the tree (A11Y-10).

## 11. App-wide
- **Colour.** Every status colour (red blocked, orange warning, green done) comes with a word or a symbol, so nothing depends on colour alone. But orange text is used for small text (caption-size `ValidationText`, warning labels in the preview and undo sheets, the demo badge) and orange on a light window background is well under 4.5:1 contrast. GAP A11Y-19.
- **Text size.** The tree uses a fixed 24-point row and the system font size, so it ignores the larger text setting where macOS offers one. SwiftUI text elsewhere uses text styles (`.callout`, `.caption`, `.title2`), which follow it. Sheets have minimum sizes, and the Settings window (520 wide) and the attribution sheet (460 × 300) are fixed. GAP A11Y-18 (Low).
- **Reduce Motion.** The only custom animation (tree expand on double-click) honours it. Sheets and menus are system animations. OK.
- **Announcements.** The app posts no VoiceOver announcements of its own. Things that appear without the user moving to them (launch banners, "Applying" ending, "Undo finished", the quitting overlay) are found only when the user goes there. A11Y-3.

## Gap list
| ID | Weight | Where | Gap | Smallest fix (app only, after the trial) |
|---|---|---|---|---|
| A11Y-1 | Medium | Toolbar Preview; PlanSheet Apply | A dim button does not say why to VoiceOver (Preview has it as help text only; Apply has none). | `.accessibilityHint(previewDisabledReason)` on Preview; a hint on Apply naming why it is off (out of date, nothing to apply, busy). |
| A11Y-2 | Low | Tree header | The sort-direction button is named by its state ("Ascending"), not its action. | Label "Sort direction", value "Ascending" or "Descending". |
| A11Y-3 | Medium | Banners, apply end, undo end, quitting | Nothing is announced when it appears. | `AccessibilityNotification.Announcement` when a banner first shows, when a run or an undo finishes, and when quitting waits. |
| A11Y-4 | Low | Banners | Up to three "Dismiss" buttons with the same name. | Labels such as "Dismiss restore message", "Dismiss unfinished run message", "Dismiss rule set message". |
| A11Y-5 | Low | Sidebar rule set row | The rule count and "Used by Preview" are on screen but not in the label. | Add them to the label: "Rule set Tidy Downloads, used by Preview, 3 rules on". |
| A11Y-6 | Low | Tree name cell | A folder's label has no size or item count (they are in other columns, which VoiceOver may or may not read in row mode). | Add "N items" (and the size once counted) to a folder's label. |
| A11Y-7 | Low | Tree Size and Items cells | "--" is read as "dash dash"; the "…" meaning "still counting" is not said. | Accessibility labels "not counted", "alias, no size", "<size>, still counting". |
| A11Y-8 | Low | Tree inline rename | Nothing says the name changes only after a preview. | Help on the field: "Press Return to see a preview of the rename. Escape cancels." |
| A11Y-9 | Medium | Tree, Space | No spoken reason when an item cannot be previewed (only a beep). | An announcement: "iCloud items and aliases are not previewed". |
| A11Y-10 | Medium | Tree, manual move | Moving an item into another folder is drag only. | A "Move To…" row menu and Organize command that opens a folder chooser and builds the same one-item plan and preview. A feature, so it needs the chief's route. |
| A11Y-11 | Medium | PlanSheet rows, Inspector planned box | Blocking and warning issues differ only by colour and symbol for VoiceOver. | Prefix each issue's spoken text with "Blocked:" or "Warning:". |
| A11Y-12 | Medium | Inspector details grid | Each label and value is a separate stop. | `.accessibilityElement(children: .combine)` on each `GridRow`, so it reads "Kind, PDF document". |
| A11Y-13 | Low | PlanSheet rows | The hidden arrow leaves "Move a.pdf PDFs/a.pdf" with no "to". | A row label: "<verb> <source> to <destination>". |
| A11Y-14 | Low | Rule list switch | "Enable" with no name for an unnamed rule. | Use "Untitled" as on screen: "Enable Untitled". |
| A11Y-15 | Low | Condition row | "Remove condition" does not say which; "days ago" is a separate element. | "Remove condition <kind> <value>"; put the unit in the field's label ("Number of days ago"). |
| A11Y-16 | Medium | Rule editor validation | Messages are not tied to their field and not announced. | Add the message as the field's accessibility hint (or value) and announce it when it first appears. |
| A11Y-17 | Low | Rule editor footer | "Fix the highlighted problems" relies on sight. | "Fix the problems marked with a warning to save: N rules." |
| A11Y-18 | Low | Tree rows, Settings, Attribution | Fixed sizes ignore larger text. | Tree row height from the font; let the two fixed windows grow. |
| A11Y-19 | Medium | Orange small text, app-wide | Orange caption text is below 4.5:1 contrast on a light background. | Keep the orange symbol, draw the text in the primary or secondary colour. |

Totals: 19 gaps, 0 High, 8 Medium, 11 Low. Most are one-line modifiers in `Sources/SquaredAwayFiles/Views/**`; A11Y-10 is a small feature. All wait for the chief's post-trial route, and a VoiceOver run on the trial build should confirm each CHECK line above.
