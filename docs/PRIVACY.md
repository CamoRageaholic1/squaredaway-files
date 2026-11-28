# Privacy

SquaredAway Files runs on your Mac. It does not use the network. It has no account, no analytics, and no telemetry.

The only record of a run is the operation log. The log stores paths: where an item was, where it went (including a Trash location), the kind of change, the outcome, and the tag name when a rule added a tag. It does not store the contents of your files. It is written before the first change, and it stays on this Mac.

SquaredAway Files also keeps the rule sets you save, and bookmarks for the folders you granted, so it can reopen those folders next time. Bookmarks are the permits macOS issues for those folders. They are not a list of every file inside them.

The app's bundle identifier is `dev.camozeroday.squaredawayfiles`. The app keeps that data in:

`~/Library/Application Support/SquaredAway Files/`

The default bundle from `scripts/bundle.sh` is not sandboxed. `./scripts/bundle.sh --sandbox` adds the app sandbox. A sandboxed copy keeps the same folder name inside the container for that bundle identifier:

`~/Library/Containers/dev.camozeroday.squaredawayfiles/Data/Library/Application Support/SquaredAway Files/`

The operation log is specified to use the system SQLite library, in that directory. Saved rule sets are JSON. The contract does not name the individual files.

A release build uses the on-disk engine and that directory. A debug build does too, unless `ARBOR_MOCK=1`, which selects the in-memory engine. `ARBOR_SUPPORT_DIR` is a debug-only override of the support directory. Neither variable is read in a release build. Export writes the JSON file you picked, and it will not replace a file that is already there.

Quit SquaredAway Files before you delete the support directory. If you still want a run reversed, undo it in the app first. Undo is what puts items back. Then move the support directory to the Trash.

Deleting that directory removes the log, your saved rule sets, and the folder bookmarks. It does not move your files back, and it does not change anything SquaredAway Files already applied.
