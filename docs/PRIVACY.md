# Privacy

SquaredAway runs on your Mac. It does not use the network. It has no account, no analytics, and no telemetry.

The only record of a run is the operation log. The log stores paths: where an item was, where it went (including a Trash location), the kind of change, the outcome, and the tag name when a rule added a tag. It does not store the contents of your files. It is written before the first change, and it stays on this Mac.

SquaredAway also keeps the rule sets you save, and bookmarks for the folders you granted, so it can reopen those folders next time. Bookmarks are the permits macOS issues for those folders. They are not a list of every file inside them.

The app's bundle identifier is `dev.camozeroday.squaredaway`. When the on-disk engine is connected, that data lives in the support directory named in the app:

`~/Library/Application Support/SquaredAway/`

A sandboxed copy keeps that folder inside its container:

`~/Library/Containers/dev.camozeroday.squaredaway/Data/Library/Application Support/SquaredAway/`

The operation log is specified to use the system SQLite library, in that directory. Saved rule sets are JSON. The contract does not name the individual files.

The build in this checkout still uses an in-memory engine. It does not create that folder. Quitting the app drops the in-memory log and the in-memory rule sets. Export is the exception: it writes the JSON file you picked, and it will not replace a file that is already there.

When the on-disk engine is in use, quit SquaredAway before you delete anything. If you still want a run reversed, undo it in the app first. Undo is what puts items back. Then move the support directory to the Trash.

Deleting that directory removes the log, your saved rule sets, and the folder bookmarks. It does not move your files back, and it does not change anything SquaredAway already applied.
