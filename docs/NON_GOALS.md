# What SquaredAway Files does not do

These are refusals, not unfinished work. The reasons are the contract and the code read on 2026-11-28. This note is not a test report.

## Permanent delete

The only removal is a move to the Trash. `RuleAction.moveToTrash` is the trash action, and the comment on that case says the engine has no code path that deletes outright. Contract invariant 2 says the same thing: never delete, only `FileManager.trashItem`. A file that was deleted would not be in the Trash, and undo would have nowhere to put it back.

## Overwrite

If the destination name is already taken, the item is blocked and left where it is. Same-volume moves, and both steps of a case-only rename, use `renamex_np` with `RENAME_EXCL`, so the refusal to replace an existing name is part of the rename. That is contract invariants 3 and 4.

An open High finding, SEC-044, says a crafted name can move an item out of a folder you added. It is not a report that a file was overwritten. This note did not retest it.

## Network

The app stays on this Mac. Contract invariant 9 forbids telemetry and network code. The engine files import Foundation, Darwin, or the system SQLite library. `scripts/check.sh` refuses a release binary whose strings include network tokens, among them `URLSession` and `NSURLSession`. This note did not run that check.

## Running scripts

A rule has one action, and `RuleAction` has four cases: move, rename, add a tag, or move to the Trash. None of them runs a shell command, a script, or another program. A rule that could run code could do the things the contract forbids, including delete and network use.

## Acting inside subfolders

A preview reads the direct children of each folder you added. The comment on `RulePlanner` says rules organize what sits in a root and never reach into subfolders. Moving a folder moves that folder as one item, so what is inside it moves with it. The planner does not match rules against those contents. The status board on 2026-11-28 records this top-level limit as intended for this release.

## Planned, and not a refusal

Watch folders, a duplicate finder, and a disk usage view are listed under Planned in the README. They are absent from this release. They are not forbidden by the rules above.
