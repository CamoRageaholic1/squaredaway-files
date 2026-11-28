# Keyboard

These shortcuts are in the app. A move, a rename, and Trash still go through a preview. Nothing is written until you apply.

| Shortcut | Action |
|---|---|
| Arrow keys | Move through the tree, and expand or collapse the selected folder. |
| Space | Open or close Quick Look for the selected item. An iCloud file that is not downloaded is not previewed, and neither is a symlink. |
| Return | Rename the selected item in place. Enter does the same. The new name is not written until you apply the preview. Escape cancels the edit. The app refuses a name that contains `/` or `:`. That check looks for the `/` character, so a combining character can hide a slash from it. The engine's own check is on the `/` byte. The security review marks that engine check fixed and retested, and it has not verified the app check. See [RULES.md](RULES.md). |
| Command-Delete | Move the selected item to the Trash, after a preview. While a text field is active, this key deletes back to the start of the line instead. |
| Command-Z | Edit menu "Undo Last Run…". SquaredAway Files asks first. The sheet says "Checking what can be put back…", then "Checked just now. Undo checks each one again as it goes.", then lists the changes. An unblocked row is a check at one moment, not a guarantee. While a text field is active, the same menu item is ordinary text undo. |

Undo skips an item whose original place is now occupied. It does not overwrite.

## Also in the menus

| Shortcut | Action |
|---|---|
| Command-O | Add a folder. The menu item is "Add Folder…". |
| Command-R | "Preview Rules" on the selected folder. The toolbar button for the same action is "Preview". |
| Command-Shift-E | "Edit Rules…". |
| Command-N | In the rule editor, add a rule. It does not create a rule set. |
| Command-Option-Up Arrow | In the rule editor, move the selected rule up. |
| Command-Option-Down Arrow | In the rule editor, move the selected rule down. |
| Command-Shift-Z | Edit menu "Redo Typing". It does not re-apply a run. |

Double-click a folder to expand or collapse it. Double-click a file to open Quick Look.

Type the start of a name to jump to that row.
