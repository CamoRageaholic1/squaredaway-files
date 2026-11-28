# Privacy

Arbor runs on your Mac. It does not use the network. It has no account, no analytics, and no telemetry.

The only record of a run is the operation log. The log stores paths: where an item was, where it went (including a Trash location), the kind of change, the outcome, and the tag name when a rule added a tag. It does not store the contents of your files. It is written before the first change, and it stays on this Mac.

Arbor also keeps the rule sets you save, and bookmarks for the folders you granted, so it can reopen those folders next time. Bookmarks are the permits macOS issues for those folders. They are not a list of every file inside them.

That data lives in the support directory the app was given. For the bundled app the bundle identifier is `dev.camozeroday.arbor`, and the directory is:

`~/Library/Application Support/dev.camozeroday.arbor/`

A sandboxed copy keeps the same folder inside its container:

`~/Library/Containers/dev.camozeroday.arbor/Data/Library/Application Support/`

The operation log is stored with the system SQLite library, in that directory. Saved rule sets are JSON. The contract does not name the individual files.

To delete the log, quit Arbor first. If you still want a run reversed, undo it in the app before you delete anything. Undo is what puts items back. Then move the support directory to the Trash.

Deleting that directory removes the log, your saved rule sets, and the folder bookmarks. It does not move your files back, and it does not change anything Arbor already applied.
