# What SquaredAway Files does not do

These are refusals, not unfinished work. The reasons are the contract and the code read on 2026-11-28. This note is not a test report.

## Permanent delete

The only removal is a move to the Trash. `RuleAction.moveToTrash` is the trash action, and the comment on that case says the engine has no code path that deletes outright. Contract invariant 2 says the same thing: never delete, only `FileManager.trashItem`. A file that was deleted would not be in the Trash, and undo would have nowhere to put it back.

## Overwrite

If the destination name is already taken, the item is blocked and left where it is. Same-volume moves, and both steps of a case-only rename, use `renamex_np` with `RENAME_EXCL`, so the refusal to replace an existing name is part of the rename. That is contract invariants 3 and 4.

SEC-044 was about a crafted name leaving a folder you added, not about a file being overwritten. `docs/SECURITY_REVIEW.md` marks it fixed and retested at commit `2377c23`, which splits paths on the slash byte. This note did not repeat that retest.

## Network

The app stays on this Mac. Contract invariant 9 forbids telemetry and network code. The engine files import Foundation, Darwin, or the system SQLite library. `scripts/check.sh` refuses a release binary whose strings include network tokens, among them `URLSession` and `NSURLSession`. This note did not run that check.

## Running scripts

A rule has one action, and `RuleAction` has four cases: move, rename, add a tag, or move to the Trash. None of them runs a shell command, a script, or another program. A rule that could run code could do the things the contract forbids, including delete and network use.

## Acting inside subfolders

A preview reads the direct children of each folder you added. The comment on `RulePlanner` says rules organize what sits in a root and never reach into subfolders. Moving a folder moves that folder as one item, so what is inside it moves with it. The planner does not match rules against those contents. The status board on 2026-11-28 records this top-level limit as intended for this release.

## exFAT, FAT32, and network disks

Version 1 does not change files on a disk formatted exFAT or FAT32. Many USB sticks use those formats. A move onto the disk, a move off it, a rename, a move to the Trash, and a tag are refused. It says so before it does anything, and nothing is changed. A network disk the app cannot check is refused the same way. Disks formatted APFS or Mac OS Extended work. Support for exFAT and FAT32 is later.

## Planned, and not a refusal

Watch folders, a duplicate finder, and a disk usage view are listed under Planned in the README. They are absent from this release. They are not forbidden by the rules above. Changing files on exFAT and FAT32 disks is later, as the section above says.
