# Glossary

These are the words SquaredAway Files and the docs use for this checkout. Each sentence matches a string in the app, or names a folder the app writes. This is not a posted glossary.

**Root.** A folder you added. The window calls it a folder. The docs also call that folder a root, because rules and grants are scoped to it.

**Rule set.** A named list of rules. The sidebar and the menus say "Rule Set". Import Rule Set… reads one JSON file. New Rule Set opens the editor.

**Preview.** The sheet you get from Preview (Command-R), or from a rename, a move, or Move to Trash…. The footer says "Nothing changes until you click Apply."

**Blocked.** A red preview row. The count says "N blocked, will be skipped". The row ends with "Skipped". Apply does not change it.

**Skipped.** A result line, and also the word on a blocked preview row. "Skipped: will not change" is the separate preview note for a row that is already in place.

**Journal.** The operation log. The folder is `Journal`, and the database inside it is `operations.sqlite`. The app says "operation log" when it cannot read that file.

**Run.** One apply, or the undo of one apply. Undo Last Run looks for the newest run that still has a completed change, then the next one among the 25 most recent.

**Undo.** Undo Last Run asks first. The sheet checks what can be put back, then lists those changes. When some cannot be put back right now, it says how many can and how many cannot. One reason in that header is the engine's sentence, unchanged (`2ae2f83`). When there is more than one reason, the line says "Cannot be put back, for N reasons. Each is shown under its change." A home folder in that sentence is shown as ~. The row under the change shows the same sentence. The sheet also says "Checked just now. Undo checks each one again as it goes." An unblocked row is a check at one moment, not a guarantee. When every listed change comes back, the sheet says "Everything Was Restored". If that undo also moved empty folders the run had created, the same sheet says "Also moved one empty folder to the Trash:" or "Also moved N empty folders to the Trash:" and lists those paths. That line can sit above "Everything Was Restored" or above "Nothing Was Changed". The folders are not deleted.

**Needs recovery.** The result title when the app could not prove the state of some items and stopped. The sheet says to check the items marked "Needs recovery" in Finder. The run stays in the log.

**Placeholder.** An iCloud file that is not downloaded. The inspector says "Not downloaded; never read by SquaredAway Files." The tree's accessibility text says "in iCloud, not downloaded". The app does not read it.

**Package.** One row for a bundle, such as an `.app`, a `.photoslibrary`, or an `.xcodeproj`. The kind label is "Package". Rules do not look inside it.
