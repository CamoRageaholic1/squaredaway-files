# Screenshots

What SquaredAway Files looks like, for anyone who cannot run it right now. Every image is the **real app window** (a DEBUG
build, dark appearance) on a **throwaway demo folder** called `Downloads` made under `/tmp/SquaredAwayDemo`, with generic
file names. No real folder, file, user name or machine path appears in any of them.

## How they were made (and what that means)

The Mac they were made on had no screen-recording permission, so the app rendered its own windows to PNG
(`Sources/SquaredAwayFiles/Debug/DemoDriver.swift`, compiled into DEBUG builds only: the release build contains none of it).
Two consequences:

- Window chrome is not captured: no title bar, traffic lights or window shadow.
- The translucent sidebar cannot be drawn offscreen, so in the two shots with the main window the real sidebar view is
  rendered separately and placed in its column. The rows are the app's own; the frosted-glass look is not reproduced.
- Quick Look previews are not rendered (the inspector shows its "Show Preview" button instead, which is the default).

To regenerate them: `./scripts/bundle.sh --debug`, then run the app with the `SQUAREDAWAY_DEMO` steps described at the top of
`DemoDriver.swift` (for example `demotree Downloads; wait 3; snap 01-tree-and-inspector main`).

## The images

| File | What it shows |
|---|---|
| `01-tree-and-inspector.png` | The three panes. Sidebar: the folder and the rule set ("5 on" = five enabled rules). Middle: the folder as a tree, sizes streamed in, `Photos` expanded, sorted by name. Right: the inspector for the selected file (kind, size, modified, tags, and a "Show Preview" button: files are only rendered when asked). |
| `02-rule-editor.png` | Editing the rule set "Tidy Downloads": the rule list on the left (first matching rule wins), one rule on the right with its condition and its action, and the reminder that rules act on items directly inside a folder, not in subfolders. |
| `03-preview-blocked-and-warning.png` | The dry run before anything changes: "7 will change, 1 with warnings, 1 blocked, will be skipped". The amber row is a case-only rename (done in two steps); the red, struck-through row is a move that would overwrite an existing `Report.pdf`, so it is skipped and never replaces anything. Nothing happens until Apply. |
| `04-result.png` | The result after Apply: seven changes done, one skipped (the blocked one, with its reason), none failed, and "Undo This Run…". |
| `05-undo-confirmation.png` | Undo asks first and lists exactly what it will reverse, last change first. |
| `06-undo-result.png` | After undoing: how many were restored and what could not be. |
| `07-settings-about.png` | The About tab: name, version, and the CamoZeroDay maker's mark on its dark plate. |
| `08-restore-issue-banner.png` | Launching when a saved folder is gone: a dismissible banner names it and says why, instead of silently dropping it. |
| `09-interrupted-run-banner.png` | Launching after the app was killed in the middle of a run (a 4,000-file rename was stopped by a hard kill: 270 renamed, 3,730 not). The banner says exactly that and offers "Where Are My Files?" and "Undo the Finished Part…". |
| `10-where-are-my-files.png` | The recovery sheet for that run: for anything the engine cannot prove it says where each item is. Here every change is accounted for, so nothing is uncertain. |
| `11-first-run.png` | What a new user sees: one clear action ("Choose Folder…"), a shortcut to Downloads, what will and will not happen (a preview first, nothing deleted, everything undoable), and a note that macOS may ask permission the first time. |
| `12-no-rules-hint.png` | After the first folder is added and before any rule set exists: the tree, and a line saying what to do next ("New Rule Set…"). |
| `13-cannot-open-folder.png` | A folder macOS will not let the app open (made here with a folder that has no permissions): the pane says why in plain words, shows the system's own sentence, and offers Open Privacy Settings, Try Again, and Remove from Sidebar. |

