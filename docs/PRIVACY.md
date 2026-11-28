# Privacy

SquaredAway Files runs on your Mac. It does not use the network. It has no account, no analytics, and no telemetry.

The only record of a run is the operation log. It is written before the first change, and it stays on this Mac. It stores paths and the minimum identity, operation, and recovery metadata. It does not store the contents of your files.

Paths in the log are where an item was, where it was going, a temporary path used during a rename, a Trash location, and any folder the run created. The operation record is the kind of change, the rule set name, the time, how the run ended, a short message when a step did not complete, the tag name when a step adds a tag, and whether that tag was already on the item. Identity is the device and inode of the item, plus a snapshot of device, file id, size, modified time, changed time, and kind. That snapshot is how undo checks it is the same item. It is not a hash of the file and it is not the file's bytes. Recovery metadata is whether a move crossed to another disk, the inode of a verified copy, and the process id and a per-process id of the app that started the run. None of that is your name or an account.

SquaredAway Files also keeps the rule sets you save, and bookmarks for the folders you granted, so it can reopen those folders next time. Bookmarks are the permits macOS issues for those folders. They are not a list of every file inside them.

The app's bundle identifier is `dev.camozeroday.squaredawayfiles`. The app keeps that data in:

`~/Library/Application Support/SquaredAway Files/`

The default bundle from `scripts/bundle.sh` is not sandboxed. `./scripts/bundle.sh --sandbox` adds the app sandbox. A sandboxed copy keeps the same folder name inside the container for that bundle identifier:

`~/Library/Containers/dev.camozeroday.squaredawayfiles/Data/Library/Application Support/SquaredAway Files/`

The operation log is a folder named `Journal`. The database inside it is `operations.sqlite`, using the system SQLite library. SQLite may also write `operations.sqlite-wal` and `operations.sqlite-shm` beside that file. If the log is damaged, those files are moved aside in the same folder. The kept copy is named `journal.corrupt-` plus a number, ending in `.sqlite`, and it is not deleted. Saved folders are `roots.plist`. Saved rule sets are JSON files in `rulesets/`, one file per set, named from the set's id in lowercase. Export writes the JSON file you picked, and it will not replace a file that is already there.

The review records two measurements this note did not repeat: about 51 MB after four runs of 20,000 items, about 640 bytes per item per run, and 192 MB after three runs of 100,000 items. Mythos's status line marks the prune verified fixed at `9cb5950`: once per process, finished runs older than 90 days beyond the newest 200. A run that is unfinished or needs recovery is not pruned. A pruned run can no longer be undone. The review marks that prune fixed and retested. Its opening, as committed, names one open High as of 09:30 (SEC-053: recovery sends whatever the journal names as its temporary copy to the Trash, so a forged journal entry gets a never-added file or folder trashed at the next launch, with no click). The Medium found with it (SEC-052) is marked fixed since. The engine change is in `38bda54` and is not retested: a leftover is removed only when it is inside the folders added right now, it is this run's own temporary copy in the destination folder, and its identity was recorded before the copy. Otherwise it stays, and the step says "Something is left at [path]; it was not removed because it cannot be proven to be this app's own unfinished copy." A journal read with no grants touches no user file. The review file still names the High as open. The review marks SEC-050 fixed at `76c2a8d` and retested (`3dfe605`). SEC-051 is marked fixed at `64e523c` and `d6c82aa` and retested (`fe033d5`). A locked item is skipped with "[name] is locked, so it cannot be changed right now." A folder that cannot be written is skipped with "The folder [path] is read-only, so it cannot be changed right now." The review marks that retest in `fe033d5`. For a restore out of the Trash, `d6c82aa` does not ask the Trash folder whether it may be changed. A refusal the engine cannot see in advance is a limit of the check, not a new finding, as long as undo skips the step and says why. This note did not retest that. SEC-048 is marked fixed at `99873c7` and retested on engine `694889c` (116 tests in 25 suites). This note did not repeat that run.

A release build uses the on-disk engine and that directory. A debug build does too, unless `SQUAREDAWAY_MOCK=1`, which selects the in-memory engine. `SQUAREDAWAY_SUPPORT_DIR` is a debug-only override of the support directory. Neither variable is read in a release build.

Quit SquaredAway Files before you delete the support directory. If you still want a run reversed, undo it in the app first. Undo is what puts items back. Then move the support directory to the Trash.

Deleting that directory removes the log, your saved rule sets, and the folder bookmarks. It does not move your files back, and it does not change anything SquaredAway Files already applied.
